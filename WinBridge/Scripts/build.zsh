#!/bin/zsh
set -euo pipefail

ROOT=$(dirname "$0")
ROOT=$(cd "$ROOT/.." && pwd)
VENDOR="$ROOT/Vendor"
BUILD="$ROOT/build"
APP="$BUILD/WinBridge.app"
WINE_ARCHIVE="$VENDOR/WS12WineSikarugir10.0_6.tar.xz"
DXMT_ARCHIVE="$VENDOR/dxmt-v0.72-builtin.tar.gz"
DXVK_ARCHIVE="$VENDOR/dxvk-macOS-async-v1.10.3-20230507-repack.tar.gz"
DXVK_DIR="$VENDOR/dxvk-macOS-async-v1.10.3-20230507-repack"
DXVK_BUILTIN_ARCHIVE="$VENDOR/dxvk-macOS-async-v1.10.3-20230507-repack-builtin.tar.gz"
DXVK_BUILTIN_DIR="$VENDOR/dxvk-macOS-async-v1.10.3-20230507-repack-builtin"
CX_ARCHIVE="$VENDOR/winecx-gptk-4.7.3-Libraries.tar.gz"
CX_WINE="$VENDOR/WineCX/Libraries/Wine"
TEMPLATE_ARCHIVE="$VENDOR/Template-1.0.31.tar.xz"
TEMPLATE_FRAMEWORKS="$VENDOR/TemplateDeps/Template-1.0.31.app/Contents/Frameworks"
mkdir -p "$VENDOR" "$BUILD"

if [[ ! -f "$WINE_ARCHIVE" ]]; then
    curl -fL --output "$WINE_ARCHIVE" https://github.com/Sikarugir-App/Engines/releases/download/v1.0/WS12WineSikarugir10.0_6.tar.xz
fi
if [[ ! -f "$DXMT_ARCHIVE" ]]; then
    curl -fL --output "$DXMT_ARCHIVE" https://github.com/3Shain/dxmt/releases/download/v0.72/dxmt-v0.72-builtin.tar.gz
fi
if [[ ! -f "$TEMPLATE_ARCHIVE" ]]; then
    curl -fL --output "$TEMPLATE_ARCHIVE" https://github.com/Sikarugir-App/Template/releases/download/v1.0/Template-1.0.31.tar.xz
fi
if [[ ! -f "$DXVK_ARCHIVE" ]]; then
    curl -fL --output "$DXVK_ARCHIVE" https://github.com/Gcenx/DXVK-macOS/releases/download/v1.10.3-20230507-repack/dxvk-macOS-async-v1.10.3-20230507-repack.tar.gz
fi
if [[ ! -f "$DXVK_BUILTIN_ARCHIVE" ]]; then
    curl -fL --output "$DXVK_BUILTIN_ARCHIVE" https://github.com/Gcenx/DXVK-macOS/releases/download/v1.10.3-20230507-repack/dxvk-macOS-async-v1.10.3-20230507-repack-builtin.tar.gz
fi
if [[ ! -f "$CX_ARCHIVE" ]]; then
    curl -fL --output "$CX_ARCHIVE" https://github.com/dappermint/winecx-gptk/releases/download/runtime-v4.7.3/Libraries.tar.gz
fi
print -r -- "9da7ee0cbf386522f3a9906943726d9c3c125dbbd9ab120e3cde80e88d6091b2  $WINE_ARCHIVE" | shasum -a 256 -c
print -r -- "661eae8cc12c5ad900ecf3c76e7bacfda519b3eeb5ed5c44b48875b2373e89fe  $DXMT_ARCHIVE" | shasum -a 256 -c
print -r -- "acd1520ad105d8ef124a09c8e11a259a5dc8bdc565ad18e0e52693f9807b2477  $DXVK_ARCHIVE" | shasum -a 256 -c
print -r -- "810b1e5caf8ce975b784fae866a130ad23fa0ea233b0e5609cbc4a45f3ef6f00  $DXVK_BUILTIN_ARCHIVE" | shasum -a 256 -c
print -r -- "a4b5d63493f80698cce5cad8e7212d9a51c8292037b00c478f4652636fcfd331  $CX_ARCHIVE" | shasum -a 256 -c
print -r -- "39f8d3ee1bfbb6f106cddef7a6106159b49d4ac5427e7f138f1284e7091a81f5  $TEMPLATE_ARCHIVE" | shasum -a 256 -c
[[ -d "$VENDOR/wswine.bundle" ]] || tar -xJf "$WINE_ARCHIVE" -C "$VENDOR"
[[ -d "$VENDOR/v0.72" ]] || tar -xzf "$DXMT_ARCHIVE" -C "$VENDOR"
[[ -d "$DXVK_DIR" ]] || tar -xzf "$DXVK_ARCHIVE" -C "$VENDOR"
[[ -d "$DXVK_BUILTIN_DIR" ]] || tar -xzf "$DXVK_BUILTIN_ARCHIVE" -C "$VENDOR"
if [[ ! -x "$CX_WINE/bin/wine" ]]; then
    mkdir -p "$VENDOR/WineCX"
    tar -xzf "$CX_ARCHIVE" -C "$VENDOR/WineCX" 'Libraries/Wine'
