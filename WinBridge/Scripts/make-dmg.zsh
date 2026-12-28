#!/bin/zsh
set -euo pipefail

cd "$(dirname "$0")/.."
build="$PWD/build"
app="$build/WinBridge.app"
helper="Contents/Helpers/WinBridge Bedrock.app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
volume="WinBridge $version"
target="$build/WinBridge-$version.dmg"
[[ ! -e "$target" ]] || { print -u2 "Disk image already exists: $target"; exit 1; }
[[ -x "$app/Contents/MacOS/WinBridge" && -x "$app/$helper/Contents/MacOS/WinBridgeBedrock" ]]
codesign --verify --deep --strict "$app/$helper"
python3 Scripts/check-runtime.py "$app"

work=$(mktemp -d "$build/dmg.XXXXXXXX")
stage="$work/stage"
mountpoint="$work/mount"
mounted=0
cleanup() {
    if (( mounted )); then
        hdiutil detach "$mountpoint" || return 1
    fi
    if [[ -f "$work/image.dmg" ]]; then
        print -u2 "Disk image pending verification: $work/image.dmg"
        return
    fi
    rm -rf "$work"
}
trap cleanup EXIT
mkdir "$stage" "$mountpoint"
ditto "$app" "$stage/WinBridge.app"
ditto "$app/$helper" "$stage/WinBridge Bedrock.app"
ln -s /Applications "$stage/Applications"
cat > "$stage/Getting-Started.txt" <<HELP
WinBridge $version

Drag the app into Applications, eject this image and open the installed copy.
Use the complete installer folder when a Windows app ships with multiple files.
WinBridge requires macOS 14 or later and Rosetta on Apple silicon. Compatibility varies.

WinBridge Bedrock requires an Apple silicon Mac, macOS 15+, Rosetta, Python 3,
an internet connection, 8 GB of free space and your own Minecraft for Windows license.
Check your Microsoft Store region and sign in with the account that owns the game.
This experimental local build is not notarized. Game files and accounts are not bundled.
HELP
print "Creating disk image…"
hdiutil create -quiet -fs HFS+ -volname "$volume" -format UDZO -imagekey zlib-level=5 -srcfolder "$stage" "$work/image.dmg"
hdiutil verify -quiet "$work/image.dmg"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$mountpoint" "$work/image.dmg"
mounted=1
[[ "$(readlink "$mountpoint/Applications")" == /Applications ]]
cmp "$stage/Getting-Started.txt" "$mountpoint/Getting-Started.txt"
cmp "$app/Contents/MacOS/WinBridge" "$mountpoint/WinBridge.app/Contents/MacOS/WinBridge"
python3 Scripts/check-runtime.py "$mountpoint/WinBridge.app"
for bundle in "$mountpoint/WinBridge Bedrock.app" "$mountpoint/WinBridge.app/$helper"; do
    codesign --verify --deep --strict "$bundle"
    /usr/bin/python3 -IB Tests/BedrockOffline.py "$bundle"
done
hdiutil detach "$mountpoint"
mounted=0
mv "$work/image.dmg" "$target"
ls -lh "$target"
