#!/bin/bash
# Sync conflicts found from the store's persistent history between two
# simulated devices' stores (`SyncConflictLog`): an import that writes over
# an edit not yet gone up is one; an exported edit, the same words, a later
# edit or a write on this device aren't. Settling, Undo and keeping them.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
xcrun swiftc -wmo -swift-version 6 -default-isolation MainActor -parse-as-library -suppress-warnings \
  -o "$OUT/sync-conflict-checks" openlist/Model/*.swift Shared/ListAccent.swift Shared/ListIcon.swift Shared/WidgetSnapshot.swift Shared/WidgetKind.swift \
  Tools/SyncChecks/ReviewSession.swift openlist/Next/NextEditorTypography.swift \
  openlist/Services/Store.swift openlist/Services/Store+Trash.swift openlist/Services/Store+Activity.swift openlist/Services/Store+Blocks.swift openlist/Services/Store+Copies.swift \
  openlist/Services/Store+Tasks.swift openlist/Services/Store+LabelMerge.swift openlist/Services/Store+Calendar.swift openlist/Services/Store+CompletionUndo.swift openlist/Services/Store+Capture.swift openlist/Services/Store+Sync.swift \
  openlist/Services/BlockTree.swift openlist/Services/RichTextCodec.swift \
  openlist/Services/MediaStore.swift openlist/Services/EditorUndo.swift \
  openlist/Services/DateParser.swift openlist/Services/RegexCache.swift openlist/Services/RecurrenceEngine.swift \
  openlist/Services/InlineMarkdown.swift openlist/Services/MarkdownExportPackage.swift openlist/Services/MarkdownExporter.swift \
  openlist/Services/SyncedTextDraft.swift openlist/Services/SyncConflicts.swift Tools/SyncConflictChecks/StoreLocation.swift \
  openlist/Services/ICloudConfiguration.swift openlist/Services/ICloudError.swift \
  Tools/EditorChecks/Support.swift Tools/SyncConflictChecks/main.swift
mkdir "$OUT/devices"
"$OUT/sync-conflict-checks" "$OUT/devices" "$(uuidgen)"
