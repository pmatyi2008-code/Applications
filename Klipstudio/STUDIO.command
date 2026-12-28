#!/bin/zsh
set -eu
cd -- "${0:A:h}"
export PATH="/Library/Frameworks/Python.framework/Versions/Current/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
contents=".work/Klipstudio.app/Contents"
mkdir -p "$contents/MacOS"
cp Studio-Info.plist "$contents/Info.plist"
binary="$contents/MacOS/Klipstudio"
if [[ ! -x "$binary" || studio.swift -nt "$binary" ]]; then
    swiftc -module-cache-path .work/swift-cache studio.swift -o "$binary"
fi
python3 studio.py prepare
if [[ "${1:-}" != "--prepare" ]]; then
   exec "$binary"
fi
