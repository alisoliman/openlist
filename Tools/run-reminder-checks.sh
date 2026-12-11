#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
xcrun swiftc -wmo -swift-version 6 -default-isolation MainActor -o "$OUT/reminder-checks" \
  openlist/Model/*.swift Shared/ListAccent.swift Shared/ReviewSession.swift openlist/Next/NextEditorTypography.swift \
  openlist/Services/BlockTree.swift openlist/Services/MediaStore.swift openlist/Services/RichTextCodec.swift \
  openlist/Services/ReminderNotificationClient.swift openlist/Services/ReminderRecovery.swift \
  openlist/Services/TerminationDrain.swift openlist/Services/ReviewReminderClient.swift openlist/Services/NotificationService.swift openlist/Services/NotificationDelegate.swift openlist/Services/DeadlineNotices.swift Tools/ReminderChecks/FakeClient.swift Tools/ReminderChecks/TaskNotificationChecks.swift Tools/ReminderChecks/main.swift
"$OUT/reminder-checks"
