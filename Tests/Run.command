#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
stage="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/JarvisTests.XXXXXXXX")"
trap '/bin/rm -rf -- "$stage"' EXIT
cache="${JARVIS_CACHE:-${TMPDIR:-/tmp}/JarvisVoice-Modules}"
mkdir -p "$cache"
/usr/bin/swiftc -module-cache-path "$cache" Source/{Reply,Signal,Input}.swift Tests/Checks.swift -o "$stage/checks"
"$stage/checks" "$@"

if (( ${argv[(I)--build]} )); then
    # Exercise the documented default without touching a developer's own app.
    export HOME="$stage/Test Home" JARVIS_CACHE="$cache"
    unset JARVIS_BUILD_DIR
    mkdir -p "$HOME"
    app="$HOME/Library/Developer/JarvisVoice/Build/JarvisVoice.app"
    ./Build.command
    /usr/bin/codesign --verify --strict "$app"
    touch "$app/Contents/Resources/obsolete.txt"
    ./Build.command
    [[ ! -e "$app/Contents/Resources/obsolete.txt" ]]
    /usr/bin/codesign --verify --strict "$app"
    echo "Clean build and rebuild passed strict signature verification"
fi
