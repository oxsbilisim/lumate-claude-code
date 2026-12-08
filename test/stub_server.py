"""A stand-in for Lumate's connector routes, for smoke.sh (plugin 0.8.0).
Usage: stub_server.py PORT_FILE TOKEN REQUESTS_FILE LOG_FILE [EXTRA_TOKENS_COMMA_SEPARATED]
- GET  /api/connector/sessions/requests?form=pointer&root=<64 hex>   the requests file, once (then it is emptied); 204 when empty.
       0.8.0 asks per project folder (root), never with a session id: a call with a session_id, or without a root, answers 400.
- POST /api/connector/link                     answers a .lumate.env text for the code 'goodcode'; 404 otherwise
Every request is appended to LOG_FILE as `METHOD PATH TOKEN BODY` (the path includes the query; the token as sent, so a test can
see which key a call used)."""
import re
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs, urlsplit

TOKENS = {sys.argv[2], *[t for t in (sys.argv[5].split(",") if len(sys.argv) > 5 else []) if t]}
REQUESTS, LOG = sys.argv[3], sys.argv[4]
ENV_TEXT = "LUMATE_URL=http://127.0.0.1:1\nLUMATE_TOKEN=lmt_from-the-link-endpoint\nLUMATE_PROJECT=ACM-1\n"


class Handler(BaseHTTPRequestHandler):
    def reply(self, code, body=b"", kind="text/plain"):
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def note(self, body=""):
        auth = self.headers.get("Authorization", "")
        with open(LOG, "a", encoding="utf-8") as log:
            log.write(f"{self.command} {self.path} {auth.removeprefix('Bearer ')} {body}\n")
        return auth.removeprefix("Bearer ") in TOKENS

    def do_GET(self):
        authed = self.note()
        if not authed:
            return self.reply(401, b'{"detail":"bad"}')
        if self.path.startswith("/api/connector/sessions/requests"):
            query = parse_qs(urlsplit(self.path).query)
            if "session_id" in query or not re.fullmatch(r"[0-9a-f]{64}", (query.get("root") or [""])[0]):
                return self.reply(400, b'{"detail":"root, not session_id"}', "application/json")
            text = open(REQUESTS, encoding="utf-8").read()
            if not text.strip():
                return self.reply(204)
            open(REQUESTS, "w").close()  # delivered once
            return self.reply(200, text.encode())
        return self.reply(200, b"{}", "application/json")

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0") or 0)
        body = self.rfile.read(length).decode("utf-8", "replace")
        authed = self.note(body.replace("\n", " "))
        if self.path == "/api/connector/link":
            if "code=badshape" in body:
                return self.reply(201, (ENV_TEXT + "EXTRA=1\n").encode())
            if "code=bigbody" in body:
                return self.reply(201, b"x" * 6000)
            return self.reply(201, ENV_TEXT.encode()) if "code=goodcode" in body else self.reply(404, b"no")
        return self.reply(404)

    def log_message(self, *args):
        pass


server = HTTPServer(("127.0.0.1", 0), Handler)
with open(sys.argv[1], "w") as handle:
    handle.write(str(server.server_port))
server.serve_forever()
