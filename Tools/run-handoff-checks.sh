#!/bin/bash
# Handing tasks to coding agents: the rules, then end to end in the app's own
# window with real keys, the real openlist-mcp and stand-ins for the agents
# (Tools/HandoffChecks). Needs no agent and starts none. Like the today suite,
# it builds the whole app target, apart from the MCP server's package and the
# app's entry point, whose stand-ins it shares.
#
#   OPENLIST_HANDOFF_SHOTS=<folder>  also saves a picture of each step
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
SERVER=
cleanup() { [[ -z "$SERVER" ]] || kill "$SERVER" 2>/dev/null || true; rm -rf "$OUT"; }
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
mkdir "$OUT/container"
[[ -z "${OPENLIST_HANDOFF_SHOTS:-}" ]] || mkdir -p "$OPENLIST_HANDOFF_SHOTS"
"$OUT/handoff-checks" "$OUT/container" "$(uuidgen)" "$OUT/openlist-mcp" "$(cat "$OUT/port")" "$OUT/calls.jsonl" "$PWD/Tools/HandoffChecks"
