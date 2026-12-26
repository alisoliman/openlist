#!/bin/bash
# Hands small tasks to the real agents, and checks that what Openlist would
# show really arrives.
#
#   Tools/run-handoff-live-checks.sh [claude] [codex]      (default: both)
#   Tools/run-handoff-live-checks.sh t3 [project folder]
#
# Needs each one installed and signed in, and uses a little of your plan. It
# isn't part of check.sh. Claude Code gets Openlist's plugin for one chat.
# Codex has to install it: its settings are put back afterwards. T3 Code opens
# its approval page in your browser: choose Auto. Its chats are archived and
# the approval is given back at the end. The project is only read, and has to
# be one of T3 Code's (default: this one).
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
if [[ "${1:-}" == t3 ]]; then
    PROJECT=$(cd "${2:-.}" && pwd)
    SOURCES=()
    while IFS= read -r file; do SOURCES+=("$file"); done < <(find openlist Shared -name '*.swift' \
        ! -name MCPIntegration.swift ! -name MCPStoreAdapter.swift ! -name MCPTools.swift ! -name openlistApp.swift \
        ! -path Shared/ReviewSession.swift ! -path Shared/AppGroup.swift | sort)
    xcrun swiftc -wmo -swift-version 6 -default-isolation MainActor -suppress-warnings -DDEBUG \
        -enable-upcoming-feature InferIsolatedConformances -enable-upcoming-feature NonisolatedNonsendingByDefault \
        -enable-upcoming-feature MemberImportVisibility -target arm64-apple-macos27.0 \
        -o "$OUT/handoff-checks" "${SOURCES[@]}" Tools/WidgetWorkbenchChecks/Support.swift Tools/HandoffChecks/*.swift
    mkdir "$OUT/container"
    "$OUT/handoff-checks" "$OUT/container" "$(uuidgen)" live-t3 "$PROJECT"
    exit
fi
AGENTS=("$@")
[[ ${#AGENTS[@]} -gt 0 ]] || AGENTS=(claude codex)
for agent in "${AGENTS[@]}"; do
    [[ "$agent" == claude || "$agent" == codex ]] || { echo "Usage: Tools/run-handoff-live-checks.sh [claude] [codex], or t3 [project folder]" >&2; exit 1; }
    command -v "$agent" >/dev/null || { echo "$agent isn't installed" >&2; exit 1; }
done
xcrun swiftc -wmo -swift-version 6 -warnings-as-errors -parse-as-library -O -target arm64-apple-macos27.0 \
    -o "$OUT/openlist-mcp" OpenlistMCPHelper/*.swift openlist/Handoffs/HandoffWire.swift openlist/Handoffs/HandoffLine.swift
# The plugins exactly as the app writes them.
xcrun swiftc -swift-version 6 -default-isolation MainActor -target arm64-apple-macos27.0 \
    -o "$OUT/write-plugins" openlist/Handoffs/HandoffWire.swift openlist/Handoffs/HandoffPlugins.swift Tools/HandoffChecks/WritePlugins/main.swift
for agent in "${AGENTS[@]}"; do
    python3 -B Tools/HandoffChecks/live.py "$OUT/openlist-mcp" "$OUT/write-plugins" "$agent"
done
