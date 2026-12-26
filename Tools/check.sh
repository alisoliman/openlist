#!/bin/bash
# Runs every check suite, or only those named: ./Tools/check.sh ios-core voice
# OPENLIST_CHECK_JOBS=2 overlaps the large builds with the smaller fixtures.
# OPENLIST_CHECK_KEEP_GOING=1 carries on after a failure, stops once five suites
# have failed, and ends with the command that reruns them.
set -euo pipefail
cd "$(dirname "$0")/.."
SUITES=(type-scale scheduling calendar-persistence calendar-runtime calendar-layout logic editor rich-text-parity capture shared-logic voice block-selection drag-payload bulk-action duplication reusable-copy fragment task-details-lifetime task-text export export-integration lifecycle application-quit visibility list-tasks label-merge task-history activity-heatmap search local-links widget reminder reminder-store inbox inbox-navigation library-backup trash list-cover nested-list sync sync-conflict widget-snapshot widget-action widget-workbench today next-pages mac-workflow ios-core signing mcp mcp-helper on-device)
if [[ $# -gt 0 ]]; then
    for suite in "$@"; do
        [[ -x "./Tools/run-$suite-checks.sh" ]] || { echo "No check suite named $suite" >&2; exit 1; }
    done
    SUITES=("$@")
fi
case "${OPENLIST_CHECK_JOBS:-1}" in
    1|2) ;;
    *) echo "OPENLIST_CHECK_JOBS must be 1 or 2" >&2; exit 2 ;;
esac
if [[ ${OPENLIST_CHECK_JOBS:-1} == 2 || ${OPENLIST_CHECK_KEEP_GOING:-} == 1 ]]; then
    exec python3 -B Tools/run-check-suites.py "${SUITES[@]}"
fi
for suite in "${SUITES[@]}"; do
    echo "Running $suite checks"
    "./Tools/run-$suite-checks.sh"
done
