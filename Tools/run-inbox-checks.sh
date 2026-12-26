#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/CoreChecks/core.sh "inbox-$(uuidgen)"
LEGACY_MODELS=()
for model in openlist/Model/*.swift; do
    case "$model" in
        */Block.swift|*/TaskList.swift|*/Inbox*.swift|*/LibraryBackup.swift|*/LibraryBackupRecords.swift) ;;
        *) LEGACY_MODELS+=("$model");;
    esac
done
xcrun swiftc -wmo -swift-version 6 -default-isolation MainActor -parse-as-library -o "$OUT/legacy-inbox" \
  "${LEGACY_MODELS[@]}" Tools/InboxChecks/LegacyBlock.swift Tools/LibraryBackupChecks/PrePlanningCompatibility.swift Tools/InboxChecks/LegacyTaskList.swift Tools/InboxChecks/LegacyHierarchyCompatibility.swift Tools/InboxChecks/LegacyLibraryBackup.swift Tools/InboxChecks/LegacyLibraryBackupRecords.swift Shared/ListAccent.swift Tools/InboxChecks/ReviewSession.swift openlist/Services/MediaStore.swift openlist/Services/BlockTree.swift Tools/InboxChecks/LegacyFixture.swift
xcrun swiftc "${CORE[@]}" -o "$OUT/inbox-checks" \
  Tools/InboxChecks/LegacyInboxMembership.swift Tools/InboxChecks/ReviewSession.swift Shared/WidgetSnapshot.swift Shared/WidgetKind.swift \
  Shared/AppGroup.swift openlist/Services/Store+BulkActions.swift openlist/Services/ActiveTaskPolicy.swift \
  openlist/Services/WidgetSnapshotPublisher.swift openlist/Services/TodayAgenda.swift openlist/Services/Navigator.swift Tools/InboxChecks/main.swift
"$OUT/legacy-inbox" "$OUT/Legacy.store"
"$OUT/inbox-checks" "$OUT/Legacy.store" migrate
"$OUT/inbox-checks" "$OUT/Legacy.store" reopen
"$OUT/inbox-checks" "$OUT/Legacy.store" failure
"$OUT/inbox-checks" "$OUT/Legacy.store" verify-failure
xcrun swiftc -wmo -swift-version 6 -default-isolation MainActor -o "$OUT/inbox-restore-checks" \
  openlist/Model/*.swift Tools/InboxChecks/LegacyInboxMembership.swift Shared/ListAccent.swift Shared/ReviewSession.swift Shared/AppGroup.swift openlist/Next/NextEditorTypography.swift \
  openlist/Services/LibraryBackupPackage.swift openlist/Services/BackupStagedStore.swift openlist/Services/BackupSnapshotReader.swift openlist/Services/LibraryRestoreStorage.swift \
  openlist/Services/MediaStore.swift openlist/Services/BlockTree.swift openlist/Services/ICloudConfiguration.swift openlist/Services/ICloudError.swift \
  Tools/InboxChecks/RestoreChecks.swift
mkdir -p "$OUT/Restore/Original"
"$OUT/legacy-inbox" "$OUT/Restore/Original/Openlist.store"
"$OUT/inbox-restore-checks" "$OUT/Restore" restore
"$OUT/inbox-restore-checks" "$OUT/Restore" return
