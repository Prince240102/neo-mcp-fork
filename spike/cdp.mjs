// node cdp.mjs <port> <method> [json-params]: one raw browser-level CDP call, printed as JSON.
const [port, method, params = '{}'] = process.argv.slice(2)
const { webSocketDebuggerUrl } = await (await fetch(`http://127.0.0.1:${port}/json/version`)).json()
const ws = new WebSocket(webSocketDebuggerUrl)
ws.onopen = () => ws.send(JSON.stringify({ id: 1, method, params: JSON.parse(params) }))
ws.onmessage = (event) => {
  const message = JSON.parse(event.data)
  if (message.id !== 1) return
  console.log(JSON.stringify(message.result ?? message.error, null, 1))
  process.exit(message.error ? 1 : 0)
}
