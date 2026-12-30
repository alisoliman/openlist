"""Exercise the installed Homebrew client with both endpoints on loopback."""
import base64
import json
import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import subprocess
import tempfile
import threading
import time

TOOLS = ("list_handoffs", "claim_handoff", "ask_handoff", "return_handoff")
used = set()
errors = []
activity = threading.Condition()
queue = {"running": False, "subscribed": False}
requests = []


class Endpoint(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def send(self, code, body=None):
        data = json.dumps(body).encode() if body is not None else b""
        self.send_response(code)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(data)

    def validate(self, expected):
        if self.headers.get("Authorization") != "Bearer " + expected:
            errors.append("Unexpected credential for " + self.path.split("?")[0])
            self.send(401)
            return False
        return True

    def do_GET(self):
        requests.append(self.path)
        if self.path == "/mcp":
            self.send(405)
        elif self.path.startswith("/v1/tunnels/tunnel_"):
            if not self.validate("sk-runtime-0123456789abcdef"):
                return
            used.add("poll" if "/poll" in self.path else "lookup")
            time.sleep(0.25)
            try:
                self.send(200, {"commands": []})
            except (BrokenPipeError, ConnectionResetError):
                # Closing the window interrupts an outstanding long poll.
                pass
        else:
            errors.append("Unexpected route")
            self.send(404)

    def do_POST(self):
        if self.path == "/check":
            state = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            with activity:
                queue.update(state)
                activity.notify_all()
            self.send(200, {"requests": len(requests)})
            return
        requests.append(self.path)
        if self.path != "/mcp":
            errors.append("Unexpected destination")
            self.send(404)
            return
        if not self.validate(base64.b64encode(bytes([3]) * 32).decode()):
            return
        message = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        method = message["method"]
        first = method not in used
        used.add(method)
        row = {"jsonrpc": "2.0", "id": message.get("id")}
        if method == "events/stream":
            assert message["params"]["name"] == "handoff.activity"
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.end_headers()
            previous = None
            try:
                def send(kind, **data):
                    data["_meta"] = {"io.modelcontextprotocol/subscriptionId": row["id"]}
                    event = {"jsonrpc": "2.0", "method": "notifications/events/" + kind, "params": data}
                    self.wfile.write(f'data: {json.dumps(event)}\n\n'.encode())
                    self.wfile.flush()

                send("active", truncated=False)
                while True:
                    with activity:
                        activity.wait_for(lambda: previous != queue, timeout=0.5)
                        current = queue.copy()
                    if current == previous:
                        send("heartbeat")
                    else:
                        send("event", name="handoff.activity", data=current)
                        previous = current
            except (ConnectionResetError, BrokenPipeError):
                return
        if method == "notifications/initialized":
            self.send(202)
            return
        if method == "initialize":
            row["result"] = {
                "protocolVersion": "2025-06-18", "capabilities": {"tools": {}},
                "serverInfo": {"name": "Openlist", "version": "1.0"},
            }
        elif method == "tools/list":
            catalog = (*TOOLS, "openlist_list_tasks") if first else TOOLS
            row["result"] = {"tools": [{"name": t, "inputSchema": {"type": "object"}} for t in catalog]}
        elif method == "server/discover":
            row["error"] = {"code": -32601, "message": "Method not found"}
        else:
            errors.append("Unexpected method " + method)
            self.send(400)
            return
        self.send(200, row)


if __name__ == "__main__":
    root = Path(__file__).resolve().parent
    with tempfile.TemporaryDirectory() as output, ThreadingHTTPServer(("127.0.0.1", 0), Endpoint) as http:
        program = str(Path(output) / "dot-setup-checks")
        subprocess.run(["xcrun", "swiftc", "-swift-version", "6", "-parse-as-library", "-D", "DOT_SETUP_CHECKS",
                        "LocalQueue.swift", "Tunnel.swift", "../../openlist/Services/DotTunnelHealth.swift", "Checks.swift", "-o", program], cwd=root, check=True)
        threading.Thread(target=http.serve_forever, daemon=True).start()
        try:
            subprocess.run([program], env={**os.environ, "OPENLIST_TEST_PORT": str(http.server_port)},
                           timeout=100, check=True)
            assert not errors, errors
            assert {"tools/list", "events/stream", "poll", "initialize"}.issubset(used), used
        finally:
            http.shutdown()
