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
# A library written by the Block model of before Openlist 2030.
PRE2030_MODELS=()
for model in openlist/Model/*.swift; do
    case "$model" in
        */Block.swift|*/LibraryBackup.swift|*/LibraryBackupRecords.swift|*/LibraryBackupSettings.swift) ;;
        *) PRE2030_MODELS+=("$model");;
    esac
done
xcrun swiftc -wmo -swift-version 6 -default-isolation MainActor -parse-as-library -o "$OUT/pre-2030-fixture" \
  "${PRE2030_MODELS[@]}" Tools/LibraryBackupChecks/Pre2030Block.swift Tools/LibraryBackupChecks/Pre2030Compatibility.swift Tools/LibraryBackupChecks/Pre2030Fixture.swift \
  Shared/ListAccent.swift Shared/ReviewSession.swift openlist/Services/MediaStore.swift openlist/Services/BlockTree.swift
mkdir -p "$OUT/Pre2030"
"$OUT/pre-2030-fixture" "$OUT/Pre2030/Source.store"
"$OUT/library-backup-checks" "$OUT/Pre2030" read-pre2030
