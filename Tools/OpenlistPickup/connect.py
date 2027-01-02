"""Stage a personal Site in Openlist. Run from inside the installed app with Python 3.11+."""
import base64
import fcntl
import json
import os
from pathlib import Path
import plistlib
import re
import secrets
import subprocess
import sys
import tomllib

DEV = "solimanali.openlist.dev"
APP = "solimanali.openlist"


def require(ok, notice):
    if not ok:
        raise SystemExit(notice)


def plan(data, contents, dev):
    """Add just the handoff server, reusing a matching entry without reformatting the file."""
    name, port = ("openlist-handoffs-dev", 45876) if dev else ("openlist-handoffs", 45875)
    command = str(contents / "MacOS/openlist-mcp")
    endpoint = f"http://127.0.0.1:{port}/mcp"
    before = tomllib.loads(data.decode("utf-8"))
    previous = before.get("mcp_servers", {}).get(name)
    if previous is not None:
        env = previous.get("env", {})
        require(previous.get("command") == command and previous.get("enabled", True) is True
                and not previous.get("args") and not previous.get("url")
                and set(env) == {"OPENLIST_MCP_URL", "OPENLIST_MCP_TOKEN"}
                and env.get("OPENLIST_MCP_URL") == endpoint,
                "A different or disabled connection uses this name. No settings changed.")
        token = env.get("OPENLIST_MCP_TOKEN", "")
        require(re.fullmatch(r"[a-zA-Z0-9+/]{43}=", token), "Reconnect the local queue in Openlist.")
        return token, b""
    token = base64.b64encode(secrets.token_bytes(32)).decode("ascii")
    section = (f"\n[mcp_servers.{name}]\ncommand = {json.dumps(command, ensure_ascii=False)}\n"
               f'\n[mcp_servers.{name}.env]\nOPENLIST_MCP_URL = "{endpoint}"\nOPENLIST_MCP_TOKEN = "{token}"\n')
    before.setdefault("mcp_servers", {})[name] = {"command": command, "env": {
        "OPENLIST_MCP_TOKEN": token, "OPENLIST_MCP_URL": endpoint}}
    require(tomllib.loads(data.decode("utf-8") + section) == before, "Unexpected configuration. No change made.")
    return token, section.encode()


def stage(contents, payload, dev):
    host = Path(os.getenv("CODEX_HOME", Path.home() / ".codex")).expanduser()
    path = host / "config.toml"
    require(path.is_file() and not path.is_symlink(), "Set up ChatGPT Desktop on this Mac first.")
    with os.fdopen(os.open(path, os.O_RDWR | os.O_NOFOLLOW | os.O_APPEND), "r+b", buffering=0) as config:
        fcntl.flock(config, fcntl.LOCK_EX | fcntl.LOCK_NB)
        info = os.fstat(config.fileno())
        require(info.st_uid == os.getuid() and info.st_nlink == 1 and info.st_mode & 0o077 == 0,
                "Use an owner-only ChatGPT Desktop configuration.")
        data = config.read()
        token, extra = plan(data, contents, dev)
        payload["queueToken"] = token
        payload["existingEntry"] = not extra
        staged = subprocess.run([str(contents / "MacOS" / ("openlist-dev" if dev else "openlist")), "--prepare-dot"],
                                input=json.dumps(payload).encode() + b"\n", capture_output=True, timeout=60)
        require(staged.returncode == 0, "Openlist could not prepare the connection. Check Keychain access.")
        config.seek(0)
        require(os.path.samestat(info, path.stat()) and config.read() == data, "Settings changed. Try again.")
        if extra:
            require(config.write(extra) == len(extra), "Write interrupted. Check the new handoff entry.")
            os.fsync(config.fileno())
    print("Private setup ready. Confirm the Site name in Openlist on this Mac.")


def main():
    contents = Path(__file__).resolve().parents[2]
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    identifier = info["CFBundleIdentifier"]
    require(identifier in (DEV, APP), "Run the copy included with Openlist.")
    require(sys.argv[1:] == ["--prepare"] and not sys.stdin.isatty(), "Use the guided, private setup.")
    print("Ready for private input.", flush=True)
    payload = json.loads(sys.stdin.buffer.readline(2048))
    require(type(payload) is dict and set(payload) == {"origin", "serviceToken", "deviceKey"},
            "Invalid setup data.")
    stage(contents, payload, identifier == DEV)


if __name__ == "__main__":
    try:
        main()
    except Exception:
        raise SystemExit("Could not prepare pickup. Check the installed app and ChatGPT Desktop settings.") from None
