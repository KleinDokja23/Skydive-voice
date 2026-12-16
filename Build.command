#!/bin/zsh
# Optional local build for macOS 26 and Apple Command Line Tools.
set -euo pipefail
cd "${0:A:h}"
# A sync provider can restore FinderInfo after a successful signature check.
# Stage beside the finished app, outside the checkout by default.
build="${JARVIS_BUILD_DIR:-$HOME/Library/Developer/JarvisVoice/Build}"
mkdir -p "$build"
build="${build:A}"
output="$build/JarvisVoice.app"
if [[ -L "$output" || -e "$output" ]]; then
    identifier=$(/usr/bin/plutil -extract CFBundleIdentifier raw "$output/Contents/Info.plist" 2>/dev/null || true)
    if [[ -L "$output" || "$identifier" != "$(/usr/bin/plutil -extract CFBundleIdentifier raw Info.plist)" ]]; then
        echo "Cannot replace an unrelated app or symlink at $output" >&2
        exit 1
    fi
fi
stage="$(/usr/bin/mktemp -d "$build/.JarvisBuild.XXXXXXXX")"
verified=false
cleanup_build() {
    if [[ "$verified" != true && -d "$stage/previous.app" ]]; then
        if [[ ! -e "$output" ]] && /bin/mv "$stage/previous.app" "$output"; then
            echo "Restored the previous build." >&2
        else
            echo "Previous build retained at $stage/previous.app" >&2
            return 1
        fi
    fi
    /bin/rm -rf -- "$stage"
}
trap cleanup_build EXIT
app="$stage/JarvisVoice.app"
cache="${JARVIS_CACHE:-${TMPDIR:-/tmp}/JarvisVoice-Modules}"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$cache"
/bin/cp -X Info.plist "$app/Contents/"
/bin/cp -X Resources/*.py "$app/Contents/Resources/"
/bin/cp -X Jarvis.icns "$app/Contents/Resources/"
/usr/bin/swiftc -swift-version 5 -O -whole-module-optimization -module-cache-path "$cache" Source/*.swift -o "$app/Contents/MacOS/JarvisVoice"
/usr/bin/codesign --force --sign - --timestamp=none "$app"
/usr/bin/codesign --verify --strict "$app"
if [[ -d "$output" ]]; then
    /bin/mv "$output" "$stage/previous.app"
fi
/bin/mv "$app" "$output"
if ! /usr/bin/codesign --verify --strict "$output"; then
    /bin/mv "$output" "$stage/failed.app"
    echo "Build failed. Choose a local, unsynced JARVIS_BUILD_DIR." >&2
    exit 1
fi
verified=true
echo "Built $output"
