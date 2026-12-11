#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
export OPENLIST_COPY_CHECK_ID="task-details-lifetime-$(uuidgen)"
COPY_MEDIA_DIR="$HOME/Library/Application Support/Openlist-Review-$OPENLIST_COPY_CHECK_ID"
trap 'rm -rf "$OUT" "$COPY_MEDIA_DIR"' EXIT
xcrun swiftc -wmo -swift-version 6 -default-isolation MainActor -o "$OUT/task-details-lifetime-checks" \
  openlist/Model/*.swift Shared/ListAccent.swift Tools/ReusableCopyChecks/ReviewSession.swift openlist/Next/NextEditorTypography.swift \
  openlist/Services/Store.swift openlist/Services/Store+Trash.swift openlist/Services/Store+Activity.swift openlist/Services/Store+Blocks.swift openlist/Services/Store+Copies.swift openlist/Services/Store+Sync.swift \
  openlist/Services/Store+Tasks.swift openlist/Services/Store+LabelMerge.swift openlist/Services/Store+Calendar.swift \
  openlist/Services/Store+CompletionUndo.swift openlist/Services/Store+BulkActions.swift openlist/Services/Store+Capture.swift \
  openlist/Services/BlockTree.swift openlist/Services/RichTextCodec.swift \
  openlist/Services/MediaStore.swift openlist/Services/EditorUndo.swift \
  openlist/Services/DateParser.swift openlist/Services/RegexCache.swift openlist/Services/RecurrenceEngine.swift \
  openlist/Views/LabelPicker.swift openlist/Views/AttachmentRow.swift \
  openlist/Editor/BlockTextView.swift openlist/Editor/MarkdownInputRules.swift openlist/Editor/OutlinePolicy.swift \
  openlist/Services/FragmentClipboard.swift openlist/Services/FragmentContent.swift \
  openlist/Services/FragmentMarkdown.swift openlist/Services/InlineMarkdown.swift openlist/Services/Store+Fragments.swift \
  openlist/Services/Navigator.swift \
  openlist/Next/NextTheme.swift openlist/Next/NextMotion.swift openlist/Next/NextTextLine.swift openlist/Next/NextPanels.swift openlist/Next/Workbench+TaskFields.swift openlist/Services/AppSettings.swift \
  Tools/EditorChecks/Support.swift Tools/TaskDetailsLifetimeChecks/LifetimeSupport.swift Tools/TaskDetailsLifetimeChecks/main.swift
"$OUT/task-details-lifetime-checks"
