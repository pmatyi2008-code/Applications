import Foundation

struct WindowsLauncher: Equatable {
    var name: String
    var executable: URL
    var arguments: [String] = []
    var workingDirectory: URL? = nil
    var source: LauncherSource = .shortcut
}

enum WindowsLaunchers {
    private static let fm = FileManager.default
    private static let maximumLinkSize = 1_048_576

    private struct Link {
        var paths: [String]
        var arguments: String
        var workingDirectory: String
    }

    // Read the local path and StringData from a Shell Link.
    private static func readLink(_ url: URL) -> Link? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: maximumLinkSize + 1),
              data.count <= maximumLinkSize else { return nil }
        let bytes = [UInt8](data)
        func u16(_ i: Int) -> Int? {
            guard i >= 0, i + 2 <= bytes.count else { return nil }
            return Int(bytes[i]) | Int(bytes[i + 1]) << 8
        }
        func u32(_ i: Int) -> Int? {
            guard let a = u16(i), let b = u16(i + 2) else { return nil }
            return a | b << 16
        }
        func terminated(_ start: Int, end: Int, wide: Bool) -> String? {
            guard start >= 0, start < end, end <= bytes.count else { return nil }
            var i = start
            if wide {
                while i + 1 < end, bytes[i] != 0 || bytes[i + 1] != 0 { i += 2 }
                guard i + 1 < end else { return nil }
                return String(bytes: bytes[start..<i], encoding: .utf16LittleEndian)
            }
            while i < end, bytes[i] != 0 { i += 1 }
            guard i < end else { return nil }
            return String(bytes: bytes[start..<i], encoding: .windowsCP1252)
                ?? String(bytes: bytes[start..<i], encoding: .isoLatin1)
        }
        let clsid: [UInt8] = [1, 0x14, 2, 0, 0, 0, 0, 0, 0xc0, 0, 0, 0, 0, 0, 0, 0x46]
        guard u32(0) == 0x4c, bytes.count >= 76,
              Array(bytes[4..<20]) == clsid, let flags = u32(20) else { return nil }
        var offset = 76
        if flags & 1 != 0 {
            guard let size = u16(offset), offset + 2 + size <= bytes.count else { return nil }
            offset += 2 + size
        }
        var localPath: String?
        if flags & 2 != 0 {
            guard let size = u32(offset), size >= 28, offset + size <= bytes.count,
                  let header = u32(offset + 4), header >= 28, header <= size,
                  let infoFlags = u32(offset + 8) else { return nil }
            if infoFlags & 1 != 0 {
                func field(_ fieldOffset: Int, wide: Bool) -> String? {
                    guard let relative = u32(offset + fieldOffset), relative >= header, relative < size else { return nil }
                    return terminated(offset + relative, end: offset + size, wide: wide)
                }
                let base = (header >= 36 ? field(28, wide: true) : nil) ?? field(16, wide: false)
                let suffix = (header >= 36 ? field(32, wide: true) : nil) ?? field(24, wide: false) ?? ""
                if let base, !base.isEmpty {
                    if suffix.isEmpty || base.lowercased().hasSuffix(suffix.lowercased()) {
                        localPath = base
                    } else {
                        localPath = base.trimmingCharacters(in: CharacterSet(charactersIn: "\\")) + "\\" +
                            suffix.trimmingCharacters(in: CharacterSet(charactersIn: "\\"))
                    }
                }
            }
            offset += size
        }
        let unicode = flags & 0x80 != 0
        var relative = "", working = "", arguments = ""
        for bit in [0x04, 0x08, 0x10, 0x20, 0x40] where flags & bit != 0 {
            guard let count = u16(offset) else { return nil }
            offset += 2
            let length = count * (unicode ? 2 : 1)
            guard offset + length <= bytes.count else { return nil }
            let part = bytes[offset..<(offset + length)]
            let value = String(bytes: part, encoding: unicode ? .utf16LittleEndian : .windowsCP1252)
                ?? String(bytes: part, encoding: .isoLatin1) ?? ""
            if bit == 0x08 { relative = value }
            if bit == 0x10 { working = value }
            if bit == 0x20 { arguments = value }
            offset += length
        }
        var environmentPath: String?
        while let size = u32(offset), size >= 8, offset + size <= bytes.count {
            if u32(offset + 4) == 0xa0000001, size >= 0x314 {
                environmentPath = terminated(offset + 268, end: offset + size, wide: true)
                    ?? terminated(offset + 8, end: offset + 268, wide: false)
                if environmentPath?.isEmpty == true {
                    environmentPath = terminated(offset + 8, end: offset + 268, wide: false)
                }
            }
            offset += size
        }
        var paths = [localPath, environmentPath, relative].compactMap { $0 }.filter { !$0.isEmpty }
        if flags & 0x02000000 != 0, let environmentPath, !environmentPath.isEmpty {
            paths.insert(environmentPath, at: 0)
        }
        guard !paths.isEmpty else { return nil }
        return Link(paths: paths, arguments: arguments, workingDirectory: working)
    }

    // Windows paths are mapped only into the selected prefix's C: drive.
    static func localURL(_ windowsPath: String, prefix: URL, relativeTo: URL? = nil) -> URL? {
        let variables = ["%userprofile%", "%localappdata%", "%appdata%"]
        let usesProfile = variables.contains { windowsPath.lowercased().contains($0) }
        let names = usesProfile ? LocalFiles.profileNames(in: prefix) : [NSUserName()]
        for name in names {
            if let result = localURL(windowsPath, prefix: prefix, relativeTo: relativeTo, username: name) { return result }
        }
        return nil
    }

    private static func localURL(_ windowsPath: String, prefix: URL, relativeTo: URL?, username: String) -> URL? {
        var path = windowsPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let variables = [
            "%SystemDrive%": "C:", "%SystemRoot%": #"C:\windows"#, "%WINDIR%": #"C:\windows"#,
            "%ProgramFiles%": #"C:\Program Files"#, "%ProgramFiles(x86)%": #"C:\Program Files (x86)"#,
            "%ProgramData%": #"C:\ProgramData"#, "%USERPROFILE%": #"C:\users\"# + username,
            "%LOCALAPPDATA%": #"C:\users\"# + username + #"\AppData\Local"#,
            "%APPDATA%": #"C:\users\"# + username + #"\AppData\Roaming"#
        ]
        for (variable, value) in variables {
            path = path.replacingOccurrences(of: variable, with: value, options: .caseInsensitive)
        }
        if path.hasPrefix("\"") && path.hasSuffix("\"") && path.count >= 2 {
            path.removeFirst()
            path.removeLast()
        }
        path = path.replacingOccurrences(of: "\\", with: "/")
        let drive = prefix.appendingPathComponent("drive_c", isDirectory: true).standardizedFileURL
        let candidate: URL
        if path.lowercased().hasPrefix("c:/") {
            candidate = drive.appendingPathComponent(String(path.dropFirst(3)))
        } else if !path.contains(":"), !path.hasPrefix("/"), let relativeTo {
            candidate = relativeTo.appendingPathComponent(path)
        } else {
            return nil
        }
        let standardized = candidate.standardizedFileURL
        let root = drive.resolvingSymlinksInPath().path
        let resolved = standardized.resolvingSymlinksInPath().path
        guard resolved == root || resolved.hasPrefix(root + "/") else { return nil }
        if fm.fileExists(atPath: standardized.path) { return standardized }

        // Windows paths are case insensitive even on a case-sensitive Mac volume.
        let relative = String(standardized.path.dropFirst(drive.path.count))
        guard standardized.path.hasPrefix(drive.path + "/") else { return nil }
        var current = drive
        for component in relative.split(separator: "/") {
            let entries = (try? fm.contentsOfDirectory(at: current, includingPropertiesForKeys: nil)) ?? []
            guard let match = entries.first(where: { $0.lastPathComponent.caseInsensitiveCompare(String(component)) == .orderedSame }) else { return nil }
            current = match
        }
        let actual = current.resolvingSymlinksInPath().path
        guard actual == root || actual.hasPrefix(root + "/") else { return nil }
        return current
    }

    // Parse Windows argument quoting without invoking a command interpreter.
    static func splitArguments(_ text: String) -> [String] {
        let chars = Array(text)
        var result: [String] = [], i = 0
        while i < chars.count {
            while i < chars.count, chars[i] == " " || chars[i] == "\t" { i += 1 }
            if i == chars.count { break }
            var value = "", quoted = false
            while i < chars.count {
                if !quoted && (chars[i] == " " || chars[i] == "\t") { break }
                var slashes = 0
                while i < chars.count, chars[i] == "\\" { slashes += 1; i += 1 }
                if i < chars.count, chars[i] == "\"" {
                    value += String(repeating: "\\", count: slashes / 2)
                    if slashes % 2 == 1 {
                        value.append("\"")
                    } else if quoted && i + 1 < chars.count && chars[i + 1] == "\"" {
                        value.append("\"")
                        i += 1
                    } else {
                        quoted.toggle()
                    }
                    i += 1
                } else {
                    value += String(repeating: "\\", count: slashes)
                    if i < chars.count {
                        if !quoted && (chars[i] == " " || chars[i] == "\t") { break }
                        value.append(chars[i])
                        i += 1
                    }
                }
            }
            result.append(value)
        }
        return result
    }

    private static func usable(_ file: URL) -> Bool {
        guard file.pathExtension.lowercased() == "exe",
              (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return false }
        let path = file.standardizedFileURL.path.lowercased()
        guard !path.contains("/drive_c/windows/"), !path.contains("/drive_c/winbridge/") else { return false }
        let stem = file.deletingPathExtension().lastPathComponent.lowercased()
        let excluded = ["unins", "uninstall", "setup", "install", "repair", "crash", "update", "gdb",
                        "python", "msiexec", "rundll32", "regedit", "cmd", "powershell"]
        return !excluded.contains(where: { stem.hasPrefix($0) }) && !stem.hasSuffix("helper") && !stem.hasSuffix("updater")
    }

    private static func menuLinks(in prefix: URL) -> [URL] {
        let drive = prefix.appendingPathComponent("drive_c", isDirectory: true)
        let roots = ["ProgramData/Microsoft/Windows/Start Menu/Programs", "users/Public/Desktop"] + LocalFiles.profileNames(in: prefix).flatMap {
            ["users/" + $0 + "/AppData/Roaming/Microsoft/Windows/Start Menu/Programs", "users/" + $0 + "/Desktop"]
        }
        var result: [URL] = []
        for root in roots {
            let folder = drive.appendingPathComponent(root, isDirectory: true)
            guard folder.resolvingSymlinksInPath().path.hasPrefix(drive.resolvingSymlinksInPath().path + "/"),
                  let files = fm.enumerator(at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                                            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let file as URL in files {
                if files.level > 10 { files.skipDescendants(); continue }
                if file.pathExtension.lowercased() == "lnk",
                   (try? file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false {
                    result.append(file)
                }
                if result.count >= 2000 { return result.sorted { $0.path < $1.path } }
            }
        }
        return result.sorted { $0.path < $1.path }
    }

    private static func shortcuts(in prefix: URL) -> [WindowsLauncher] {
        menuLinks(in: prefix).compactMap { shortcut in
            let name = shortcut.deletingPathExtension().lastPathComponent
            let lower = name.lowercased()
            let excluded = ["uninstall", "unins", "remove", "repair", "readme", "documentation",
                            "license", "website", "help", "update", "crash", "release notes"]
            guard !excluded.contains(where: { lower.hasPrefix($0) }),
                  !lower.contains("reset preferences"), !lower.contains("reset settings"),
                  !lower.contains("factory reset"), !lower.contains("skinned"),
                  let link = readLink(shortcut),
                  let target = link.paths.compactMap({
                      localURL($0, prefix: prefix, relativeTo: shortcut.deletingLastPathComponent())
                  }).first else { return nil }
            var file = target
            var args = splitArguments(link.arguments)
            // Squirrel shortcuts commonly point to Update.exe with --processStart.
            if target.lastPathComponent.lowercased() == "update.exe" {
                guard let resolved = squirrelTarget(update: target, arguments: args, prefix: prefix) else { return nil }
                file = resolved.0
                args = resolved.1
            }
            guard usable(file) else { return nil }
            guard !args.contains(where: {
                let arg = $0.lowercased()
                return ["uninstall", "remove", "reset", "repair"].contains(where: { arg.hasPrefix("--" + $0) || arg.hasPrefix("/" + $0) })
            }) else { return nil }
            let working = localURL(link.workingDirectory, prefix: prefix).flatMap {
                var directory: ObjCBool = false
                return fm.fileExists(atPath: $0.path, isDirectory: &directory) && directory.boolValue ? $0 : nil
            }
            return WindowsLauncher(name: name, executable: file, arguments: args,
                                   workingDirectory: file == target ? working : file.deletingLastPathComponent())
        }
    }

    static func shortcutFiles(for executable: URL, in prefix: URL) -> [URL] {
        menuLinks(in: prefix).filter { shortcut in
            guard let link = readLink(shortcut) else { return false }
            return link.paths.compactMap {
                localURL($0, prefix: prefix, relativeTo: shortcut.deletingLastPathComponent())
            }.contains { sameTarget($0, executable) }
        }
    }

    private static func squirrelTarget(update: URL, arguments: [String], prefix: URL) -> (URL, [String])? {
        guard let index = arguments.firstIndex(where: {
            ["--processstart", "--processstartandwait"].contains($0.lowercased())
        }), index + 1 < arguments.count else { return nil }
        let name = arguments[index + 1]
        guard !name.contains("/"), !name.contains("\\"), name.lowercased().hasSuffix(".exe") else { return nil }
        let root = update.deletingLastPathComponent()
        let versions = ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
            .filter { $0.lastPathComponent.lowercased().hasPrefix("app-") }
            .sorted { $0.lastPathComponent.compare($1.lastPathComponent, options: [.numeric, .caseInsensitive]) == .orderedDescending }
        for folder in versions + [root.appendingPathComponent("current"), root] {
            guard let file = localURL(name, prefix: prefix, relativeTo: folder), usable(file) else { continue }
            var appArguments: [String] = []
            if let i = arguments.firstIndex(where: { $0.lowercased() == "--process-start-args" }), i + 1 < arguments.count {
                appArguments = splitArguments(arguments[i + 1])
            }
            return (file, appArguments)
        }
        return nil
    }

    // Wine serializes registry strings with backslash and hexadecimal escapes.
    static func registryString(_ line: String, key: String) -> String? {
        let prefix = "\"" + key + "\"="
        guard line.hasPrefix(prefix) else { return nil }
        var value = String(line.dropFirst(prefix.count))
        if value.hasPrefix("str(2):") { value.removeFirst(7) }
        guard value.first == "\"", value.last == "\"", value.count >= 2 else { return nil }
        let chars = Array(value.dropFirst().dropLast())
        var result = "", i = 0
        while i < chars.count {
            if chars[i] == "\\", i + 1 < chars.count {
                i += 1
                if chars[i] == "x" {
                    var hex = "", j = i + 1
                    while j < chars.count, hex.count < 4, chars[j].isHexDigit {
                        hex.append(chars[j]); j += 1
                    }
                    if let number = UInt32(hex, radix: 16), let scalar = UnicodeScalar(number) {
                        result.unicodeScalars.append(scalar)
                        i = j
                        continue
                    }
                }
                switch chars[i] {
                case "n": result.append("\n")
                case "r": result.append("\r")
                case "t": result.append("\t")
                default: result.append(chars[i])
                }
            } else {
                result.append(chars[i])
            }
            i += 1
        }
        return result
    }

    private static func installedRecords(in prefix: URL) -> [WindowsLauncher] {
        var result: [WindowsLauncher] = []
        for filename in ["system.reg", "user.reg"] {
            let file = prefix.appendingPathComponent(filename)
            guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  size <= 32 * 1024 * 1024,
                  let contents = try? String(contentsOf: file, encoding: .utf8) else { continue }
            var inUninstall = false, hidden = false, name: String?, icon: String?
            func flush() {
                guard inUninstall, !hidden, let name, !name.isEmpty,
                      !name.lowercased().hasPrefix("wine "), let icon,
                      let range = icon.range(of: ".exe", options: .caseInsensitive) else { return }
                let path = String(icon[..<range.upperBound]).trimmingCharacters(in: CharacterSet(charactersIn: " \""))
                guard let target = localURL(path, prefix: prefix), usable(target) else { return }
                result.append(WindowsLauncher(name: name, executable: target, source: .installedRecord))
            }
            for raw in contents.split(separator: "\n", omittingEmptySubsequences: false) {
                let line = String(raw).trimmingCharacters(in: .whitespacesAndNewlines)
                if line.hasPrefix("[") {
                    flush()
                    let section = line.lowercased()
                    inUninstall = section.contains("currentversion") && section.contains("uninstall")
                    hidden = false; name = nil; icon = nil
                } else if inUninstall {
                    if let value = registryString(line, key: "DisplayName") { name = value }
                    if let value = registryString(line, key: "DisplayIcon") { icon = value }
                    if line.lowercased().hasPrefix("\"systemcomponent\"=dword:00000001") { hidden = true }
                }
            }
            flush()
        }
        return result
    }

    static func sameTarget(_ a: URL, _ b: URL) -> Bool {
        func stem(_ file: URL) -> String {
            file.deletingPathExtension().lastPathComponent.lowercased()
                .replacingOccurrences(of: #"-[0-9.]+$"#, with: "", options: .regularExpression)
        }
        return a.deletingLastPathComponent().standardizedFileURL.path.lowercased() ==
            b.deletingLastPathComponent().standardizedFileURL.path.lowercased() && stem(a) == stem(b)
    }

    static func nameKey(_ name: String) -> String {
        name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"[\s_-]+v?\d+(?:\.\d+)*$"#, with: "", options: .regularExpression)
    }

    static func discover(in prefix: URL, installerName: String? = nil) -> [WindowsLauncher] {
        let shortcuts = shortcuts(in: prefix)
        let records = installedRecords(in: prefix)
        let programs = LocalFiles.installedPrograms(in: prefix, skippingSupportFolders: true)
        var fallback = LocalFiles.primaryApplications(in: programs)
            .filter { usable($0) }
            .map { WindowsLauncher(name: $0.deletingPathExtension().lastPathComponent, executable: $0, source: .folder) }
        if let installerName, let primary = LocalFiles.primaryProgram(in: programs, installerName: installerName),
           usable(primary) {
            fallback.append(WindowsLauncher(name: primary.deletingPathExtension().lastPathComponent,
                                            executable: primary, source: .folder))
        }
        var result: [WindowsLauncher] = []
        for launcher in shortcuts + records + fallback {
            if !result.contains(where: { sameTarget($0.executable, launcher.executable) }) {
                result.append(launcher)
            }
        }
        return result
    }

    static func fingerprint(in prefix: URL) -> String {
        let drive = prefix.appendingPathComponent("drive_c", isDirectory: true)
        let roots = ["Program Files", "Program Files (x86)"] +
            LocalFiles.profileNames(in: prefix).map { "users/" + $0 + "/AppData/Local/Programs" }
        var files = menuLinks(in: prefix) + ["system.reg", "user.reg"].map { prefix.appendingPathComponent($0) }
        for root in roots {
            let folder = drive.appendingPathComponent(root, isDirectory: true)
            files.append(folder)
            files += (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        }
        return files.sorted { $0.path < $1.path }.map { file in
            let info = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            return file.path + "|" + String(info?.contentModificationDate?.timeIntervalSince1970 ?? 0) +
                "|" + String(info?.fileSize ?? 0)
        }.joined(separator: "\n")
    }
}
