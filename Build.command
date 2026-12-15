#!/bin/zsh
# Optional local build for macOS 26 and Apple Command Line Tools.
set -euo pipefail
cd "${0:A:h}"
stage="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/JarvisBuild.XXXXXXXX")"
trap '/bin/rm -rf -- "$stage"' EXIT
app="$stage/JarvisVoice.app"
cache="${JARVIS_CACHE:-${TMPDIR:-/tmp}/JarvisVoice-Modules}"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$cache"
/bin/cp -X Info.plist "$app/Contents/"
/bin/cp -X Resources/*.py "$app/Contents/Resources/"
/bin/cp -X Jarvis.icns "$app/Contents/Resources/"
/usr/bin/swiftc -swift-version 5 -O -whole-module-optimization -module-cache-path "$cache" Source/*.swift -o "$app/Contents/MacOS/JarvisVoice"
/usr/bin/codesign --force --sign - --timestamp=none "$app"
/usr/bin/codesign --verify --strict "$app"
output="$PWD/Build/JarvisVoice.app"
mkdir -p "$PWD/Build"
/usr/bin/ditto --norsrc --noextattr "$app" "$output"
/usr/bin/codesign --verify "$output"
echo "Built $output"
