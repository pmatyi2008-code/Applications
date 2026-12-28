import Foundation

enum LocalFiles {
    private static let fm = FileManager.default
    private static let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    private static let folders = [
        ("Desktop", "Desktop"), ("Documents", "Documents"), ("Downloads", "Downloads"),
        ("Music", "Music"), ("Pictures", "Pictures"), ("Videos", "Movies")
    ]

    enum InstallerFormat { case msi, inno, nsis, minecraftStore, unknown }

    static func installerFormat(_ file: URL) -> InstallerFormat {
        if file.pathExtension.lowercased() == "msi" { return .msi }
        guard file.pathExtension.lowercased() == "exe",
              let handle = try? FileHandle(forReadingFrom: file) else { return .unknown }
        defer { try? handle.close() }
        guard let bytes = try? handle.read(upToCount: 2 * 1024 * 1024) else { return .unknown }
        // The Store bootstrapper also ships under renamed files like MinecraftInstaller (1).exe.
        // Leave legacy MSI and independent Java launchers on their normal path.
        if bytes.starts(with: [0x4d, 0x5a]),
           bytes.range(of: Data("MinecraftInstaller.App".utf8)) != nil,
           bytes.range(of: Data("Windows.Foundation.UniversalApiContract".utf8)) != nil {
            return .minecraftStore
        }
        if bytes.range(of: Data("NullsoftInst".utf8)) != nil { return .nsis }
        if bytes.range(of: Data("Inno Setup Setup Data".utf8)) != nil { return .inno }
        return .unknown
    }

    static func looksLikeInstaller(_ file: URL) -> Bool {
        let name = file.deletingPathExtension().lastPathComponent.lowercased()
        return name.contains("setup") || name.contains("install") || installerFormat(file) != .unknown
    }

    static func isBroadFolder(_ folder: URL) -> Bool {
        let path = folder.resolvingSymlinksInPath().standardizedFileURL.path
        return path == "/" || path == home.path ||
            folders.contains { path == home.appendingPathComponent($0.1).resolvingSymlinksInPath().path }
    }

    static func canImportFolder(_ folder: URL, root: URL) -> Bool {
        let path = folder.resolvingSymlinksInPath().standardizedFileURL.path
        let store = root.resolvingSymlinksInPath().standardizedFileURL.path
        return !isBroadFolder(folder) && path != store && !store.hasPrefix(path + "/") &&
            !path.hasPrefix(store + "/") && !home.path.hasPrefix(path + "/")
    }

    static func relativeExecutable(_ file: URL, in folder: URL) throws -> String {
        let base = folder.standardizedFileURL.path + "/"
        let path = file.standardizedFileURL.path
        guard path.hasPrefix(base),
              file.resolvingSymlinksInPath().path.hasPrefix(folder.resolvingSymlinksInPath().path + "/"),
              ["exe", "msi"].contains(file.pathExtension.lowercased()),
              try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        return String(path.dropFirst(base.count))
    }

