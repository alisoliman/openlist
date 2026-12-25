#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/CoreChecks/core.sh "reminder-$(uuidgen)"
xcrun swiftc "${CORE[@]}" -o "$OUT/reminder-checks" \
  Shared/ReviewSession.swift openlist/Services/ReminderNotificationClient.swift openlist/Services/ReminderRecovery.swift \
  openlist/Services/TerminationDrain.swift openlist/Services/ReviewReminderClient.swift openlist/Services/NotificationService.swift \
  openlist/Services/NotificationDelegate.swift openlist/Services/DeadlineNotices.swift Tools/ReminderChecks/FakeClient.swift \
  Tools/ReminderChecks/TaskNotificationChecks.swift Tools/ReminderChecks/main.swift
"$OUT/reminder-checks"
