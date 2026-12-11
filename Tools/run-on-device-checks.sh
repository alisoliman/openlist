#!/bin/bash
# The on-device intelligence's plumbing, without a model: suggested steps
# cleaned and limited (`StepSuggester`), a meeting's transcript cut into parts
# the model can read, its action items deduplicated and dated, and a meeting
# recorded from a fixture into notes (`MeetingNotes`). The model itself is
# never asked here; the checks run in a language it doesn't speak.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
xcrun swiftc -wmo -swift-version 6 -default-isolation MainActor -DDEBUG \
  -enable-upcoming-feature InferIsolatedConformances -enable-upcoming-feature NonisolatedNonsendingByDefault \
  -enable-upcoming-feature MemberImportVisibility -o "$OUT/on-device-checks" \
  openlist/Model/*.swift Shared/ListAccent.swift Shared/ReviewSession.swift Shared/CompactText.swift openlist/Next/NextEditorTypography.swift \
  openlist/Services/Store.swift openlist/Services/Store+Trash.swift openlist/Services/Store+Activity.swift openlist/Services/Store+Blocks.swift openlist/Services/Store+Copies.swift openlist/Services/Store+Sync.swift \
  openlist/Services/Store+Tasks.swift openlist/Services/Store+LabelMerge.swift openlist/Services/Store+Calendar.swift openlist/Services/Store+CompletionUndo.swift openlist/Services/Store+Capture.swift \
  openlist/Services/BlockTree.swift openlist/Services/BlockTree+ListPage.swift openlist/Editor/OutlinePolicy.swift openlist/Services/RichTextCodec.swift \
  openlist/Services/MediaStore.swift openlist/Services/EditorUndo.swift \
  openlist/Services/DateParser.swift openlist/Services/RegexCache.swift openlist/Services/RecurrenceEngine.swift \
  openlist/Services/AppSettings.swift openlist/Services/CaptureDraft.swift openlist/Services/NextLibraryCore.swift \
  openlist/Services/SpokenCapture.swift openlist/Services/SpokenCorrection.swift openlist/Services/VoiceTaskInterpreter.swift openlist/Services/VoiceListener.swift \
  openlist/Services/VoiceCapture.swift openlist/Next/NextFormat.swift \
  openlist/Services/QuickCaptureRequest.swift openlist/Services/QuickCaptureHotKey.swift \
  openlist/Services/OnDeviceModel.swift openlist/Services/StepSuggester.swift openlist/Services/MeetingNotes.swift openlist/Services/AskOpenlist.swift \
  Tools/EditorChecks/Support.swift Tools/OnDeviceChecks/main.swift
"$OUT/on-device-checks"
