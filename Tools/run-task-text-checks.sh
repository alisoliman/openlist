#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/CoreChecks/core.sh "task-text-$(uuidgen)"
xcrun swiftc "${CORE[@]}" -o "$OUT/task-text-checks" \
  openlist/Services/Store+BulkActions.swift openlist/Editor/BlockTextView.swift openlist/Editor/MarkdownInputRules.swift \
  openlist/Editor/OutlinePolicy.swift openlist/Services/FragmentClipboard.swift openlist/Services/FragmentContent.swift \
  openlist/Services/FragmentMarkdown.swift openlist/Services/InlineMarkdown.swift openlist/Services/Store+Fragments.swift \
  openlist/Services/Navigator.swift openlist/Services/NoteMarkdown.swift openlist/Next/NextTaskText.swift openlist/Next/NextNoteEditing.swift \
  Tools/TaskDetailsLifetimeChecks/LifetimeSupport.swift Tools/TaskTextChecks/main.swift
"$OUT/task-text-checks"
