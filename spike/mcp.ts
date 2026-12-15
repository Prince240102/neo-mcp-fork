// Thin MCP client over streamable HTTP. Each connect() is one MCP transport session, which
// claw-server treats as one agent task (its browser_target binding lives on that session).
import { Client } from '@modelcontextprotocol/sdk/client/index.js'
import { StreamableHTTPClientTransport } from '@modelcontextprotocol/sdk/client/streamableHttp.js'

export type CallResult = { text: string; structured: any; isError: boolean }

export async function connect(url: string, clientName: string) {
  const client = new Client({ name: clientName, version: '0.0.1' })
  await client.connect(new StreamableHTTPClientTransport(new URL(url)))
  return {
    client,
    instructions: client.getInstructions() ?? '',
    async tools() {
      return (await client.listTools()).tools
    },
    async call(name: string, args: Record<string, unknown> = {}): Promise<CallResult> {
      const result: any = await client.callTool({ name, arguments: args })
      const text = (result.content ?? [])
        .filter((block: any) => block.type === 'text')
        .map((block: any) => block.text)
        .join('\n')
      return { text, structured: result.structuredContent, isError: !!result.isError }
    },
    close: () => client.close(),
  }
}
