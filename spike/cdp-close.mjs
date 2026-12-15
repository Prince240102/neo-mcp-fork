// node cdp-close.mjs <port>: asks the browser on that CDP port to shut down cleanly, which
// flushes the cookie store (SIGTERM on headless Neo exits before the periodic flush).
const port = process.argv[2]
for (let attempt = 0; ; attempt++) {
  try {
    const { webSocketDebuggerUrl } = await (await fetch(`http://127.0.0.1:${port}/json/version`)).json()
    const ws = new WebSocket(webSocketDebuggerUrl)
    ws.onopen = () => ws.send(JSON.stringify({ id: 1, method: 'Browser.close' }))
    ws.onmessage = () => process.exit(0)
    ws.onclose = () => process.exit(0)
    break
  } catch (error) {
    if (attempt > 40) throw error
    await new Promise((resolve) => setTimeout(resolve, 250))
  }
}
