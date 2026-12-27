#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
MODELS=()
for model in openlist/Model/*.swift; do
    case "$model" in
        */Block.swift|*/TaskList.swift) ;;
        *) MODELS+=("$model");;
    esac
done
xcrun swiftc -wmo -swift-version 6 -default-isolation MainActor -parse-as-library -o "$OUT/pre-trash" \
  "${MODELS[@]}" Tools/InboxChecks/LegacyInboxMembership.swift Tools/TrashChecks/PreTrashBlock.swift Tools/LibraryBackupChecks/PrePlanningCompatibility.swift Tools/InboxChecks/LegacyTaskList.swift \
  Tools/TrashChecks/PreTrashCompatibility.swift Shared/ListAccent.swift Tools/InboxChecks/ReviewSession.swift \
  openlist/Services/MediaStore.swift openlist/Services/BlockTree.swift Tools/InboxChecks/LegacyFixture.swift
./Tools/run-restore-checks.sh "$OUT/pre-trash"
