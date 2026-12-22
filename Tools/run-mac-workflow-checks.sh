#!/bin/bash
# The Mac's Calendar, Focus, Activity, agent review, meeting notes,
# suggested steps and Settings through the app's own Workbench. Like the
# today suite, it builds the whole app target, apart from the MCP server's
# package and the app's entry point, whose stand-ins it shares.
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
    -o "$OUT/mac-workflow-checks" "${SOURCES[@]}" Tools/WidgetWorkbenchChecks/Support.swift Tools/MacWorkflowChecks/main.swift
mkdir "$OUT/container"
"$OUT/mac-workflow-checks" "$OUT/container" "$(uuidgen)"
