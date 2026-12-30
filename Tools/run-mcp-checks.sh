#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/tmp
export TMPDIR="$PWD/.build/tmp"
BUILD_OPTIONS=(--configuration debug)
if [[ -n "${OPENLIST_BUILD_JOBS:-}" ]]; then BUILD_OPTIONS+=(--jobs "$OPENLIST_BUILD_JOBS"); fi
# Keep this nonempty for macOS Bash 3.2's nounset handling of array expansion.
CHECK_FLAGS=(-DOPENLIST_CHECKS)
if [[ "${OPENLIST_DEV_CHECKS:-0}" == 1 ]]; then CHECK_FLAGS+=(-DDEBUG -DOPENLIST_DEV); fi
if [[ -n "${OPENLIST_SWIFT_BUILD_SYSTEM:-}" ]]; then
    case "$OPENLIST_SWIFT_BUILD_SYSTEM" in
        native|swiftbuild) BUILD_OPTIONS+=(--build-system "$OPENLIST_SWIFT_BUILD_SYSTEM") ;;
        *) echo "Unsupported Swift build system" >&2; exit 1 ;;
    esac
fi
swift test "${BUILD_OPTIONS[@]}" > .build/mcp-transport.log 2>&1 || { tail -100 .build/mcp-transport.log; exit 1; }
tail -8 .build/mcp-transport.log
swift build "${BUILD_OPTIONS[@]}" --product OpenlistMCP > .build/mcp-library.log 2>&1 || { tail -100 .build/mcp-library.log; exit 1; }
./Tools/update-mcp-notices.sh .build/checkouts --check
BIN=$(swift build "${BUILD_OPTIONS[@]}" --show-bin-path)
OUT=$(mktemp -d "$TMPDIR/mcp-store-checks.XXXXXX")
trap 'rm -rf "$OUT"' EXIT

# Support both SwiftPM's native and newer Swift Build output layouts.
FLAGS=(-I "$BIN" -I "$BIN/Modules" -L "$BIN" -lOpenlistMCP)
for directory in .build/checkouts/swift-atomics/Sources/_AtomicsShims/include \
    .build/checkouts/swift-system/Sources/CSystem/include \
    .build/checkouts/Yams/Sources/CYaml/include \
    .build/checkouts/swift-nio/Sources/CNIOWindows/include; do
    FLAGS+=(-I "$directory")
done
if [[ "$BIN" == "$PWD/.build/out/Products/"* ]]; then
    # Swift Build generates maps for C targets without a checked-in map.
    # Newer swift-nio releases provide their own, so use those when no
    # generated map exists for that target. Unmatched globs must stay empty.
    shopt -s nullglob
    GENERATED_MAPS=.build/out/Intermediates.noindex/GeneratedModuleMaps
    for map in "$GENERATED_MAPS"/CNIO*.modulemap; do
        FLAGS+=(-Xcc "-fmodule-map-file=$map")
    done
    shopt -u nullglob
else
    while IFS= read -r map; do FLAGS+=(-Xcc "-fmodule-map-file=$map"); done \
        < <(find "$BIN" -path '*/C*.build/module.modulemap' -type f)
fi
# Swift-nio also ships module maps for some C targets. Add each one only
# when the selected build system did not generate a map for that target.
shopt -s nullglob
for map in .build/checkouts/swift-nio/Sources/CNIO*/include/module.modulemap; do
    module=$(basename "$(dirname "$(dirname "$map")")")
    if [[ "$BIN" == "$PWD/.build/out/Products/"* ]]; then
        [[ ! -f "$GENERATED_MAPS/$module.modulemap" ]] || continue
    else
        [[ -z "$(find "$BIN" -path "*/$module.build/module.modulemap" -type f -print -quit)" ]] || continue
    fi
    FLAGS+=(-Xcc "-fmodule-map-file=$map")
done
shopt -u nullglob
xcrun swiftc -wmo -swift-version 6 -default-isolation MainActor -enable-upcoming-feature MemberImportVisibility "${FLAGS[@]}" "${CHECK_FLAGS[@]}" -o "$OUT/mcp-store-checks" \
    openlist/Model/*.swift Shared/ListAccent.swift Shared/AppGroup.swift Tools/MCPChecks/ReviewSession.swift openlist/Next/NextEditorTypography.swift \
    openlist/Services/Store.swift openlist/Services/Store+Trash.swift openlist/Services/Store+Activity.swift openlist/Services/Store+Blocks.swift openlist/Services/Store+Copies.swift openlist/Services/Store+Sync.swift \
    openlist/Services/Store+Tasks.swift openlist/Services/Store+LabelMerge.swift openlist/Services/Store+Calendar.swift openlist/Services/Store+CompletionUndo.swift openlist/Services/Store+Capture.swift \
    openlist/Services/BlockTree.swift openlist/Services/RichTextCodec.swift \
    openlist/Services/MediaStore.swift openlist/Services/EditorUndo.swift \
    openlist/Services/DateParser.swift openlist/Services/RegexCache.swift openlist/Services/RecurrenceEngine.swift \
    openlist/Services/ActiveTaskPolicy.swift openlist/Services/AppSettings.swift \
    openlist/Services/MCPTools.swift openlist/Services/MCPStoreAdapter.swift openlist/Services/MCPCalendarAccess.swift openlist/Editor/OutlinePolicy.swift \
    openlist/Services/MCPTokenStore.swift openlist/Services/MCPIntegration.swift openlist/Services/{MCPTaskEvents,DotWebhook,DotHTTPS}.swift \
    openlist/Services/AgentChangeLog.swift openlist/Services/StoreLocation.swift openlist/Services/Store+When.swift \
    openlist/Next/Workbench+TaskFields.swift openlist/Services/NextLibraryCore.swift openlist/Services/BlockTree+ListPage.swift \
    openlist/Services/TodayAgenda.swift \
    Tools/EditorChecks/Support.swift Tools/MCPChecks/HelperRoundTrip.swift Tools/MCPChecks/TaskEvents.swift Tools/MCPChecks/main.swift
HELPER=${OPENLIST_MCP_HELPER:-"$OUT/openlist-mcp"}
if [[ -z "${OPENLIST_MCP_HELPER:-}" ]]; then
    xcrun swiftc -wmo -swift-version 6 -parse-as-library "${CHECK_FLAGS[@]}" -o "$HELPER" \
        OpenlistMCPHelper/*.swift openlist/Handoffs/HandoffWire.swift openlist/Handoffs/HandoffLine.swift
fi
[[ -x "$HELPER" ]] || { echo "MCP helper is missing: $HELPER" >&2; exit 1; }
OPENLIST_MCP_HELPER="$HELPER" ./Tools/run-chatgpt-checks.sh "${FLAGS[@]}"
python3 -B Tools/DotSetup/verify_embedded.py
FIXTURE_ID=$(uuidgen)
"$OUT/mcp-store-checks" "$OUT/MCP.store" "$FIXTURE_ID" prepare "$HELPER"
"$OUT/mcp-store-checks" "$OUT/MCP.store" "$FIXTURE_ID" reopen "$HELPER"
