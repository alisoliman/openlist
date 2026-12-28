#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/CoreChecks/core.sh "bulk-action-$(uuidgen)"
xcrun swiftc "${CORE[@]}" -o "$OUT/bulk-action-checks" \
  openlist/Services/Store+BulkActions.swift openlist/Editor/BlockTextView.swift openlist/Editor/MarkdownInputRules.swift \
  openlist/Editor/SlashMenuLayout.swift Tools/BulkActionChecks/TrashChecks.swift Tools/BulkActionChecks/NestedOwnerChecks.swift \
  Tools/BulkActionChecks/main.swift
"$OUT/bulk-action-checks" "$OUT/Bulk.store"
"$OUT/bulk-action-checks" "$OUT/Bulk.store" reopen
