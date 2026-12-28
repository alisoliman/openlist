#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/CoreChecks/core.sh "export-integration-$(uuidgen)"
xcrun swiftc "${CORE[@]}" -o "$OUT/export-integration-checks" \
  Shared/ListIcon.swift openlist/Services/InlineMarkdown.swift openlist/Services/MarkdownExportPackage.swift openlist/Services/MarkdownExporter.swift \
  Tools/ExportIntegrationChecks/main.swift
"$OUT/export-integration-checks"
