#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/CoreChecks/core.sh "list-cover-$(uuidgen)"
xcrun swiftc "${CORE[@]}" -o "$OUT/list-cover-checks" \
  Shared/ListIcon.swift openlist/Services/Store+ListCover.swift openlist/Services/InlineMarkdown.swift openlist/Services/MarkdownExporter.swift \
  openlist/Services/MarkdownExportPackage.swift Tools/ListCoverChecks/main.swift
"$OUT/list-cover-checks" "$OUT/Fixture" write
"$OUT/list-cover-checks" "$OUT/Fixture" reopen
"$OUT/list-cover-checks" "$OUT/Fixture" verify

./Tools/run-list-cover-migration-checks.sh
