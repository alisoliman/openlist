#!/bin/bash
# Compiles the app's own logic sources against a set of assertions and runs
# them. No Xcode target needed.
set -euo pipefail

cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT

# 1. Date and duration parsing, note Markdown, recurrence, the change log's writes and saved changes — Foundation only.
xcrun swiftc -wmo \
    -swift-version 6 -O \
    -o "$OUT/logic-checks" \
    openlist/Model/Recurrence.swift \
    openlist/Model/TaskWhen.swift \
    openlist/Services/RegexCache.swift \
    openlist/Services/DateParser.swift \
    openlist/Services/DurationText.swift \
    openlist/Services/NoteMarkdown.swift \
    openlist/Services/RecurrenceEngine.swift \
    openlist/Next/NextLogWrites.swift \
    openlist/Next/NextSavedChanges.swift \
    Tools/LogicChecks/main.swift

# 2. Rich-text splicing — needs AppKit and NXEditor's font metrics.
xcrun swiftc -wmo \
    -swift-version 6 -O \
    -o "$OUT/text-checks" \
    openlist/Model/BlockKind.swift \
    Shared/ListAccent.swift \
    openlist/Next/NextEditorTypography.swift \
    openlist/Services/RichTextCodec.swift \
    Tools/TextChecks/main.swift

# 3. SwiftUI's text line, which the Next UI's line boxes are fitted over, and its word wrap — needs AppKit and SwiftUI.
xcrun swiftc -wmo \
    -swift-version 6 -O \
    -o "$OUT/line-height-checks" \
    openlist/Next/NextTextLine.swift \
    openlist/Next/NextWordWrap.swift \
    Tools/LineHeightChecks/main.swift

"$OUT/logic-checks"
"$OUT/text-checks"
"$OUT/line-height-checks"
