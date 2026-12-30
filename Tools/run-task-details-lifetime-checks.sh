#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/CoreChecks/core.sh "task-details-lifetime-$(uuidgen)"
xcrun swiftc "${CORE[@]}" -o "$OUT/task-details-lifetime-checks" \
  Tools/ReusableCopyChecks/ReviewSession.swift openlist/Services/Store+BulkActions.swift openlist/Views/LabelPicker.swift \
  openlist/Views/AttachmentRow.swift openlist/Editor/BlockTextView.swift openlist/Editor/MarkdownInputRules.swift openlist/Editor/OutlinePolicy.swift \
  openlist/Services/FragmentClipboard.swift openlist/Services/FragmentContent.swift openlist/Services/FragmentMarkdown.swift \
  openlist/Services/InlineMarkdown.swift openlist/Services/Store+Fragments.swift openlist/Services/Navigator.swift openlist/Next/NextTheme.swift \
  openlist/Next/NextMotion.swift openlist/Next/NextTextLine.swift openlist/Next/NextPanels.swift openlist/Next/Workbench+TaskFields.swift \
  openlist/Interaction/InteractionFeedback.swift \
  openlist/Services/AppSettings.swift Tools/TaskDetailsLifetimeChecks/LifetimeSupport.swift Tools/TaskDetailsLifetimeChecks/main.swift
"$OUT/task-details-lifetime-checks"
