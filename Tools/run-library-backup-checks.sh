#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
xcrun swiftc -wmo -swift-version 6 -default-isolation MainActor -o "$OUT/library-backup-checks" \
  openlist/Model/*.swift Tools/InboxChecks/LegacyInboxMembership.swift Shared/ListAccent.swift Shared/ReviewSession.swift Shared/AppGroup.swift \
  openlist/Services/LibraryBackupPackage.swift openlist/Services/LibrarySnapshots.swift openlist/Services/BackupStagedStore.swift openlist/Services/BackupSnapshotReader.swift openlist/Services/LibraryRestoreStorage.swift \
  openlist/Services/MediaStore.swift openlist/Services/BlockTree.swift \
  openlist/Services/ICloudConfiguration.swift openlist/Services/ICloudError.swift \
  openlist/Services/RichTextCodec.swift openlist/Next/NextEditorTypography.swift Tools/LibraryBackupChecks/main.swift
"$OUT/library-backup-checks" "$OUT/Fixture" write
"$OUT/library-backup-checks" "$OUT/Fixture" reopen
"$OUT/library-backup-checks" "$OUT/ClosedSource" prepare-closed
"$OUT/library-backup-checks" "$OUT/ClosedSource" read-closed
# Simulate opening an untouched library after SQLite checkpointed the WAL
# on a clean shutdown. Only this disposable fixture is opened by sqlite3.
/usr/bin/sqlite3 "$OUT/ClosedSource/Source.store" 'PRAGMA wal_checkpoint(TRUNCATE)' > /dev/null
"$OUT/library-backup-checks" "$OUT/ClosedSource" read-cold-launch
# A library written by the Block model from before the planning fields.
PRE_PLANNING_MODELS=()
for model in openlist/Model/*.swift; do
    case "$model" in
        */Block.swift|*/LibraryBackup.swift|*/LibraryBackupRecords.swift|*/LibraryBackupSettings.swift) ;;
        *) PRE_PLANNING_MODELS+=("$model");;
    esac
done
xcrun swiftc -wmo -swift-version 6 -default-isolation MainActor -parse-as-library -o "$OUT/pre-planning-fixture" \
  "${PRE_PLANNING_MODELS[@]}" Tools/LibraryBackupChecks/PrePlanningBlock.swift Tools/LibraryBackupChecks/PrePlanningCompatibility.swift Tools/LibraryBackupChecks/PrePlanningFixture.swift \
  Shared/ListAccent.swift Shared/ReviewSession.swift openlist/Services/MediaStore.swift openlist/Services/BlockTree.swift
mkdir -p "$OUT/PrePlanning"
"$OUT/pre-planning-fixture" "$OUT/PrePlanning/Source.store"
"$OUT/library-backup-checks" "$OUT/PrePlanning" read-pre-planning
