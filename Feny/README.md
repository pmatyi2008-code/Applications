# Feny

Adjust a compatible external monitor from the macOS menu bar. Feny sends brightness commands over DDC/CI. A monitor, adapter or dock that blocks DDC/CI can prevent the display from responding.

## Use

1. [Download Feny 1.1](https://github.com/pmatyi2008-code/Applications/releases/download/v1.0.0/Feny-1.1-English.dmg) on an Apple Silicon Mac running macOS 13 or later. Open the disk image and drag Feny into Applications.
2. Enable DDC/CI in your monitor's own menu. Open Feny and use the brightness control in the menu bar.
3. To use the brightness keys, enable F1 and F2 in Feny and review the permission request. If the screen does not respond, try a direct display connection.

## Build locally

Install Xcode command line tools and Python 3, then run `sh package.sh` from this directory. The script creates the icon, builds and locally signs the app, runs its self-test and verifies `Feny-1.1.dmg`. The downloaded image is locally signed without Apple notarization.
