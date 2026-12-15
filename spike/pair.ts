// bun pair.ts <mcp-url>: step 3. Two concurrent MCP sessions (agents) each bind a different
// saved profile, open the same local probe page, and report the cookie it echoes. A third
// session makes no selection as the Default control. Raw CDP then checks which browser
// context (profile) actually owns each agent's tabs, independently of what the server says.
import { connect, type CallResult } from './mcp'

const url = process.argv[2] ?? 'http://127.0.0.1:9433/mcp'
const cdpPort = process.env.CDP_PORT ?? '9333'
const cookiePort = process.env.COOKIE_PORT ?? '8799'
// Tags this run's URLs so tabs left open by an earlier run never count toward this one.
const runId = Date.now().toString(36)

type Plan = { agent: string; profile?: string; expect: string }
const plans: Plan[] = [
  { agent: 'A', profile: 'Spike Alpha', expect: 'alpha' },
  { agent: 'B', profile: 'Spike Beta', expect: 'beta' },
  { agent: 'C', expect: 'default' },
]

function pageId(result: CallResult): number {
  const fromStructured = result.structured?.page ?? result.structured?.pageId
  if (typeof fromStructured === 'number') return fromStructured
  const match = result.text.match(/page\D{0,12}(\d+)/i)
  if (!match) throw new Error(`no page id in: ${result.text}`)
  return Number(match[1])
}

async function runAgent(plan: Plan) {
  const session = await connect(url, `spike-agent-${plan.agent}`)
  const log: string[] = []
  const step = async (name: string, args: Record<string, unknown>) => {
    const result = await session.call(name, args)
    log.push(`${name} ${JSON.stringify(args)} -> ${result.isError ? 'ERROR ' : ''}${result.text.split('\n')[0]}`)
    if (result.isError) throw new Error(`${plan.agent}: ${name} failed: ${result.text}`)
    return result
  }
  try {
    if (plan.profile) {
      await step('browser_target', { action: 'set', name: plan.profile })
      await step('browser_profiles', { action: 'load' })
      await step('windows', { action: 'create' })
    }
    const cookies: string[] = []
    // Two tabs per agent, opened while the other agents are mid-flight, to catch a binding
    // that drifts between calls rather than only on the first one.
    for (const round of [1, 2]) {
      const opened = await step('tabs', {
        action: 'new',
        url: `http://127.0.0.1:${cookiePort}/?agent=${plan.agent}&run=${runId}&round=${round}`,
      })
      const page = await step('read', { page: pageId(opened) })
      cookies.push(page.text.match(/COOKIE: ([^"\n]*)/)?.[1]?.trim() ?? `(no probe text) ${page.text.slice(0, 120)}`)
    }
    const target = await step('browser_target', { action: 'get' })
    return { ...plan, cookies, target: target.structured ?? target.text, log, session }
  } catch (error) {
    return { ...plan, cookies: [], error: String(error), log, session }
  }
}

async function cdp(method: string, params: object = {}) {
  const { webSocketDebuggerUrl } = await (await fetch(`http://127.0.0.1:${cdpPort}/json/version`)).json()
  const ws = new WebSocket(webSocketDebuggerUrl)
  return new Promise<any>((resolve, reject) => {
    ws.onopen = () => ws.send(JSON.stringify({ id: 1, method, params }))
    ws.onmessage = (event) => {
      const message = JSON.parse(String(event.data))
      if (message.id !== 1) return
      ws.close()
      message.error ? reject(new Error(JSON.stringify(message.error))) : resolve(message.result)
    }
  })
}

const results = await Promise.all(plans.map(runAgent))

const { profiles } = await cdp('Browser.getProfiles')
const { targetInfos } = await cdp('Target.getTargets')
const profileByContext = new Map(profiles.filter((p: any) => p.browserContextId).map((p: any) => [p.browserContextId, p.name]))

let pass = true
for (const result of results) {
  const tabs = targetInfos.filter((t: any) => t.type === 'page' && t.url.includes(`agent=${result.agent}&run=${runId}&`))
  const owners = [...new Set(tabs.map((t: any) => profileByContext.get(t.browserContextId) ?? `unknown:${t.browserContextId}`))]
  const wantOwner = result.profile ?? profiles.find((p: any) => p.directory === 'Default')?.name
  const cookiesOk = result.cookies.length === 2 && result.cookies.every((c) => c === `spike_who=${result.expect}`)
  const ownerOk = owners.length === 1 && owners[0] === wantOwner
  const ok = !('error' in result) && cookiesOk && ownerOk && tabs.length === 2
  pass &&= ok
  console.log(`\n== agent ${result.agent} (${result.profile ?? 'no selection'}) ${ok ? 'PASS' : 'FAIL'}`)
  for (const line of result.log) console.log(`   ${line}`)
  if ('error' in result) console.log(`   error: ${result.error}`)
  console.log(`   cookies seen: ${JSON.stringify(result.cookies)}  (want spike_who=${result.expect})`)
  console.log(`   CDP: ${tabs.length} tab(s), owning profile(s) ${JSON.stringify(owners)}  (want ${wantOwner})`)
}
console.log(`\nprofiles: ${profiles.map((p: any) => `${p.name}=${p.loaded ? p.browserContextId : 'not loaded'}`).join(', ')}`)
console.log(`\nRESULT: ${pass ? 'PASS' : 'FAIL'}`)
await Promise.all(results.map((r) => r.session.close()))
process.exit(pass ? 0 : 1)
