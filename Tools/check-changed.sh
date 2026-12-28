#!/bin/bash
# Runs the check suites CI would run for your change: for every file that differs from
# where this branch left origin/main, committed or not. If it can't tell, it runs them all.
#   ./Tools/check-changed.sh --list   shows the files and the suites, and runs nothing
# OPENLIST_CHECK_JOBS works as in check.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
LIST=
case "$*" in
    "") ;;
    --list) LIST=1 ;;
    *) echo "Usage: ./Tools/check-changed.sh [--list]" >&2; exit 2 ;;
esac
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT

# Takes the suites to run, or none for all of them.
run() {
    rm -rf "$OUT"
    [[ -z "$LIST" ]] || exit 0
    # Replaces this process, so that stopping it stops check.sh.
    exec ./Tools/check.sh "$@"
}

run_all() {
    echo "$1, so every suite is needed."
    echo "Not run here: a release build and the iOS tests, which this change may need too"
    run
}

# The untracked files, then all that differs from the commit where this branch left
# origin/main. Git fails unless there is exactly one. It does without its file watcher,
# which can take minutes to start on a busy Mac.
{
    git -c core.fsmonitor=false ls-files --others --exclude-standard -z &&
        git -c core.fsmonitor=false diff --merge-base refs/remotes/origin/main --no-renames --name-only -z --
} > "$OUT/files" || run_all "Can't compare this checkout with origin/main"
FILES=()
while IFS= read -r -d '' file; do FILES+=("$file"); done < "$OUT/files"
if [[ ${#FILES[@]} -eq 0 ]]; then
    echo "Nothing has changed since this branch left origin/main. No suite is needed."
    exit 0
fi
echo "Changed since this branch left origin/main:"
printf '  %s\n' "${FILES[@]}"

# One call for the whole list. xargs would split a long one and leave several answers.
# Here the call fails instead, and every suite runs.
PLAN=$(python3 -B Tools/ci-scope.py --files "${FILES[@]}" 2> "$OUT/log") || {
    cat "$OUT/log" >&2
    run_all "Tools/ci-scope.py failed"
}
answer() { sed -n "s/^$1=//p" <<< "$PLAN"; }
CHECK=$(answer check)
SUITES=$(answer suites)
case "$CHECK" in
    none) echo "No Mac suite is needed." ;;
    full|ios) echo "Suites: ${SUITES:-all, because one of these is part of CI or a file no suite names}" ;;
    *) run_all "Tools/ci-scope.py gave no answer" ;;
esac
if [[ "$(answer release)" == true ]]; then echo "Not run here: a release build"; fi
if [[ "$(answer ios)" == true ]]; then
    echo "Not run here: iOS test parts $(answer parts | sed 's/[][,]//g; s|[123]|&/3|g; s/4/ipad/')" \
        "(OPENLIST_IOS_PART=<part> ./Tools/run-ios-checks.sh)"
fi
# shellcheck disable=SC2086 # one suite name per word
[[ "$CHECK" == none ]] || run $SUITES
