"""Run the two shipping helpers inside a disposable signed App Sandbox."""
from http.server import ThreadingHTTPServer
import json
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile
import threading
import time

from verify import Endpoint, requests, used, errors, TOOLS
import runtime

ROOT = Path(__file__).resolve().parents[2]
marks = {}
replies = []
tunnel = "/v1/tunnels/tunnel_0123456789abcdef0123456789abcdef"


class Embedded(Endpoint):
    def do_GET(self):
        if self.path.startswith("/test/"):
            marks[self.path[6:]] = len(requests)
            self.send(200, True)
        elif self.path.startswith(tunnel + "/poll") and "issued" not in used:
            used.add("issued")
            requests.append(self.path)
            if self.validate("sk-runtime-0123456789abcdef"):
                self.send(200, {"commands": [{
                    "request_id": "req_test", "shard_token": "local-route", "channel": "main",
                    "command_type": "jsonrpc", "created_at": "2026-01-01T00:00:00Z",
                    "jsonrpc": {"jsonrpc": "2.0", "id": 8, "method": "tools/list", "params": {}},
                }]})
        else:
            super().do_GET()

    def do_POST(self):
        if self.path == tunnel + "/response":
            requests.append(self.path)
            if self.validate("sk-runtime-0123456789abcdef"):
                row = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                if self.headers.get("X-Tunnel-Shard-Token") != "local-route":
                    errors.append("Incorrect route")
                replies.append(row)
                self.send(200, {})
        else:
            super().do_POST()


def build(directory):
    app = directory / "Pickup.app"
    mac = app / "Contents/MacOS"
    mac.mkdir(parents=True)
    binary = mac / "Pickup"
    (mac.parent / "Info.plist").write_bytes(plistlib.dumps({
        "CFBundleIdentifier": "solimanali.openlist.test-pickup", "CFBundleExecutable": "Pickup",
        "CFBundlePackageType": "APPL", "CFBundleVersion": "1", "CFBundleShortVersionString": "1.0",
        "NSAppTransportSecurity": {"NSAllowsLocalNetworking": True},
    }))
    entitlements = directory / "Check.entitlements"
    entitlements.write_bytes(plistlib.dumps({
        "com.apple.security.app-sandbox": True, "com.apple.security.network.client": True,
        "com.apple.security.network.server": True,
    }))
    subprocess.run(["xcrun", "swiftc", "-swift-version", "6", "-parse-as-library", "-default-isolation",
                    "MainActor", "-enable-upcoming-feature", "NonisolatedNonsendingByDefault",
                    "-D", "DOT_RUNTIME_CHECKS", "openlist/Services/DotPickupTunnel.swift",
                    "openlist/Services/DotTunnelHealth.swift", "Tools/DotSetup/EmbeddedChecks.swift",
                    "-o", binary], cwd=ROOT, check=True)
    runtime.embed(app)
    runtime.sign(app, "-")
    runtime.verify(app, False)
    subprocess.run(["codesign", "--force", "--options", "runtime", "--timestamp=none", "--sign", "-",
                    "--entitlements", entitlements, app], check=True)
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    return binary


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as output, ThreadingHTTPServer(("127.0.0.1", 0), Embedded) as http:
        binary = build(Path(output).resolve())
        used.add("tools/list")  # The standalone fixture tests the extra-tool refusal first.
        threading.Thread(target=http.serve_forever, daemon=True).start()
        try:
            subprocess.run([binary], env={"PATH": "/usr/bin:/bin", "OPENLIST_TEST_PORT": str(http.server_port)},
                           timeout=140, check=True)
            assert not errors, errors
            assert marks["restored"] == 0 < marks["opened"]
            assert marks["paused"] == marks["idle"] < marks["handoff"]
            assert marks["closed"] == marks["disconnected"] < marks["quit"]
            assert len(replies) == 1 and replies[0]["request_id"] == "req_test", replies
            listed = replies[0]["resp_json"]["result"]["tools"]
            assert tuple(tool["name"] for tool in listed) == TOOLS, listed
            time.sleep(0.7)
            after = len(requests)
            time.sleep(2)
            assert len(requests) == after, "Tunnel survived parent exit"
            print("Sandboxed runtime, private catalog, restore, standby, wake, disconnect and abrupt quit passed")
        finally:
            http.shutdown()
