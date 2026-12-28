#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
MODELS=()
for model in openlist/Model/*.swift; do
    case "$model" in
        */TaskList.swift) ;;
        *) MODELS+=("$model");;
    esac
done
xcrun swiftc -wmo -swift-version 6 -default-isolation MainActor -parse-as-library -o "$OUT/pre-nesting" \
  "${MODELS[@]}" Tools/NestedListChecks/PreNestingTaskList.swift \
  Tools/NestedListChecks/PreNestingCompatibility.swift Shared/ListAccent.swift Tools/InboxChecks/ReviewSession.swift \
  openlist/Services/MediaStore.swift openlist/Services/BlockTree.swift Tools/NestedListChecks/PreNestingFixture.swift
./Tools/run-restore-checks.sh "$OUT/pre-nesting" --with-cover
