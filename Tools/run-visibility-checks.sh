#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT

xcrun swiftc -wmo \
    -swift-version 6 -default-isolation MainActor \
    -o "$OUT/visibility-checks" \
    openlist/Model/Block.swift openlist/Model/TaskWhen.swift openlist/Model/TaskSource.swift openlist/Model/TrashMetadata.swift \
    openlist/Model/BlockKind.swift \
    openlist/Model/Recurrence.swift \
    openlist/Model/CalendarTypes.swift \
    openlist/Model/ListCover.swift openlist/Model/TaskList.swift openlist/Model/ListHierarchy.swift \
    Shared/ListAccent.swift \
    openlist/Services/ActiveTaskPolicy.swift \
    openlist/Next/NextCompletedFold.swift \
    Tools/VisibilityChecks/main.swift

"$OUT/visibility-checks"
