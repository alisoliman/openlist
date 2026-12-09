#!/bin/bash
# The Mac's 2030 Inbox, ⌘K and Quick capture through the app's own
# Workbench: filing, snoozing and trashing a capture, File all, their Undo
# and Redo, a refused filing; ⌘K's sections, an empty match and Move to
# list…; and the page Quick capture attaches. Like the today suite, it
# builds the whole app target, apart from the MCP server's package and the
# app's entry point, whose stand-ins it shares.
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
    -o "$OUT/next-pages-checks" "${SOURCES[@]}" Tools/WidgetWorkbenchChecks/Support.swift Tools/NextPagesChecks/main.swift
mkdir "$OUT/container"
"$OUT/next-pages-checks" "$OUT/container" "$(uuidgen)"
