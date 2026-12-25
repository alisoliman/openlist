#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/CoreChecks/core.sh "nested-list-$(uuidgen)"
xcrun swiftc "${CORE[@]}" -o "$OUT/nested-list-checks" \
  Shared/ListIcon.swift openlist/Services/ActiveTaskPolicy.swift openlist/Services/InlineMarkdown.swift openlist/Services/MarkdownExportPackage.swift \
  openlist/Services/MarkdownExporter.swift Tools/NestedListChecks/main.swift
"$OUT/nested-list-checks" "$OUT/Fixture" write
"$OUT/nested-list-checks" "$OUT/Fixture" reopen
./Tools/run-nested-list-migration-checks.sh
