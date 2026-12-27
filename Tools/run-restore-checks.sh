#!/bin/bash
# Keep the four independent legacy writers. They all migrate to the same
# current model, so compile the reader once for the selection.
set -euo pipefail
cd "$(dirname "$0")/.."
writer=${1:?Expected a legacy store fixture executable}
shift
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
restore="${OPENLIST_CHECK_BUILD:-$OUT}/restore-checks"
if [[ ! -x "$restore" ]]; then
    xcrun swiftc -wmo -swift-version 6 -default-isolation MainActor -parse-as-library -o "$restore" \
      openlist/Model/*.swift Tools/InboxChecks/LegacyInboxMembership.swift Shared/ListAccent.swift Shared/ReviewSession.swift Shared/AppGroup.swift openlist/Next/NextEditorTypography.swift \
      openlist/Services/LibraryBackupPackage.swift openlist/Services/BackupStagedStore.swift openlist/Services/BackupSnapshotReader.swift openlist/Services/LibraryRestoreStorage.swift \
      openlist/Services/MediaStore.swift openlist/Services/BlockTree.swift openlist/Services/ICloudConfiguration.swift openlist/Services/ICloudError.swift \
      Tools/InboxChecks/RestoreChecks.swift
fi
mkdir "$OUT/Original"
"$writer" "$OUT/Original/Openlist.store"
"$restore" "$OUT" restore "$@"
"$restore" "$OUT" return
