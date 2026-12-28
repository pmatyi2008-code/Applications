# Bible

An English reader with a portable web interface, iOS project and Android packaging tools. The included build prepares the 66 books and 31,102 verses of the King James Version. The reader opens at Genesis and remembers your reading position in local storage.

## Read in a browser

Keep the sibling `Dashboard` folder in the checkout. Python 3 reads its `king_james.json` file locally. Run the following in this directory.

```sh
python3 prepare.py
python3 -m http.server 8080 --bind 127.0.0.1 --directory Portable/web
```

Open [the reader](http://127.0.0.1:8080/). Choose **Books**, pick a book and chapter, then use **Previous** or **Next**. Open **Aa** to adjust the reading appearance. Keep the same browser profile to retain local settings. Stop the server with Ctrl+C.

The preparation step builds `Biblia/bible.sqlite`, chapter files and the offline inventory. It reuses an existing database. To rebuild from a clean source, use a fresh checkout. See the [data notes](../Dashboard/SOURCES.txt).

## Mobile builds

- For iOS, run the preparation step, open `Biblia.xcodeproj` in Xcode and choose the app scheme and a simulator. Set your own team and unique identifiers for the app and widget before installing on a device.
- For Android, prepare the reader first. Install a JDK and Android SDK platform and build tools 35. Set `ANDROID_HOME` and run `python3 Portable/Android/build.py`. The default output is `outputs/Biblia.apk`. Keep the signing directory private for future upgrades.

The core reader works without community accounts. Advanced study tools, maps, cross-references, community services and optional translations require separate datasets or services. The public package includes no user notes, account database, private certificates or signing keys.
