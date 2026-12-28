#!/bin/bash
# Compiles the models and the store as the module OpenlistCore and prints its folder.
# The folder is named after everything that goes in (this script, sources, compiler, SDK),
# so either of check.sh's workers, later runs and other checkouts can use a build that's
# there, and a changed file always makes a new one. OPENLIST_CHECK_BUILD won't do for it:
# check.sh removes that after each run. A file every store suite needs goes here; a file
# only some need stays in their scripts. Tools/EditorChecks/Support.swift stands in for
# notifications, and ReviewSession.swift names the run's media folder.
set -euo pipefail
FLAGS=(-wmo -swift-version 6 -default-isolation MainActor -parse-as-library -enable-testing -module-name OpenlistCore)
SOURCES=(openlist/Model/*.swift Shared/ListAccent.swift openlist/Next/NextEditorTypography.swift
  openlist/Services/Store.swift openlist/Services/Store+Trash.swift openlist/Services/Store+Activity.swift openlist/Services/Store+Blocks.swift openlist/Services/Store+Copies.swift openlist/Services/Store+Sync.swift
  openlist/Services/Store+Tasks.swift openlist/Services/Store+LabelMerge.swift openlist/Services/Store+Calendar.swift openlist/Services/Store+CompletionUndo.swift openlist/Services/Store+Capture.swift
  openlist/Services/BlockTree.swift openlist/Services/RichTextCodec.swift openlist/Services/MediaStore.swift openlist/Services/EditorUndo.swift
  openlist/Services/DateParser.swift openlist/Services/RegexCache.swift openlist/Services/RecurrenceEngine.swift
  Tools/EditorChecks/Support.swift Tools/CoreChecks/ReviewSession.swift)
CACHE=${TMPDIR:-/tmp}
CACHE=${CACHE%/}/openlist-checks
COMPILER=$(xcrun swiftc --version 2>&1)
SDK=$(xcrun --show-sdk-path)
# An SDK update can keep the path, so its settings, which hold the version, count too.
sums() { shasum -a 256 "$0" "$SDK/SDKSettings.json" "${SOURCES[@]}"; }
SUMS=$(sums)
BUILD=$CACHE/core-$(shasum -a 256 <<<"$COMPILER $SUMS" | cut -c1-20)
if [[ ! -f "$BUILD/OpenlistCore.o" || ! -f "$BUILD/OpenlistCore.swiftmodule" ]]; then
    mkdir -p "$CACHE"
    # Whoever comes second waits here, then finds the first one's build.
    if [[ "${1:-}" != locked ]]; then
        echo "Compiling the shared store code, or waiting up to 30 minutes for a run that is" >&2
        lockf -k -t 1800 "$CACHE/lock" bash "$0" locked && exit
        code=$?
        # lockf's own code for a wait that ran out.
        [[ $code != 75 ]] || echo "Another run held the shared build for 30 minutes. Run this again when it has ended." >&2
        exit "$code"
    fi
    NEW=$(mktemp -d "$CACHE/new.XXXXXX")
    trap 'rm -rf "$NEW"' EXIT
    xcrun swiftc "${FLAGS[@]}" -no-emit-module-separately-wmo -emit-module -emit-module-path "$NEW/OpenlistCore.swiftmodule" \
        -emit-object -o "$NEW/OpenlistCore.o" "${SOURCES[@]}" >&2
    # A file saved meanwhile would leave its code under the old name, for every checkout.
    [[ "$(sums)" == "$SUMS" ]] || { echo "A file of the shared build changed while it compiled. Run this again." >&2; exit 1; }
    # It names this checkout's files, and errors in another checkout would point at them.
    rm -f "$NEW/OpenlistCore.swiftsourceinfo"
    rm -rf "$BUILD"
    mv "$NEW" "$BUILD"
    # About 10 MB each: keep the eight used last, and any a suite may still be about to link.
    ls -dt "$CACHE"/core-* | tail -n +9 | while IFS= read -r old; do find "$old" -maxdepth 0 -mmin +60 -exec rm -rf {} +; done
fi
touch "$BUILD"
echo "$BUILD"
