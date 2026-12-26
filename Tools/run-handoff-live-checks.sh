#!/bin/bash
# Hands a small task to the real Claude Code and Codex, in temporary folders,
# and checks that what Openlist would show really arrives.
#
#   Tools/run-handoff-live-checks.sh [claude] [codex]      (default: both)
#
# Needs each one installed and signed in, and uses a little of your plan. It
# isn't part of check.sh. Claude Code gets Openlist's plugin for one chat.
# Codex has to install it: its settings are put back afterwards.
set -euo pipefail
cd "$(dirname "$0")/.."
AGENTS=("$@")
[[ ${#AGENTS[@]} -gt 0 ]] || AGENTS=(claude codex)
for agent in "${AGENTS[@]}"; do
    [[ "$agent" == claude || "$agent" == codex ]] || { echo "Usage: Tools/run-handoff-live-checks.sh [claude] [codex]" >&2; exit 1; }
    command -v "$agent" >/dev/null || { echo "$agent isn't installed" >&2; exit 1; }
done
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
xcrun swiftc -wmo -swift-version 6 -warnings-as-errors -parse-as-library -O -target arm64-apple-macos27.0 \
    -o "$OUT/openlist-mcp" OpenlistMCPHelper/*.swift openlist/Handoffs/HandoffWire.swift openlist/Handoffs/HandoffLine.swift
# The plugins exactly as the app writes them.
xcrun swiftc -swift-version 6 -default-isolation MainActor -target arm64-apple-macos27.0 \
    -o "$OUT/write-plugins" openlist/Handoffs/HandoffWire.swift openlist/Handoffs/HandoffPlugins.swift Tools/HandoffChecks/WritePlugins/main.swift
for agent in "${AGENTS[@]}"; do
    python3 -B Tools/HandoffChecks/live.py "$OUT/openlist-mcp" "$OUT/write-plugins" "$agent"
done
