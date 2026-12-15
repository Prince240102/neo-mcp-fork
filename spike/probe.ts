// bun probe.ts <mcp-url>: step 2 baseline. Lists tools, makes one basic browser call, and
// tries the profile tools the way an agent holding a cached tool list would.
import { connect } from './mcp'

const url = process.argv[2] ?? 'http://127.0.0.1:9433/mcp'
const cookiePort = process.env.COOKIE_PORT ?? '8799'
const session = await connect(url, 'spike-probe')

const names = (await session.tools()).map((tool) => tool.name)
console.log(`server: ${JSON.stringify(session.client.getServerVersion())}`)
console.log(`tools (${names.length}): ${names.join(', ')}`)
console.log(`browser_profiles listed: ${names.includes('browser_profiles')}`)
console.log(`browser_target listed:   ${names.includes('browser_target')}`)
console.log(`instructions teach browser_target set: ${session.instructions.includes('browser_target action="set"')}`)

const opened = await session.call('tabs', { action: 'new', url: `http://127.0.0.1:${cookiePort}/` })
console.log(`\ntabs new -> isError=${opened.isError}\n${opened.text}`)
console.log(`structured: ${JSON.stringify(opened.structured)}`)

for (const [name, args] of [
  ['browser_profiles', { action: 'list' }],
  ['browser_target', { action: 'get' }],
] as const) {
  const result = await session.call(name, args)
  console.log(`\n${name} ${JSON.stringify(args)} -> isError=${result.isError}\n${result.text}`)
}
await session.close()
