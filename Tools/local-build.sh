# Sourced by the scripts that build Openlist to try or test it. Sets LOCAL_BUILD to the
# arguments xcodebuild gets on your own Mac. CI builds one thing at a time and needs none.
#
# Xcode starts a compiler for every core, 0.2 to 0.8 GB each. One for every 4 GB of
# memory about halves what a build takes. The index is for searching in Xcode, which
# makes its own.
#   OPENLIST_BUILD_JOBS=8  start up to eight
LOCAL_BUILD=()
if [[ "${GITHUB_ACTIONS:-}" != true && "$OSTYPE" == darwin* ]]; then
    MOST=$(sysctl -n hw.ncpu)
    JOBS=${OPENLIST_BUILD_JOBS:-$(( $(sysctl -n hw.memsize) / 4294967296 ))}
    LOCAL_BUILD=(-jobs "$(( JOBS < 1 ? 1 : JOBS < MOST ? JOBS : MOST ))" COMPILER_INDEX_STORE_ENABLE=NO)
fi
