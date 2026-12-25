#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
FIXTURE_ID=$(uuidgen)
source Tools/CoreChecks/core.sh "lifecycle-check-$FIXTURE_ID"
xcrun swiftc -wmo -swift-version 6 -default-isolation MainActor -parse-as-library -o "$OUT/legacy-calendar-fixture" \
  Tools/CalendarPersistenceChecks/Legacy/*.swift Tools/CalendarPersistenceChecks/LegacyFixture.swift \
  openlist/Model/ActivityEvent.swift openlist/Model/TaskActivityChange.swift openlist/Model/Attachment.swift openlist/Model/BlockKind.swift \
  openlist/Model/Recurrence.swift openlist/Model/SidebarSection.swift openlist/Model/TaskLabel.swift \
  Shared/ListAccent.swift openlist/Model/ListCover.swift openlist/Services/MediaStore.swift Tools/LifecycleChecks/ReviewSession.swift
xcrun swiftc "${CORE[@]}" -parse-as-library -o "$OUT/calendar-persistence-checks" \
  Tools/LifecycleChecks/ReviewSession.swift openlist/Services/ICloudConfiguration.swift openlist/Services/ICloudError.swift \
  Tools/CalendarPersistenceChecks/Checks.swift Tools/CalendarPersistenceChecks/CompletionChecks.swift
xcrun swiftc -wmo -swift-version 6 -default-isolation MainActor -parse-as-library -o "$OUT/legacy-completion-fixture" \
  Tools/CalendarPersistenceChecks/LegacyCompletionFixture.swift
"$OUT/legacy-calendar-fixture" "$OUT/Calendar.store" "$FIXTURE_ID"
"$OUT/calendar-persistence-checks" "$OUT/Calendar.store" "$FIXTURE_ID" migrate
"$OUT/calendar-persistence-checks" "$OUT/Calendar.store" "$FIXTURE_ID" reopen
"$OUT/calendar-persistence-checks" "$OUT/Calendar.store" "$FIXTURE_ID" verify-reset
"$OUT/legacy-completion-fixture" "$OUT/LegacyCompletion.store"
"$OUT/calendar-persistence-checks" "$OUT/LegacyCompletion.store" "$FIXTURE_ID" legacy-completion