    static func folderLaunchers(in folder: URL) throws -> [URL] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]
        guard let walker = fm.enumerator(at: folder, includingPropertiesForKeys: keys,
                                         options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
            throw CocoaError(.fileReadNoPermission)
        }
        var files: [URL] = []
        for case let file as URL in walker {
            if walker.level > 8 { walker.skipDescendants(); continue }
            let name = file.lastPathComponent.lowercased()
            guard let values = try? file.resourceValues(forKeys: Set(keys)), values.isSymbolicLink != true else { continue }
            if values.isDirectory == true {
                if ["node_modules", "__macosx", "locales", "translations"].contains(name) { walker.skipDescendants() }
                continue
            }
            guard values.isRegularFile == true, ["exe", "msi"].contains(file.pathExtension.lowercased()),
                  !name.hasPrefix("unins") else { continue }
            files.append(file)
            if files.count >= 1000 { break }
        }
        return files.sorted {
            if $0.pathComponents.count != $1.pathComponents.count { return $0.pathComponents.count < $1.pathComponents.count }
            return $0.path.localizedStandardCompare($1.path) == .orderedAscending
        }
    }

    static func needsLocalCopy(_ file: URL) -> Bool {
        let path = file.standardizedFileURL.path
        let protected = folders.map { home.appendingPathComponent($0.1).standardizedFileURL.path }
        return protected.contains { path.hasPrefix($0 + "/") }
    }

    // Different Wine engines may use different Windows profile names.
    static func profileNames(in prefix: URL) -> [String] {
        let users = prefix.appendingPathComponent("drive_c/users", isDirectory: true)
        let ignored: Set<String> = ["public", "default", "default user", "all users"]
        let folders = ((try? fm.contentsOfDirectory(at: users, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])) ?? [])
            .filter {
                let values = try? $0.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                return values?.isDirectory == true && values?.isSymbolicLink != true &&
                    !ignored.contains($0.lastPathComponent.lowercased())
            }.map(\.lastPathComponent).sorted()
        var names: [String] = []
        for name in [NSUserName(), "crossover"] + folders where !names.contains(where: {
            $0.caseInsensitiveCompare(name) == .orderedSame
        }) {
            if let actual = folders.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                names.append(actual)
            }
        }
        return names
    }

    // Keep Windows user folders in the prefix. Only replace links that Wine
    // created to the corresponding macOS home folders. Their targets are untouched.
    static func prepareProfile(in prefix: URL,
                               homeDirectory: URL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true),
                               username: String = NSUserName()) throws {
        let profile = prefix.appendingPathComponent("drive_c/users", isDirectory: true)
            .appendingPathComponent(username, isDirectory: true)
        if (try? fm.destinationOfSymbolicLink(atPath: profile.path)) != nil {
            throw CocoaError(.fileWriteNoPermission)
        }
        try fm.createDirectory(at: profile, withIntermediateDirectories: true)
        for (name, hostName) in folders {
            let folder = profile.appendingPathComponent(name, isDirectory: true)
            if let target = try? fm.destinationOfSymbolicLink(atPath: folder.path) {
                let expected = homeDirectory.appendingPathComponent(hostName).standardizedFileURL.path
                guard target.hasPrefix("/"),
                      URL(fileURLWithPath: target).standardizedFileURL.path == expected else { continue }
                let backup = prefix.appendingPathComponent(".winbridge-profile-links", isDirectory: true)
                try fm.createDirectory(at: backup, withIntermediateDirectories: true)
                let saved = backup.appendingPathComponent(name + "-" + UUID().uuidString)
                try fm.moveItem(at: folder, to: saved)
                do {
                    try fm.createDirectory(at: folder, withIntermediateDirectories: false)
                } catch {
                    try? fm.moveItem(at: saved, to: folder)
                    throw error
                }
            } else {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            }
        }
    }

    // GTK applications can inspect the Windows Fonts directory directly.
    // Wine's bundled fonts otherwise live outside that directory.
    static func prepareUIFonts(in prefix: URL, wineRoot: URL) throws {
        let destination = prefix.appendingPathComponent("drive_c/windows/Fonts", isDirectory: true)
        let source = wineRoot.appendingPathComponent("share/wine/fonts", isDirectory: true)
        let fonts = ["tahoma.ttf", "tahomabd.ttf"]
        guard fonts.allSatisfy({ fm.fileExists(atPath: source.appendingPathComponent($0).path) }) else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        for font in fonts {
            let target = destination.appendingPathComponent(font)
            if !fm.fileExists(atPath: target.path) {
                try fm.copyItem(at: source.appendingPathComponent(font), to: target)
            }
        }
    }

    static func copyFile(_ source: URL, to root: URL, entryID: UUID) throws -> URL {
        let directory = root.appendingPathComponent("Programs", isDirectory: true)
            .appendingPathComponent(entryID.uuidString, isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let destination = directory.appendingPathComponent(source.lastPathComponent)
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            try fm.copyItem(at: source.resolvingSymlinksInPath(), to: destination)
            return destination
        } catch {
            try? fm.removeItem(at: directory)
            throw error
        }
    }

    static func copyProgramFolder(_ source: URL, executable: String, to root: URL, entryID: UUID) throws -> URL {
        let directory = root.appendingPathComponent("Programs", isDirectory: true)
            .appendingPathComponent(entryID.uuidString, isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        guard canImportFolder(source, root: root) else { throw CocoaError(.fileReadInvalidFileName) }
        let source = source.resolvingSymlinksInPath()
        let relative = try relativeExecutable(source.appendingPathComponent(executable), in: source)
        let destination = directory.appendingPathComponent(source.lastPathComponent, isDirectory: true)
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            try fm.copyItem(at: source, to: destination)
            return destination.appendingPathComponent(relative)
        } catch {
            try? fm.removeItem(at: directory)
            throw error
        }
    }

    static func windowsPath(_ file: URL, prefix: URL) -> String {
        let path = file.standardizedFileURL.path
        let drive = prefix.appendingPathComponent("drive_c").standardizedFileURL.path
        if path.hasPrefix(drive + "/") {
            return "C:" + String(path.dropFirst(drive.count)).replacingOccurrences(of: "/", with: "\\")
        }
        return "Z:" + path.replacingOccurrences(of: "/", with: "\\")
    }

    // Never import an entire Downloads folder just to get a split installer.
    private static func companions(of source: URL, expanded: Bool) -> [URL] {
        let folder = source.deletingLastPathComponent()
        let stem = source.deletingPathExtension().lastPathComponent.lowercased()
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
        guard !stem.isEmpty, let contents = try? fm.contentsOfDirectory(at: folder,
                includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else { return [] }
        return contents.filter { item in
            let ext = item.pathExtension.lowercased()
            let numbered = ext.count == 3 && ext.allSatisfy { $0.isNumber }
            guard item.lastPathComponent != source.lastPathComponent,
                  numbered || ["bin", "cab"].contains(ext) ||
                    (expanded && ["dat", "hdr", "msi", "mst", "msp"].contains(ext)) else { return false }
            let name = item.deletingPathExtension().lastPathComponent.lowercased()
            guard name == stem || ["-", "_", "."].contains(where: { name.hasPrefix(stem + $0) }),
                  let values = try? item.resourceValues(forKeys: keys) else { return false }
            return values.isRegularFile == true && values.isSymbolicLink != true
        }
    }

    // A selected installer folder can contain split data files and other dependencies.
    static func stageInstaller(_ source: URL, folder: URL?, prefix: URL, entryID: UUID) throws -> URL {
        let destination = prefix.appendingPathComponent("drive_c/WinBridge/Installers", isDirectory: true)
            .appendingPathComponent(entryID.uuidString + "-" + UUID().uuidString, isDirectory: true)
        do {
            try fm.createDirectory(at: destination, withIntermediateDirectories: true)
            let filename = try folder.map { try relativeExecutable(source, in: $0) } ?? source.lastPathComponent
            if let folder {
                let broad = isBroadFolder(folder)
                let path = folder.resolvingSymlinksInPath().path
                guard !destination.resolvingSymlinksInPath().path.hasPrefix(path + "/"),
                      !home.path.hasPrefix(path + "/"), path != "/", path != home.path,
                      !broad || !filename.contains("/") else { throw CocoaError(.fileWriteInvalidFileName) }
            }
            if let folder, !isBroadFolder(folder) {
                for item in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
                    try fm.copyItem(at: item, to: destination.appendingPathComponent(item.lastPathComponent))
                }
            } else {
                try fm.copyItem(at: source.resolvingSymlinksInPath(), to: destination.appendingPathComponent(filename))
                for item in companions(of: source, expanded: folder != nil) {
                    try fm.copyItem(at: item, to: destination.appendingPathComponent(item.lastPathComponent))
                }
            }
            let staged = destination.appendingPathComponent(filename)
            _ = try relativeExecutable(staged, in: destination)
            return staged
        } catch {
            try? fm.removeItem(at: destination)
            throw error
        }
    }

    static func installedPrograms(in prefix: URL, skippingSupportFolders: Bool = false) -> [URL] {
        let drive = prefix.appendingPathComponent("drive_c", isDirectory: true)
        let roots = ["Program Files", "Program Files (x86)"] +
            profileNames(in: prefix).map { "users/" + $0 + "/AppData/Local/Programs" }
        var result: [URL] = []
        for root in roots {
            let folder = drive.appendingPathComponent(root, isDirectory: true)
            guard let files = fm.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey],
                                            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let file as URL in files {
                if files.level > 6 { files.skipDescendants(); continue }
                if skippingSupportFolders && ["steamapps", "node_modules", "locale", "locales", "translations",
                    "doc", "docs", "include", "share", "lib", "plugins", "resources", "cache", "temp", "__pycache__"]
                    .contains(file.lastPathComponent.lowercased()) {
                    files.skipDescendants()
                    continue
                }
                let name = file.deletingPathExtension().lastPathComponent.lowercased()
                guard file.pathExtension.lowercased() == "exe",
                      !["unins", "uninstall", "setup", "crash", "update"].contains(where: { name.hasPrefix($0) }),
                      (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                result.append(file)
                if result.count >= 2000 { return result }
            }
        }
        return result.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    // Match an installer's name to its main executable, avoiding helpers such
    // as gimp-console.exe and versioned copies of the same launcher.
    static func primaryProgram(in programs: [URL], installerName: String) -> URL? {
        let ignored: Set<String> = ["setup", "install", "installer", "windows", "win", "x", "x64", "x86"]
        func words(_ name: String) -> [String] {
            name.lowercased().components(separatedBy: CharacterSet.letters.inverted)
                .filter { !$0.isEmpty && !ignored.contains($0) }
        }
        guard let name = words(installerName).first, name.count >= 3 else { return nil }
        return programs.compactMap { file -> (URL, Int)? in
            let stem = file.deletingPathExtension().lastPathComponent
            let parts = words(stem)
            guard parts.count == 1, let word = parts.first else { return nil }
            if word == name { return (file, 0) }
            if word.count >= 5 && name.hasPrefix(word) { return (file, 1) }
            return nil
        }.sorted {
            if $0.1 != $1.1 { return $0.1 < $1.1 }
            let a = $0.0.lastPathComponent, b = $1.0.lastPathComponent
            if a.count != b.count { return a.count < b.count }
            return $0.0.path.localizedStandardCompare($1.0.path) == .orderedAscending
        }.first?.0
    }

    // Installed launchers often live in an application's bin directory.
    // Match the executable to its installation folder and collapse versioned copies.
    static func primaryApplications(in programs: [URL]) -> [URL] {
        func normalized(_ name: String) -> String {
            String(name.lowercased().unicodeScalars.filter { CharacterSet.letters.contains($0) })
        }
        var matches: [String: URL] = [:]
        for file in programs {
            let name = normalized(file.deletingPathExtension().lastPathComponent)
            guard name.count >= 3, !["bin", "gdb", "python", "pythonw"].contains(name),
                  !name.hasSuffix("updater"), !name.hasSuffix("helper") else { continue }
            var folder = file.deletingLastPathComponent()
            for _ in 0..<4 {
                if normalized(folder.lastPathComponent) == name {
                    let key = folder.standardizedFileURL.path.lowercased() + "/" + name
                    if let previous = matches[key] {
                        let a = file.lastPathComponent, b = previous.lastPathComponent
                        if a.count < b.count || (a.count == b.count && file.path < previous.path) {
                            matches[key] = file
                        }
                    } else {
                        matches[key] = file
                    }
                    break
                }
                folder.deleteLastPathComponent()
            }
        }
        return matches.values.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }
}
