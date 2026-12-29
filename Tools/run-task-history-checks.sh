#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/CoreChecks/core.sh "task-history-$(uuidgen)"
xcrun swiftc -wmo -swift-version 6 -default-isolation MainActor -parse-as-library -o "$OUT/legacy-history-fixture" \
  Tools/TaskHistoryChecks/LegacyFixture.swift
xcrun swiftc "${CORE[@]}" -o "$OUT/task-history-checks" \
  openlist/Services/Navigator.swift openlist/Services/SampleData.swift openlist/Next/NextSavedChanges.swift Tools/TaskHistoryChecks/main.swift
"$OUT/task-history-checks" "$OUT/History.store" write
"$OUT/task-history-checks" "$OUT/History.store" reopen
"$OUT/task-history-checks" "$OUT/History.store" verify-clear
"$OUT/legacy-history-fixture" "$OUT/LegacyHistory.store"
"$OUT/task-history-checks" "$OUT/LegacyHistory.store" legacy
