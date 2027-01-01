"""Local configuration checks. No persistent config, Keychain or ChatGPT access."""
import contextlib
import io
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import tomllib
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "OpenlistPickup"))
import connect


class DeviceSetup(unittest.TestCase):
    def setUp(self):
        root = tempfile.TemporaryDirectory()
        self.addCleanup(root.cleanup)
        self.root = Path(root.name)
        self.contents = self.root / 'Test “Openlist”.app/Contents'
        self.path = self.root / "config.toml"
        self.original = b'# Existing connection\n[mcp_servers.openlist-handoffs]\ncommand="keep me"\n'
        self.path.write_bytes(self.original)
        self.path.chmod(0o600)
        environment = patch.dict(os.environ, CODEX_HOME=str(self.root))
        environment.start()
        self.addCleanup(environment.stop)

    def test_only_dev_added(self):
        out = io.StringIO()
        with patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], 0)) as process:
            with contextlib.redirect_stdout(out):
                connect.stage(self.contents, {"serviceToken": "private-test"}, True)
            command = process.call_args.args[0]
            self.assertEqual(command, [str(self.contents / "MacOS/openlist-dev"), "--prepare-dot"])
            self.assertIn(b'"existingEntry": false', process.call_args.kwargs["input"])
            combined = self.path.read_bytes()
            self.assertTrue(combined.startswith(self.original))
            self.assertNotIn(b"private-test", combined)
            added = tomllib.loads(combined.decode())["mcp_servers"]["openlist-handoffs-dev"]
            self.assertEqual(added["env"]["OPENLIST_MCP_URL"], "http://127.0.0.1:45876/mcp")
            self.assertEqual(added["command"], str(self.contents / "MacOS/openlist-mcp"))
            token = added["env"]["OPENLIST_MCP_TOKEN"]
            self.assertNotIn(token, out.getvalue())
            self.assertNotIn(token, str(command))
            self.assertEqual(connect.plan(combined, self.contents, True), (token, b""))

    def test_conflict_or_disabled(self):
        for extra in [b'enabled = false', b'command = "other"']:
            with self.assertRaises(SystemExit):
                connect.plan(b'[mcp_servers.openlist-handoffs-dev]\n' + extra, self.contents, True)

    def test_failed_stage_and_insecure_config_leave_no_entry(self):
        with patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], 1)) as process:
            with self.assertRaises(SystemExit):
                connect.stage(self.contents, {}, True)
            self.assertEqual(self.path.read_bytes(), self.original)
            self.path.chmod(0o644)
            with self.assertRaises(SystemExit):
                connect.stage(self.contents, {}, True)
            self.assertEqual(process.call_count, 1)
            self.assertEqual(self.path.read_bytes(), self.original)


if __name__ == "__main__":
    unittest.main()
