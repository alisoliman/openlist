#!/bin/bash
# The UI-free logic the Mac screens and the iOS companion share (Today's set,
# the Inbox and No date queues, the task query language, capture, list page
# rows, list icons and the phone's compact wording), with the app targets'
# concurrency settings. The models and the store it links are compiled without
# the upcoming features. The same files type-check for iOS in run-ios-core-checks.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/CoreChecks/core.sh "shared-logic-$(uuidgen)"
xcrun swiftc "${CORE[@]}" \
  -enable-upcoming-feature InferIsolatedConformances -enable-upcoming-feature NonisolatedNonsendingByDefault \
  -enable-upcoming-feature MemberImportVisibility -o "$OUT/shared-logic-checks" \
  Shared/ListIcon.swift Shared/ReviewSession.swift Shared/CompactText.swift openlist/Services/BlockTree+ListPage.swift \
  openlist/Editor/OutlinePolicy.swift openlist/Services/AppSettings.swift openlist/Services/CaptureDraft.swift openlist/Services/SpokenCapture.swift \
  openlist/Services/SpokenCorrection.swift openlist/Services/NextLibraryCore.swift openlist/Services/InboxFiling.swift \
  openlist/Services/TaskQuery.swift openlist/Services/TodayAgenda.swift openlist/Planning/UpcomingTasks.swift openlist/Next/NextFormat.swift \
  openlist/Services/Store+When.swift openlist/Next/Workbench+TaskFields.swift SharediOS/SharedCaptures.swift Shared/AppGroup.swift \
  Tools/SharedLogicChecks/main.swift
"$OUT/shared-logic-checks"
