#!/bin/zsh
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
SOURCE="$ROOT/build/WinBridge.app"
APPLICATIONS="$HOME/Applications"
DESTINATION="$APPLICATIONS/WinBridge.app"
[[ -d "$SOURCE/Contents" ]] || { print -u2 "Run build.zsh first."; exit 1; }
mkdir -p "$APPLICATIONS"
STAGING=$(mktemp -d "$APPLICATIONS/.WinBridge-install.XXXXXX")
trap 'rm -rf "$STAGING"' EXIT
ditto "$SOURCE" "$STAGING/WinBridge.app"

if [[ -e "$DESTINATION" ]]; then
    IDENTIFIER=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$DESTINATION/Contents/Info.plist" 2>/dev/null || true)
    [[ "$IDENTIFIER" == "local.winbridge.app" ]] || { print -u2 "Another application already exists at the destination."; exit 1; }
    BACKUP="$APPLICATIONS/WinBridge.previous-$(date +%Y%m%d-%H%M%S).app"
    [[ ! -e "$BACKUP" ]] || { print -u2 "The backup location already exists."; exit 1; }
    mv "$DESTINATION" "$BACKUP"
    if ! mv "$STAGING/WinBridge.app" "$DESTINATION"; then
        mv "$BACKUP" "$DESTINATION"
        exit 1
    fi
    print -r -- "Previous version: $BACKUP"
else
    mv "$STAGING/WinBridge.app" "$DESTINATION"
fi
print -r -- "Installed: $DESTINATION"
