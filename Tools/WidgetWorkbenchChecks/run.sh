#!/bin/bash
# The app and its stand-ins are identical across all Workbench suites.
# check.sh gives them a private build directory and schedules them serially.
# A standalone run owns both its build and its fixtures.
set -euo pipefail
# A suite with its own launch protocol (a sandbox or a test server) can
# request only the compiled binary while reusing the same tested module.
binary=
if [[ $1 == --compile-only ]]; then
    binary=$2
    shift 2
fi
suite=$1
harness=$2
shift 2
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
BUILD=${OPENLIST_CHECK_BUILD:-$OUT}
SUPPORT=Tools/WidgetWorkbenchChecks/Support.swift
FLAGS=(-wmo -swift-version 6 -default-isolation MainActor -suppress-warnings -DDEBUG
    -enable-upcoming-feature InferIsolatedConformances -enable-upcoming-feature NonisolatedNonsendingByDefault
    -enable-upcoming-feature MemberImportVisibility -target arm64-apple-macos27.0)

if [[ ! -f "$BUILD/OpenlistWorkbench.o" ]]; then
    SOURCES=()
    while IFS= read -r file; do SOURCES+=("$file"); done < <(find "$@" -name '*.swift' \
        ! -name MCPIntegration.swift ! -name MCPStoreAdapter.swift ! -name MCPTools.swift ! -name openlistApp.swift \
        ! -path Shared/ReviewSession.swift ! -path Shared/AppGroup.swift | sort)
    # Emit the module alongside the object so Swift only type-checks the app once.
    xcrun swiftc "${FLAGS[@]}" -parse-as-library -enable-testing -module-name OpenlistWorkbench \
        -no-emit-module-separately-wmo -emit-module -emit-module-path "$BUILD/OpenlistWorkbench.swiftmodule" \
        -emit-object -o "$BUILD/OpenlistWorkbench.o" "${SOURCES[@]}" "$SUPPORT"
fi

CHECKS=(Tools/WidgetWorkbenchChecks/FixtureClock.swift)
for file in "$harness"/*.swift; do
    if [[ "$file" != "$SUPPORT" && "$file" != "${CHECKS[0]}" ]]; then CHECKS+=("$file"); fi
done
xcrun swiftc "${FLAGS[@]}" -I "$BUILD" "$BUILD/OpenlistWorkbench.o" "${CHECKS[@]}" -o "${binary:-$OUT/$suite-checks}"
if [[ -n "$binary" ]]; then exit 0; fi
mkdir "$OUT/container"
if [[ "$suite" == widget-workbench ]]; then
    # Pin ReviewClock to Monday morning so Fit has enough of the week left.
    export OpenlistFixtureNow=2026-09-21T08:00:00
fi
"$OUT/$suite-checks" "$OUT/container" "$(uuidgen)"
