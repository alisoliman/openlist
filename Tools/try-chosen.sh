#!/bin/bash
# try-chosen.sh iphone|ipad: only for running chosen tests on GitHub's iOS 27.2. Never merged.
set -uo pipefail
cd "$(dirname "$0")/.."
case $1 in
iphone) T="unit TaskDetailContextUITests
    ScreensUITests/testTaskDetailEdits ScreensUITests/testStepsAndEstimate ScreensUITests/testTaskDetailScrollsClearOfItsFoot
    ScreensUITests/testWorkingPauseAndResume ListDocumentUITests/testReturnAddsTasksToTheSameSection" ;;
ipad) T="IPadShellUITests/testListShortcutOpensTaskDetailAndKeepsCaptureInThatList
    IPadShellUITests/testLargeTextKeepsTheActiveNoteAboveTheToolbar IPadShellUITests/testHistoryOpensInsideTheTaskColumn" ;;
esac
# As on a Mac of one's own, where a list of tests is allowed.
env -u GITHUB_ACTIONS -u GITHUB_EVENT_NAME -u GITHUB_OUTPUT OPENLIST_IOS_TEST="$(echo $T)" \
    OPENLIST_IOS_RUNTIME=com.apple.CoreSimulator.SimRuntime.iOS-27-2 ./Tools/run-ios-checks.sh --test-without-building
rc=$?
mkdir -p kept; cp build/ios/test.log "kept/$1.log"
exit $rc
