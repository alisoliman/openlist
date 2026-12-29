#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/CoreChecks/core.sh "editor-$(uuidgen)"
xcrun swiftc "${CORE[@]}" -o "$OUT/editor-checks" \
  openlist/Services/Store+BulkActions.swift openlist/Services/Store+Fragments.swift openlist/Services/Navigator.swift \
  openlist/Services/SelectionCommandPolicy.swift openlist/Services/DragPayload.swift openlist/Services/SearchProjection.swift \
  openlist/Services/FragmentClipboard.swift openlist/Services/FragmentContent.swift openlist/Services/FragmentMarkdown.swift \
  openlist/Services/InlineMarkdown.swift openlist/Editor/BlockTextView.swift openlist/Editor/MarkdownInputRules.swift \
  openlist/Editor/SlashMenuLayout.swift openlist/Services/BlockTree+ListPage.swift openlist/Editor/OutlineEditor.swift \
  openlist/Editor/OutlinePolicy.swift openlist/Editor/SlashMenuDismissal.swift openlist/Editor/BlockDragAndDrop.swift \
  Tools/TaskDetailsLifetimeChecks/LifetimeSupport.swift Tools/EditorChecks/main.swift
"$OUT/editor-checks"
