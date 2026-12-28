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
SERVER=
SHARED=
cleanup() {
    [[ -z "$SERVER" ]] || kill "$SERVER" 2>/dev/null || true
    rm -rf "$OUT"
    if [[ -n "$SHARED" ]]; then rm -rf "$SHARED"; rmdir "$(dirname "$SHARED")" 2>/dev/null || true; fi
}
trap cleanup EXIT
SOURCES=()
while IFS= read -r file; do SOURCES+=("$file"); done < <(find openlist Shared -name '*.swift' \
    ! -name MCPIntegration.swift ! -name MCPStoreAdapter.swift ! -name MCPTools.swift ! -name openlistApp.swift \
    ! -path Shared/ReviewSession.swift ! -path Shared/AppGroup.swift | sort)
# The helper beside the app, at the same time.
xcrun swiftc -wmo -swift-version 6 -warnings-as-errors -parse-as-library -O -target arm64-apple-macos27.0 \
    -o "$OUT/openlist-mcp" OpenlistMCPHelper/*.swift openlist/Handoffs/HandoffWire.swift openlist/Handoffs/HandoffLine.swift &
HELPER=$!
xcrun swiftc -wmo -swift-version 6 -default-isolation MainActor -suppress-warnings -DDEBUG \
    -enable-upcoming-feature InferIsolatedConformances -enable-upcoming-feature NonisolatedNonsendingByDefault \
    -enable-upcoming-feature MemberImportVisibility -target arm64-apple-macos27.0 \
    -o "$OUT/handoff-checks" "${SOURCES[@]}" Tools/WidgetWorkbenchChecks/Support.swift Tools/HandoffChecks/*.swift
wait "$HELPER"
python3 -B Tools/HandoffChecks/stand_in_t3.py "$OUT/port" "$OUT/calls.jsonl" & SERVER=$!
for _ in $(seq 100); do [[ -s "$OUT/port" ]] && break; sleep 0.1; done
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
"$PROGRAM" "$PLACE/container" "$(uuidgen)" "$HELPER_TOOL" "$(cat "$OUT/port")" "$OUT/calls.jsonl" "$FIXTURES"
