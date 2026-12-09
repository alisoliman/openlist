#!/bin/bash
# The Mac's 2030 Today and date panel through the app's own Workbench: the
# type box, the chip and toast words, busy dots, Today's run, a move and its
# Undo, the flag, the panel's keys and Today's progress. Like the
# widget-workbench suite, it builds the whole app target, apart from the MCP
# server's package and the app's entry point, whose stand-ins it shares.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
SOURCES=()
while IFS= read -r file; do SOURCES+=("$file"); done < <(find openlist Shared -name '*.swift' \
    ! -name MCPIntegration.swift ! -name MCPStoreAdapter.swift ! -name MCPTools.swift ! -name openlistApp.swift \
    ! -path Shared/ReviewSession.swift ! -path Shared/AppGroup.swift | sort)
xcrun swiftc -wmo -swift-version 6 -default-isolation MainActor -suppress-warnings -DDEBUG \
    -enable-upcoming-feature InferIsolatedConformances -enable-upcoming-feature NonisolatedNonsendingByDefault \
    -enable-upcoming-feature MemberImportVisibility -target arm64-apple-macos27.0 \
    -o "$OUT/today-checks" "${SOURCES[@]}" Tools/WidgetWorkbenchChecks/Support.swift Tools/TodayChecks/main.swift
mkdir "$OUT/container"
"$OUT/today-checks" "$OUT/container" "$(uuidgen)"
