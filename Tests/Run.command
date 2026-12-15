#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
stage="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/JarvisTests.XXXXXXXX")"
trap '/bin/rm -rf -- "$stage"' EXIT
cache="${JARVIS_CACHE:-${TMPDIR:-/tmp}/JarvisVoice-Modules}"
mkdir -p "$cache"
/usr/bin/swiftc -module-cache-path "$cache" Source/{Reply,Signal,Input}.swift Tests/Checks.swift -o "$stage/checks"
"$stage/checks" "$@"
