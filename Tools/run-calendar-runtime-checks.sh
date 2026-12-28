#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
FIXTURE_ID=$(uuidgen)
source Tools/CoreChecks/core.sh "calendar-runtime-$FIXTURE_ID"
xcrun swiftc "${CORE[@]}" -o "$OUT/calendar-runtime-checks" \
  Tools/CalendarRuntimeChecks/ReviewSession.swift openlist/Services/AdaptiveScheduler.swift openlist/Services/ExternalCalendarSource.swift \
  openlist/Services/MacWorkMonitor.swift openlist/Services/CalendarCoordinator.swift Tools/CalendarRuntimeChecks/CalendarHistoryReset.swift \
  Tools/CalendarRuntimeChecks/WorkCompanionChecks.swift Tools/CalendarRuntimeChecks/WorkPresenceChecks.swift Tools/CalendarRuntimeChecks/main.swift
"$OUT/calendar-runtime-checks" "$FIXTURE_ID"
