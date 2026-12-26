#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
xcrun swiftc -wmo -swift-version 6 -O -o "$OUT/calendar-layout-checks" \
    openlist/Model/CalendarTypes.swift \
    openlist/Views/CalendarOverlapLayout.swift \
    openlist/Planning/CalendarMonthGrid.swift \
    openlist/Views/TodaySchedule.swift \
    Tools/CalendarLayoutChecks/TodayScheduleChecks.swift \
    Tools/CalendarLayoutChecks/main.swift
"$OUT/calendar-layout-checks"
