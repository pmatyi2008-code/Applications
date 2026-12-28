#!/bin/zsh
set -eu
cd "${0:A:h}"
app=build/volume/Rejtek.app
mkdir -p build/Rejtek.iconset "$app/Contents/"{MacOS,Resources}
swift Icon.swift
python3 icns.py
cp Info.plist "$app/Contents/"
plutil -lint "$app/Contents/Info.plist"
swiftc -target arm64-apple-macosx13.0 -O main.swift Core.swift Model.swift -o "$app/Contents/MacOS/Rejtek"
codesign --force --sign - "$app"
codesign --verify --deep --strict --verbose "$app"
[[ -L build/volume/Applications ]] || ln -s /Applications build/volume/Applications
hdiutil create -fs HFS+ -format UDZO -volname Rejtek -srcfolder build/volume -ov build/Rejtek.dmg
hdiutil verify build/Rejtek.dmg
