# Applications

Nine projects for macOS, the web, mobile devices and Minecraft Java Edition. Start with the guide for the app you want. Each guide explains how to run it, what to install first and which features need separate resources.

[Download the English release](https://github.com/pmatyi2008-code/Applications/releases/tag/v1.0.0) · [Verify the downloads](https://github.com/pmatyi2008-code/Applications/releases/download/v1.0.0/SHA256SUMS.txt) · [Report a problem](https://github.com/pmatyi2008-code/Applications/issues)

## Choose an app

| Project | What you can do | Getting started |
| --- | --- | --- |
| [WinBridge](WinBridge/) | Run compatible Windows programs on a Mac and manage separate environments. | [Build on macOS](WinBridge/#build) |
| [Bible](Biblia/) | Read all 66 books of the King James Version, navigate chapters and keep reading locally. | [Start the web reader](Biblia/#read-in-a-browser) |
| [Dashboard](Dashboard/) | Put a clock, weather, departures, calendar and a reading plan on one screen. | [Run locally](Dashboard/#quick-start) |
| [Homelab Station](Homelab-Station/) | Check Linux hosts and manage Docker Compose projects over SSH. | [Try the demo](Homelab-Station/#quick-start) |
| [Feny](Feny/) | Adjust a compatible external monitor from the Mac menu bar. | [DMG · 1.1](https://github.com/pmatyi2008-code/Applications/releases/download/v1.0.0/Feny-1.1-English.dmg) |
| [Rejtek](Rejtek/) | Show hidden Finder items and search for hidden files. | [DMG · 1.3.1](https://github.com/pmatyi2008-code/Applications/releases/download/v1.0.0/Rejtek-1.3.1-English.dmg) |
| [Klipstudio](Klipstudio/) | Cut vertical clips and review subtitles from local video. | [Prepare a clip](Klipstudio/#quick-start) |
| [Alkony100](Alkony100/) | Experiment with longer viewing distances and handheld lighting. | [Java agent](https://github.com/pmatyi2008-code/Applications/releases/download/v1.0.0/Alkony100.jar) |
| [AlkonyLight](AlkonyLight/) | Add handheld torch lighting while keeping standard view distance limits. | [Java agent](https://github.com/pmatyi2008-code/Applications/releases/download/v1.0.0/AlkonyLight.jar) |

## Installation notes

Both Mac downloads target Apple Silicon and macOS 13 or later. They are locally signed and have no Apple notarization. macOS may block them. Each project includes local build instructions. The two Java agents are for a specific Minecraft version. Read their compatibility notes before launching.

The other five projects ship as source. Clone the entire collection to keep shared files available.

```sh
git clone https://github.com/pmatyi2008-code/Applications.git
cd Applications
```

For a full download check, put the four release files and `SHA256SUMS.txt` in the same folder and run `shasum -a 256 -c SHA256SUMS.txt` there.

## Feedback and support

Please include your operating system, app version, steps to reproduce the issue and the outcome you expected. Remove names, login details, private addresses and tokens from logs and screenshots.

If these tools save you time, a star or a reproducible bug report helps. Financial support will be available through the **Sponsor** button once GitHub Sponsors is active.

## Credits and scope

Each project has its own dependencies and notices. The Minecraft utilities are independent projects. They are unaffiliated with Mojang and Microsoft. You supply your own games, accounts and licensed content. See the [WinBridge component notes](WinBridge/Resources/ThirdParty.md) for runtime sources.
