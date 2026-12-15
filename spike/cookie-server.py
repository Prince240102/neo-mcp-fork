"""Local test page. /set?who=X stores a persistent cookie; / echoes the Cookie header it received."""
import html
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8799


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlparse(self.path)
        headers = {"Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store"}
        if url.path == "/set":
            who = parse_qs(url.query).get("who", ["unset"])[0]
            headers["Set-Cookie"] = f"spike_who={who}; Max-Age=86400; Path=/; SameSite=Lax"
            body = f"<h1>set spike_who={html.escape(who)}</h1>"
        else:
            cookie = self.headers.get("Cookie", "(none)")
            body = f"<title>cookie probe</title><h1 id=probe>COOKIE: {html.escape(cookie)}</h1>"
        self.send_response(200)
        for key, value in headers.items():
            self.send_header(key, value)
        self.end_headers()
        self.wfile.write(body.encode())

    def log_message(self, fmt, *args):
        sys.stderr.write("cookie-server %s %s\n" % (self.headers.get("Cookie", "-"), fmt % args))


ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
