#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
FIXTURE_ID=$(uuidgen)
source Tools/CoreChecks/core.sh "Sync-$FIXTURE_ID"
xcrun swiftc -wmo -swift-version 6 -default-isolation MainActor -parse-as-library \
  -o "$OUT/legacy-fixture" Tools/SyncChecks/LegacyModels.swift \
  openlist/Model/Recurrence.swift openlist/Model/ListCover.swift openlist/Services/MediaStore.swift \
  Tools/SyncChecks/ReviewSession.swift Tools/SyncChecks/LegacyFixture.swift
xcrun swiftc "${CORE[@]}" -parse-as-library -o "$OUT/sync-checks" \
  Shared/ListIcon.swift Shared/WidgetSnapshot.swift Shared/WidgetKind.swift Tools/SyncChecks/ReviewSession.swift \
  openlist/Services/InlineMarkdown.swift openlist/Services/MarkdownExportPackage.swift openlist/Services/MarkdownExporter.swift \
  openlist/Services/SyncedTextDraft.swift openlist/Services/ICloudConfiguration.swift openlist/Services/ICloudSyncState.swift \
  openlist/Services/ICloudSyncMonitor.swift openlist/Services/OutsideWrites.swift openlist/Services/TerminationDrain.swift openlist/Services/ICloudError.swift \
  openlist/Services/WidgetSnapshotPublisher.swift openlist/Services/ActiveTaskPolicy.swift openlist/Services/TodayAgenda.swift \
  Tools/CloudSyncChecks/PhaseCheckpoints.swift Tools/SyncChecks/Checks.swift
trap '"$OUT/sync-checks" "$OUT/Legacy.store" "$FIXTURE_ID" cleanup; rm -rf "$OUT"' EXIT
"$OUT/legacy-fixture" "$OUT/Legacy.store" "$FIXTURE_ID"
"$OUT/sync-checks" "$OUT/Legacy.store" "$FIXTURE_ID" migrate
"$OUT/sync-checks" "$OUT/Legacy.store" "$FIXTURE_ID" reopen
