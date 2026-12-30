#!/bin/bash
# Build without credentials. Signing and packaging are separate, explicit steps.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=${1:?Usage: build-release.sh VERSION BUILD_NUMBER}
BUILD_NUMBER=${2:?Usage: build-release.sh VERSION BUILD_NUMBER}
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Expected version X.Y.Z" >&2; exit 1; }
[[ "$BUILD_NUMBER" =~ ^[1-9][0-9]*$ ]] || { echo "Expected positive build number" >&2; exit 1; }
[[ $(uname -m) == arm64 ]] || { echo "Use an Apple Silicon build host" >&2; exit 1; }
mkdir -p build/release
DERIVED=build/release/DerivedData
# CI sets this to check that the Release configuration compiles and is put together
# right. It skips the optimiser, about 40% of the work. Such an app must never ship, so
# it goes in a folder of its own, where package-release.sh doesn't look.
CHECK_ONLY=()
if [[ "${OPENLIST_RELEASE_CHECK:-}" == 1 ]]; then
    DERIVED=build/release-check/DerivedData
    CHECK_ONLY=(SWIFT_OPTIMIZATION_LEVEL=-Onone GCC_OPTIMIZATION_LEVEL=0 DEBUG_INFORMATION_FORMAT=dwarf)
fi
xcodebuild -project openlist.xcodeproj -scheme openlist -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$DERIVED" \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO ${CHECK_ONLY[@]+"${CHECK_ONLY[@]}"} \
    MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" build \
    > build/release/build.log 2>&1 || { tail -100 build/release/build.log; exit 1; }
APP=$DERIVED/Build/Products/Release/Openlist.app
# The linker's debug map names every object file by its full path on this Mac.
# The dSYMs beside the app keep it for crash reports; the download doesn't.
for binary in "$APP/Contents/MacOS/openlist" "$APP/Contents/MacOS/openlist-mcp" \
    "$APP/Contents/PlugIns/OpenlistWidget.appex/Contents/MacOS/OpenlistWidget"; do
    xcrun strip -S "$binary"
done
# The ZIP holds only the app, so the app carries the licence.
cp LICENSE "$APP/Contents/Resources/LICENSE.txt"
python3 -B Tools/DotSetup/runtime.py embed "$APP"
./Tools/verify-release.sh "$APP" "$VERSION" "$BUILD_NUMBER" ${CHECK_ONLY[@]+unoptimised}
