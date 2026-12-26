#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
FIXTURE_ID=$(uuidgen)
source Tools/CoreChecks/core.sh "widget-action-$FIXTURE_ID"
xcrun swiftc "${CORE[@]}" -o "$OUT/widget-action-checks" \
  Shared/WidgetSnapshot.swift Shared/WidgetCommand.swift Shared/WidgetLink.swift Shared/WidgetKind.swift Shared/Pomodoro.swift \
  Tools/WidgetActionChecks/ReviewSession.swift openlist/Services/AdaptiveScheduler.swift openlist/Services/ExternalCalendarSource.swift \
  openlist/Services/MacWorkMonitor.swift openlist/Services/CalendarCoordinator.swift openlist/Services/AppSettings.swift \
  openlist/Services/ActiveTaskPolicy.swift openlist/Services/TodayAgenda.swift openlist/Services/WidgetSnapshotPublisher.swift \
  openlist/Services/WidgetCalendarBridge.swift openlist/Services/Navigator.swift openlist/Services/QuickCaptureRequest.swift \
  openlist/Services/NoteItemLink.swift openlist/Services/WidgetCommandProcessor.swift openlist/Services/WidgetLinkRouter.swift \
  Tools/WidgetActionChecks/main.swift
"$OUT/widget-action-checks" "$OUT" "$FIXTURE_ID"
