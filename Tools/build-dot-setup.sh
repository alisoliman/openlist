#!/bin/bash
# Optional operator UI. Openlist itself stays sandboxed. The locally built
# utility starts the user's Homebrew installation of OpenAI's tunnel client.
set -euo pipefail
cd "$(dirname "$0")/.."
APP="$PWD/build/dots/Openlist Dot Setup.app"
mkdir -p "$APP/Contents/MacOS"
python3 - "$APP/Contents/Info.plist" <<'PY'
import os, plistlib, re, sys
info = {
    "CFBundleName": "Openlist Dot Setup",
    "CFBundleExecutable": "OpenlistDotSetup",
    "CFBundleIdentifier": "solimanali.openlist.dot-setup",
    "CFBundleVersion": "1",
    "CFBundleShortVersionString": "0.1",
    "CFBundlePackageType": "APPL",
    "LSMinimumSystemVersion": "15.0",
    "NSAppTransportSecurity": {"NSAllowsLocalNetworking": True},
}
tunnel = os.environ.get("OPENLIST_TUNNEL_ID", "")
if tunnel:
    if re.fullmatch(r"tunnel_[a-zA-Z0-9_-]{16,96}", tunnel) is None:
        raise SystemExit("Expected a tunnel ID.")
    info["OpenlistTunnelID"] = tunnel
with open(sys.argv[1], "wb") as file:
    plistlib.dump(info, file)
PY
xcrun swiftc -swift-version 6 -parse-as-library -target arm64-apple-macos15.0 \
    Tools/DotSetup/{LocalQueue,Tunnel,SetupWindow}.swift openlist/Services/DotTunnelHealth.swift -o "$APP/Contents/MacOS/OpenlistDotSetup"
codesign --force --sign - --timestamp=none --options runtime "$APP"
codesign --verify --deep --strict "$APP"
printf 'Built %s\n' "$APP"
