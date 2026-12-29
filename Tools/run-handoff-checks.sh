#!/bin/bash
# Handing tasks to coding agents: the rules, then end to end in the app's own
# window with real keys, the real openlist-mcp and stand-ins for the agents
# (Tools/HandoffChecks). Needs no agent and starts none. Like the today suite,
# it builds the whole app target, apart from the MCP server's package and the
# app's entry point, whose stand-ins it shares.
#
#   OPENLIST_HANDOFF_SHOTS=<folder>  also saves a picture of each step
#   OPENLIST_HANDOFF_SANDBOX=1       runs it with Openlist Dev's own sandbox, as CI
#                                    does. macOS keeps a small, empty container for it
#                                    in ~/Library/Containers, which can't be deleted.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
SHARED=
cleanup() {
    rm -rf "$OUT"
    if [[ -n "$SHARED" ]]; then rm -rf "$SHARED"; rmdir "$(dirname "$SHARED")" 2>/dev/null || true; fi
}
trap cleanup EXIT
# Compile the small helper first. A cold workbench build can use an
# entire core by itself, and a failed build must leave no child behind.
xcrun swiftc -wmo -swift-version 6 -warnings-as-errors -parse-as-library -O -target arm64-apple-macos27.0 \
    -o "$OUT/openlist-mcp" OpenlistMCPHelper/*.swift openlist/Handoffs/HandoffWire.swift openlist/Handoffs/HandoffLine.swift
bash Tools/WidgetWorkbenchChecks/run.sh --compile-only "$OUT/handoff-checks" handoff Tools/HandoffChecks openlist Shared
PROGRAM="$OUT/handoff-checks" HELPER_TOOL="$OUT/openlist-mcp" PLACE="$OUT" FIXTURES="$PWD/Tools/HandoffChecks"
if [[ "${OPENLIST_HANDOFF_SANDBOX:-}" == 1 ]]; then
    # An app of its own with Openlist Dev's entitlements, working only where
    # those let it: the folder it shares with agents.
    APP="$OUT/Handoff Checks.app"
    mkdir -p "$APP/Contents/MacOS"
    mv "$PROGRAM" "$HELPER_TOOL" "$APP/Contents/MacOS/"
    PROGRAM="$APP/Contents/MacOS/handoff-checks" HELPER_TOOL="$APP/Contents/MacOS/openlist-mcp"
    python3 - "$OUT" "$APP" <<'PY'
import plistlib
import sys
from pathlib import Path
out, app = map(Path, sys.argv[1:])
values = plistlib.loads(Path('Config/OpenlistDev.entitlements').read_bytes())
# An App Group takes a signing team.
values.pop('com.apple.security.application-groups')
(out / 'app.entitlements').write_bytes(plistlib.dumps(values))
(app / 'Contents/Info.plist').write_bytes(plistlib.dumps({
    'CFBundleIdentifier': 'solimanali.openlist.dev.handoff-checks', 'CFBundleExecutable': 'handoff-checks', 'CFBundlePackageType': 'APPL'}))
PY
    codesign --force --sign - --timestamp=none "$HELPER_TOOL"
    codesign --force --sign - --timestamp=none --entitlements "$OUT/app.entitlements" "$APP"
    SHARED="$HOME/.openlist-dev/checks-$(uuidgen)" PLACE="$SHARED" FIXTURES="$SHARED"
    mkdir -p "$SHARED"
    cp Tools/HandoffChecks/events-*.jsonl "$SHARED/"
    unset OPENLIST_HANDOFF_SHOTS
fi
mkdir "$PLACE/container"
[[ -z "${OPENLIST_HANDOFF_SHOTS:-}" ]] || mkdir -p "$OPENLIST_HANDOFF_SHOTS"
# The fixture starts the test only after the loopback listener is ready.
OpenlistReviewHandoff=off python3 -B Tools/HandoffChecks/stand_in_t3.py "$OUT/calls.jsonl" \
    "$PROGRAM" "$PLACE/container" "$(uuidgen)" "$HELPER_TOOL" "$FIXTURES"
