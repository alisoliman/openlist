#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/CoreChecks/core.sh "activity-heatmap-$(uuidgen)"
xcrun swiftc "${CORE[@]}" -o "$OUT/activity-heatmap-checks" \
  Shared/ActivityBand.swift openlist/Services/Store+BulkActions.swift openlist/Services/Navigator.swift openlist/Services/SampleData.swift \
  Tools/CalendarRuntimeChecks/CalendarHistoryReset.swift Tools/ActivityHeatmapChecks/main.swift
"$OUT/activity-heatmap-checks" "$OUT/Activity.store" write
"$OUT/activity-heatmap-checks" "$OUT/Activity.store" reopen
"$OUT/activity-heatmap-checks" "$OUT/Activity.store" verify-clear
