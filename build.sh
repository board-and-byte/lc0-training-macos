#!/bin/bash
set -euo pipefail

project_dir=$(cd -- "$(dirname -- "$0")" && pwd)
build_dir="$project_dir/build"
bundle="$build_dir/Lc0 Training.app"
resources="$bundle/Contents/Resources"
helpers="$bundle/Contents/Helpers"
live_engine="$project_dir/../lc0-live-engine"
vendor_engine="$project_dir/vendor/lc0"

if [ "$(/usr/bin/uname -m)" != arm64 ]; then
    echo "Run this build in an Apple Silicon terminal." >&2
    exit 1
fi

if [ -d "$vendor_engine" ]; then
    engine_source="$vendor_engine"
    engine_build="$build_dir/lc0"
    export MACOSX_DEPLOYMENT_TARGET=14.0
    deployment_flag="-mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET"
    if [ ! -f "$engine_build/build.ninja" ]; then
        meson setup "$engine_build" "$engine_source" \
            --wrap-mode=nodownload --buildtype=release -Dmetal=enabled -Dgtest=false \
            -Dplain_cuda=false -Dopenblas=false -Dispc=false -Db_lto=false -Dnative_arch=false \
            -Dcpp_args="$deployment_flag" -Dcpp_link_args="$deployment_flag" \
            -Dobjc_args="$deployment_flag" -Dobjcpp_args="$deployment_flag"
    fi
    ninja -C "$engine_build" lc0
else
    engine_source="$live_engine/source"
    engine_build="$live_engine/release-macos14"
fi
if ! /usr/bin/vtool -show-build "$engine_build/lc0" | /usr/bin/grep -Eq '^[[:space:]]*minos 14\.0$'; then
    echo "The Metal engine must be built for macOS 14.0. Rebuild it in an empty build directory." >&2
    exit 1
fi

mkdir -p "$bundle/Contents/MacOS" "$resources" "$helpers" "$build_dir/Modules"
/usr/bin/swiftc -swift-version 5 -enable-bare-slash-regex -O -target arm64-apple-macos14.0 \
    -module-cache-path "$build_dir/Modules" "$project_dir"/Sources/*.swift \
    -o "$bundle/Contents/MacOS/Lc0Training"
/bin/cp "$project_dir/Info.plist" "$bundle/Contents/Info.plist"
/bin/cp "$project_dir/Resources/Lc0Training.icns" "$resources/Lc0Training.icns"
/bin/cp "$project_dir/Resources/build-training-client.sh" "$resources/"
if [ -f "$project_dir/Resources/LC0-Logo.jpg" ]; then
    /bin/cp "$project_dir/Resources/LC0-Logo.jpg" "$resources/LC0-Logo.jpg"
else
    /bin/rm -f -- "$resources/LC0-Logo.jpg"
fi
/bin/rm -f -- "$resources/LeelaArtwork.png"
pieces="$project_dir/Resources/ChessPieces/Classic"
# Remove generated piece resources before rebuilding an existing app bundle.
/bin/rm -rf -- "$resources/ChessPieces"
mkdir -p "$resources/ChessPieces/Classic"
for side in w b; do
    for piece in K Q R B N P; do
        /bin/cp "$pieces/$side$piece.png" "$resources/ChessPieces/Classic/"
    done
done
/bin/cp "$pieces/"*.txt "$resources/ChessPieces/Classic/"
/usr/bin/install -m 0755 "$engine_build/lc0" "$helpers/lc0"
/bin/cp "$engine_source/COPYING" "$resources/Lc0-COPYING.txt"
if [ -d "$vendor_engine" ]; then
    /bin/cp "$project_dir/patches/lc0-live.patch" "$resources/Lc0-Live.patch"
else
    /usr/bin/git -C "$engine_source" diff -- src/selfplay > "$resources/Lc0-Live.patch"
fi
cache="$engine_source/subprojects/packagecache"
licenses="$resources/EngineLicenses"
mkdir -p "$licenses"
/usr/bin/tar -xOf "$cache/abseil-cpp-20240722.0.tar.gz" abseil-cpp-20240722.0/LICENSE \
    > "$licenses/Abseil-LICENSE.txt"
for license in APACHE BSD GPL LGPL MINPACK MPL2 README; do
    /usr/bin/tar -xOf "$cache/eigen-3.4.0.tar.bz2" "eigen-3.4.0/COPYING.$license" \
        > "$licenses/Eigen-COPYING.$license.txt"
done

/usr/bin/plutil -lint "$bundle/Contents/Info.plist"
/usr/bin/codesign --force --sign - "$helpers/lc0"
/usr/bin/codesign --force --sign - "$bundle"
/usr/bin/codesign --verify --deep --strict "$bundle"
/usr/bin/file "$bundle/Contents/MacOS/Lc0Training"
