#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/CoreChecks/core.sh "fragment-$(uuidgen)"
xcrun swiftc "${CORE[@]}" -o "$OUT/fragment-checks" \
  Tools/InboxChecks/LegacyInboxMembership.swift openlist/Services/FragmentContent.swift openlist/Services/FragmentMarkdown.swift \
  openlist/Services/FragmentClipboard.swift openlist/Services/Store+Fragments.swift openlist/Services/InlineMarkdown.swift \
  openlist/Editor/MarkdownInputRules.swift openlist/Editor/OutlinePolicy.swift Tools/FragmentChecks/main.swift
"$OUT/fragment-checks" "$OUT/Copies.store" write
"$OUT/fragment-checks" "$OUT/Copies.store" reopen
