#!/bin/bash
# Runs every check suite, or only those named: ./Tools/check.sh ios-core voice
# OPENLIST_CHECK_JOBS=2 overlaps the large builds with the smaller fixtures.
# --build VERSION BUILD_NUMBER also schedules a release build in that group.
# OPENLIST_CHECK_KEEP_GOING=1 carries on after a failure and stops once five
# suites have failed, counting the build as one. It ends by naming what failed,
# what never ran and the command that reruns both.
set -euo pipefail
cd "$(dirname "$0")/.."
JOBS=${OPENLIST_CHECK_JOBS:-1}
VERSION=
if [[ ${1:-} == --build ]]; then
    if [[ -z ${2:-} || -z ${3:-} ]]; then
        echo "Usage: ./Tools/check.sh --build VERSION BUILD_NUMBER [SUITE ...]" >&2
        exit 2
    fi
    VERSION=$2
    BUILD_NUMBER=$3
    shift 3
    JOBS=${OPENLIST_CHECK_JOBS:-2}
fi
SUITES=(type-scale scheduling calendar-persistence calendar-runtime calendar-layout logic editor rich-text-parity capture shared-logic voice block-selection drag-payload bulk-action duplication reusable-copy fragment task-details-lifetime task-text export export-integration lifecycle application-quit visibility list-tasks label-merge task-history activity-heatmap search local-links widget reminder reminder-store inbox inbox-navigation library-backup trash list-cover nested-list sync sync-conflict widget-snapshot widget-action widget-workbench today next-pages mac-workflow ios-core signing mcp mcp-helper on-device)
if [[ $# -gt 0 ]]; then
    for suite in "$@"; do
        [[ -x "./Tools/run-$suite-checks.sh" ]] || { echo "No check suite named $suite" >&2; exit 1; }
    done
    SUITES=("$@")
fi
case "$JOBS" in
    1|2) ;;
    *) echo "OPENLIST_CHECK_JOBS must be 1 or 2" >&2; exit 2 ;;
esac
# Share builds only within this selection. The Workbench suites run on the
# large worker and the migration suites on the other, each group in order.
OPENLIST_CHECK_BUILD=$(mktemp -d)
trap 'rm -rf "$OPENLIST_CHECK_BUILD"' EXIT
export OPENLIST_CHECK_BUILD
if [[ $JOBS == 2 || ${OPENLIST_CHECK_KEEP_GOING:-} == 1 ]]; then
    set -- "${SUITES[@]}"
    if [[ -n $VERSION ]]; then set -- --build "$VERSION" "$BUILD_NUMBER" "$@"; fi
    python3 -B Tools/run-check-suites.py --jobs "$JOBS" "$@"
    exit
fi
for suite in "${SUITES[@]}"; do
    echo "Running $suite checks"
    "./Tools/run-$suite-checks.sh"
done
if [[ -n $VERSION ]]; then
    ./Tools/build-release.sh "$VERSION" "$BUILD_NUMBER"
fi
