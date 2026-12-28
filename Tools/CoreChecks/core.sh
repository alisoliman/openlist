# The start of a suite that checks the store: source it with a name for the run.
#   source Tools/CoreChecks/core.sh "capture-$(uuidgen)"
#   xcrun swiftc "${CORE[@]}" -o "$OUT/capture-checks" <only the files the core lacks>
# It makes OUT and removes it at the end with the run's media folder, and sets
# CORE to the arguments that link OpenlistCore and let every file see all of it.
# If a suite declares a type again, such as ReviewSession, only the suite's own files
# use that one; the core keeps its own.
export OPENLIST_CHECK_SESSION=${1:?a name for this run}
case "$OPENLIST_CHECK_SESSION" in
    *[!A-Za-z0-9-]*) echo "A run's name may only hold letters, digits and hyphens" >&2; exit 2 ;;
esac
OUT=$(mktemp -d)
MEDIA="$HOME/Library/Application Support/Openlist-Review-$OPENLIST_CHECK_SESSION"
trap 'rm -rf "$OUT" "$MEDIA"' EXIT
CORE_BUILD=$(bash Tools/CoreChecks/build.sh)
CORE=(-wmo -swift-version 6 -default-isolation MainActor -I "$CORE_BUILD"
    -Xfrontend -testable-import-module -Xfrontend OpenlistCore "$CORE_BUILD/OpenlistCore.o")
