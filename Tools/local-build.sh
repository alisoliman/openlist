# Sourced by the scripts that build Openlist to try or test it. Sets LOCAL_BUILD to the
# arguments xcodebuild gets on your own Mac. CI builds one thing at a time on empty
# disks and needs none, and releases compile everything.
#
# Xcode starts a compiler for every core, 0.2 to 0.8 GB each. One for every 4 GB of
# memory about halves what a build takes. The index is for searching in Xcode, which
# makes its own.
#   OPENLIST_BUILD_JOBS=8  start up to eight
#
# Xcode's compilation cache is kept outside the checkout, so a new worktree or an emptied
# build folder reuses what another has compiled. Xcode names each result after the
# contents it came from, so a changed module always compiles again. Mapping the checkout
# to one name lets results fit any other checkout.
#   OPENLIST_BUILD_CACHE=off       build without it
#   OPENLIST_BUILD_CACHE=<folder>  keep it there (default ~/Library/Caches/openlist-build)
#   OPENLIST_BUILD_CACHE_LIMIT=2G  let it take less disk (default 3G)
LOCAL_BUILD=()
if [[ "${GITHUB_ACTIONS:-}" != true && "$OSTYPE" == darwin* ]]; then
    MOST=$(sysctl -n hw.ncpu)
    JOBS=${OPENLIST_BUILD_JOBS:-$(( $(sysctl -n hw.memsize) / 4294967296 ))}
    LOCAL_BUILD=(-jobs "$(( JOBS < 1 ? 1 : JOBS < MOST ? JOBS : MOST ))" COMPILER_INDEX_STORE_ENABLE=NO)
    CHECKOUT=$(pwd -P)
    case "${OPENLIST_BUILD_CACHE:-/}" in
        off|/*) ;;
        *) echo "OPENLIST_BUILD_CACHE must be off or a full path" >&2; exit 1 ;;
    esac
    # The list of mappings is split at spaces.
    if [[ "${OPENLIST_BUILD_CACHE:-}" != off && "$CHECKOUT" != *' '* ]]; then
        MAPPINGS="$CHECKOUT=/^openlist \$(DERIVED_DATA_DIR)=/^derived"
        # Xcode drops /private from most paths, but not from the packages' sources.
        if [[ "$CHECKOUT" == /private/* ]]; then MAPPINGS+=" ${CHECKOUT#/private}=/^openlist"; fi
        LOCAL_BUILD+=(COMPILATION_CACHE_ENABLE_CACHING=YES
            "COMPILATION_CACHE_CAS_PATH=${OPENLIST_BUILD_CACHE:-$HOME/Library/Caches/openlist-build}"
            "COMPILATION_CACHE_LIMIT_SIZE=${OPENLIST_BUILD_CACHE_LIMIT:-3G}"
            SWIFT_ENABLE_PREFIX_MAPPING=YES CLANG_ENABLE_PREFIX_MAPPING=YES
            "SWIFT_OTHER_PREFIX_MAPPINGS=$MAPPINGS" "CLANG_OTHER_PREFIX_MAPPINGS=$MAPPINGS")
    fi
fi
