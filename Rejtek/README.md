# Rejtek

Show or hide normally invisible files in Finder and locate hidden items in a chosen folder. The visibility setting applies to Finder windows across the Mac.

## Use

[Download Rejtek 1.3.1](https://github.com/pmatyi2008-code/Applications/releases/download/v1.0.0/Rejtek-1.3.1-English.dmg) on Apple Silicon with macOS 13 or newer. Open the disk image, drag Rejtek to Applications and launch it. Toggle **Show hidden files in Finder**. To find a specific item, choose a folder and search within it. Toggle visibility off when you are finished.

Hidden files often store settings. Check the full path before changing an item. If some results are missing, check whether the app can read the selected folder.

## Build locally

With Xcode command line tools and Python 3 installed, run `zsh build.sh` in this directory. The script generates the icon, compiles the Swift sources and packages the app. The downloadable build is locally signed without Apple notarization.
