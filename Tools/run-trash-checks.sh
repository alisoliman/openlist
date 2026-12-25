#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/CoreChecks/core.sh "trash-$(uuidgen)"
xcrun swiftc "${CORE[@]}" -o "$OUT/trash-checks" \
  Tools/InboxChecks/LegacyInboxMembership.swift openlist/Services/Store+BulkActions.swift openlist/Editor/BlockTextView.swift \
  openlist/Editor/MarkdownInputRules.swift openlist/Editor/SlashMenuLayout.swift openlist/Services/ActiveTaskPolicy.swift Tools/TrashChecks/main.swift
for phase in delete restore ownership readonly prior-actions failure validation; do
    "$OUT/trash-checks" "$OUT/Fixture" "$phase"
done

./Tools/run-trash-migration-checks.sh