fi
if [[ ! -f "$TEMPLATE_FRAMEWORKS/libinotify.0.dylib" ]]; then
    mkdir -p "$VENDOR/TemplateDeps"
    tar -xJf "$TEMPLATE_ARCHIVE" -C "$VENDOR/TemplateDeps" --exclude '*/SikarugirSdk.framework*' \
        'Template-1.0.31.app/Contents/Frameworks'
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Runtime" "$BUILD/ModuleCache"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
ditto "$VENDOR/wswine.bundle" "$APP/Contents/Resources/Runtime/wswine.bundle"
ditto "$CX_WINE" "$APP/Contents/Resources/Runtime/SteamWine"
# GPTK video shims are unused by the DXVK path.
rm -rf "$APP/Contents/Resources/Runtime/SteamWine/lib/gptk-video"
ditto "$TEMPLATE_FRAMEWORKS" "$APP/Contents/Frameworks"
WLIB="$APP/Contents/Resources/Runtime/wswine.bundle/lib/wine"
cp "$VENDOR/v0.72/x86_64-unix/winemetal.so" "$WLIB/x86_64-unix/"
cp "$VENDOR/v0.72/x86_64-windows/"*.dll "$WLIB/x86_64-windows/"
cp "$VENDOR/v0.72/i386-windows/"*.dll "$WLIB/i386-windows/"
GRAPHICS="$APP/Contents/Resources/Graphics"
mkdir -p "$GRAPHICS/DXVK/x64" "$GRAPHICS/DXVK/x32" \
    "$GRAPHICS/DXVK/Wine/x86_64-windows" "$GRAPHICS/DXVK/Wine/i386-windows" \
    "$APP/Contents/Resources/Vulkan"
cp "$DXVK_DIR/x64/"*.dll "$GRAPHICS/DXVK/x64/"
cp "$DXVK_DIR/x32/"*.dll "$GRAPHICS/DXVK/x32/"
cp "$DXVK_BUILTIN_DIR/x86_64-windows/"*.dll "$GRAPHICS/DXVK/Wine/x86_64-windows/"
cp "$DXVK_BUILTIN_DIR/i386-windows/"*.dll "$GRAPHICS/DXVK/Wine/i386-windows/"
cp "$ROOT/Resources/MoltenVK.json" "$APP/Contents/Resources/Vulkan/"
mkdir -p "$APP/Contents/Resources/Licenses"
cp "$ROOT/Resources/"*COPYING* "$APP/Contents/Resources/Licenses/"
cp "$ROOT/Resources/DXVK-LICENSE.txt" "$APP/Contents/Resources/Licenses/"
cp "$ROOT/Resources/ThirdParty.md" "$APP/Contents/Resources/Licenses/"
python3 "$ROOT/Scripts/check-runtime.py" "$APP"

xcrun swift -module-cache-path "$BUILD/ModuleCache" "$ROOT/Scripts/MakeIcon.swift" "$APP/Contents/Resources/WinBridge.icns"
for arch in arm64 x86_64; do
    xcrun swiftc -module-cache-path "$BUILD/ModuleCache" -swift-version 5 -parse-as-library -O -target "$arch-apple-macos14.0" \
        -framework SwiftUI -framework AppKit -framework UniformTypeIdentifiers \
        "$ROOT/Sources/"*.swift -o "$BUILD/WinBridge-$arch"
done
lipo -create "$BUILD/WinBridge-arm64" "$BUILD/WinBridge-x86_64" -output "$APP/Contents/MacOS/WinBridge"
if [[ -x "$BUILD/WinBridge Bedrock.app/Contents/MacOS/WinBridgeBedrock" ]]; then
    codesign --verify --deep --strict "$BUILD/WinBridge Bedrock.app"
    mkdir -p "$APP/Contents/Helpers"
    ditto "$BUILD/WinBridge Bedrock.app" "$APP/Contents/Helpers/WinBridge Bedrock.app"
fi
print -r -- "Built: $APP"
