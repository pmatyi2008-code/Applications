# WinBridge

WinBridge organizes Windows installers and installed programs in a Mac library. Separate Wine environments let you try a different engine or graphics option for one title while keeping other programs independent.

## Install a Windows program

1. Open WinBridge and select an EXE or MSI. You can also drag a file or folder into the window.
2. If the installer came with BIN, CAB or other companion files, keep all parts together and select the entire folder. A missing file can trigger a request for another disk.
3. Complete the installer, then select the installed program in the library. Keep your previous environment while you check that the program starts and your files are present.
4. If rendering fails, check the per-program graphics options. The Factorio shader fix is specific to that game. Compatibility varies by program, engine and macOS version.

## Build

Use macOS 14 or newer with Xcode command line tools, Python 3 and an internet connection. On Apple Silicon, x86 components may require Rosetta. Run these commands from this directory.

```sh
zsh Scripts/test.zsh
zsh Scripts/build.zsh
open build/WinBridge.app
```

The build script fetches third-party engine archives into `Vendor/`. Review [the dependency list](Resources/ThirdParty.md) before building. The Steam WineCX path requires macOS 26 or later. The source release omits the prebuilt engines, Windows programs, accounts and game files.

## Minecraft

The Java Edition shortcut uses the official launcher. The optional Bedrock frontend is experimental and requires Apple Silicon, macOS 15 or newer, a compatible runtime and a Microsoft account entitled to the Windows edition. It is a separate build.

Prepare the [Bedrock for Mac backend](https://github.com/1JRobertson/bedrock-mac/releases/tag/v0.3.0-source.10) in `build/bedrock-mac-0.3.0-source.10` following its upstream build and graphics checks. Run `python3 Scripts/package-bedrock.py` before the main build. The build picks up a verified `build/WinBridge Bedrock.app` if present. A standalone checkout has no working game runtime.

Only run installers you trust. Wine programs can access files available to your macOS user. Back up saves before replacing or removing an environment.
