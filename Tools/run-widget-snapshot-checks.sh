#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
FIXTURE_ID=$(uuidgen)
source Tools/CoreChecks/core.sh "widget-snapshot-$FIXTURE_ID"
xcrun swiftc "${CORE[@]}" -o "$OUT/widget-snapshot-checks" \
  Shared/WidgetSnapshot.swift Shared/WidgetKind.swift Shared/Pomodoro.swift Tools/WidgetSnapshotChecks/ReviewSession.swift \
  openlist/Services/AdaptiveScheduler.swift openlist/Services/ExternalCalendarSource.swift openlist/Services/MacWorkMonitor.swift \
  openlist/Services/CalendarCoordinator.swift openlist/Services/AppSettings.swift openlist/Services/ActiveTaskPolicy.swift \
  openlist/Services/TodayAgenda.swift openlist/Services/WidgetSnapshotPublisher.swift openlist/Services/WidgetCalendarBridge.swift \
  Tools/WidgetSnapshotChecks/Timing.swift Tools/WidgetSnapshotChecks/main.swift
"$OUT/widget-snapshot-checks" "$OUT" "$FIXTURE_ID"
