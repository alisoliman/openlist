#!/bin/bash
# Sync conflicts found from the store's persistent history between two
# simulated devices' stores (`SyncConflictLog`): an import that writes over
# an edit not yet gone up is one; an exported edit, the same words, a later
# edit or a write on this device aren't. Settling, Undo and keeping them.
set -euo pipefail
cd "$(dirname "$0")/.."
FIXTURE_ID=$(uuidgen)
source Tools/CoreChecks/core.sh "Sync-$FIXTURE_ID"
xcrun swiftc "${CORE[@]}" -parse-as-library -suppress-warnings -o "$OUT/sync-conflict-checks" \
  Shared/ListIcon.swift Shared/WidgetSnapshot.swift Shared/WidgetKind.swift Tools/SyncChecks/ReviewSession.swift \
  openlist/Services/InlineMarkdown.swift openlist/Services/MarkdownExportPackage.swift openlist/Services/MarkdownExporter.swift \
  openlist/Services/SyncedTextDraft.swift openlist/Services/SyncConflicts.swift Tools/SyncConflictChecks/StoreLocation.swift \
  openlist/Services/ICloudConfiguration.swift openlist/Services/ICloudError.swift Tools/SyncConflictChecks/main.swift
mkdir "$OUT/devices"
"$OUT/sync-conflict-checks" "$OUT/devices" "$FIXTURE_ID"
