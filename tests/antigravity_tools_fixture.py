import json
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path


class ToolsFixture(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, status, value):
        data = json.dumps(value).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def authorized(self):
        if self.headers.get("x-admin-token") == "local-fixture":
            return True
        self.reply(401, {})
        return False

    def do_GET(self):
        if not self.authorized():
            return
        if self.path == "/api/accounts":
            self.reply(200, {"current_account_id": self.server.manager,
                             "accounts": [{"id": id_, "email": id_ + "@example.test"} for id_ in ("A", "B")]})
        elif self.path == "/api/fixture/desktop":
            self.reply(200, {"id": self.server.desktop, "switches": self.server.switches})
        else:
            self.reply(404, {})

    def do_POST(self):
        if not self.authorized():
            return
        data = json.loads(self.rfile.read(int(self.headers.get("Content-Length", "0"))))
        if self.path == "/api/accounts/switch" and data.get("accountId") in ("A", "B") and data.get("targetIde") == "classic":
            self.server.manager = data["accountId"]
            self.server.switches += 1
            self.reply(200, {})
        elif self.path == "/api/fixture/acknowledge":
            self.server.desktop = self.server.manager
            self.reply(200, {})
        else:
            self.reply(400, {})


if __name__ == "__main__":
    with HTTPServer(("127.0.0.1", 0), ToolsFixture) as server:
        server.manager = server.desktop = "A"
        server.switches = 0
        Path(sys.argv[1]).write_text(str(server.server_port))
        server.serve_forever()
