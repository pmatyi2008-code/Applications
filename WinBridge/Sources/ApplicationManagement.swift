import Foundation

struct WindowsUninstallCommand {
    var arguments: [String]
    var workingDirectory: URL?
}

enum ApplicationManagement {
    private static let fm = FileManager.default

    static func contains(_ parent: URL, _ child: URL) -> Bool {
        let root = parent.standardizedFileURL.resolvingSymlinksInPath().path.lowercased()
        let path = child.standardizedFileURL.resolvingSymlinksInPath().path.lowercased()
        return path == root || path.hasPrefix(root + "/")
    }

    // Only directories created for this entry may be removed.
    static func ownedProgramDirectory(_ entry: BridgeEntry, root: URL) -> URL? {
        guard let managed = entry.managedPath else { return nil }
        let folder = root.appendingPathComponent("Programs", isDirectory: true)
            .appendingPathComponent(entry.id.uuidString, isDirectory: true)
        guard folder.standardizedFileURL.path == folder.resolvingSymlinksInPath().path,
              contains(folder, URL(fileURLWithPath: managed)),
              fm.fileExists(atPath: folder.path) else { return nil }
        return folder
    }

    static func canRemoveEnvironment(_ id: UUID, selected: [BridgeEntry], entries: [BridgeEntry],
                                     launchers: [WindowsLauncher]) -> Bool {
        let members = selected.filter { $0.environmentID == id }
        guard !members.isEmpty else { return false }
        let ids = Set(members.map(\.id))
        guard entries.filter({ $0.environmentID == id && !$0.isInstaller }).allSatisfy({ entry in
            ids.contains(entry.id) || members.contains {
                ApplicationLibrary.isInkscapeCompanion(entry.launchURL, of: $0.launchURL)
            }
        }) else {
            return false
        }
        guard members.allSatisfy({ member in
            launchers.contains { WindowsLaunchers.sameTarget(member.launchURL, $0.executable) }
        }) else { return false }
        return launchers.allSatisfy { launcher in
            members.contains {
                WindowsLaunchers.sameTarget($0.launchURL, launcher.executable) ||
                    ApplicationLibrary.isInkscapeCompanion(launcher.executable, of: $0.launchURL)
            }
        }
    }

    // A Wine server can outlive the launcher tracked by WinBridge.
    static func waitForIdle(prefix: URL, wine: URL, steam: Bool) -> Bool {
        guard fm.fileExists(atPath: prefix.path) else { return true }
        let server = wine.deletingLastPathComponent().appendingPathComponent("wineserver")
        guard fm.isExecutableFile(atPath: server.path) else { return false }
        let process = Process()
        process.executableURL = server
        process.arguments = ["-w"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        var env = ProcessInfo.processInfo.environment
        env["WINEPREFIX"] = prefix.path
        env["WINEARCH"] = "win64"
        let frameworks = Bundle.main.bundleURL.appendingPathComponent("Contents/Frameworks")
        let wineRoot = wine.deletingLastPathComponent().deletingLastPathComponent()
        let paths = [wineRoot.appendingPathComponent("lib/wine/x86_64-unix").path, frameworks.path,
                     frameworks.appendingPathComponent("GStreamer.framework/Versions/1.0/lib").path].joined(separator: ":")
        if steam {
            for key in ["DYLD_LIBRARY_PATH", "DYLD_FALLBACK_LIBRARY_PATH", "DYLD_FRAMEWORK_PATH"] {
                env.removeValue(forKey: key)
            }
        } else {
            env["DYLD_LIBRARY_PATH"] = paths
            env["DYLD_FALLBACK_LIBRARY_PATH"] = paths + ":/usr/lib"
            env["DYLD_FRAMEWORK_PATH"] = frameworks.path
        }
        process.environment = env
        do {
            try process.run()
            let deadline = Date().addingTimeInterval(5)
            while process.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
            if process.isRunning {
                process.terminate()
                return false
            }
            return process.terminationStatus == 0
        } catch { return false }
    }

    private static func command(_ text: String, prefix: URL) -> WindowsUninstallCommand? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"(?i)^"?(.+?\.exe)"?(?:\s+|$)(.*)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)),
              let executableRange = Range(match.range(at: 1), in: value),
              let argumentsRange = Range(match.range(at: 2), in: value) else { return nil }
        let executable = String(value[executableRange])
        let arguments = String(value[argumentsRange])
        let basename = executable.replacingOccurrences(of: "\\", with: "/").split(separator: "/").last?.lowercased()
        if basename == "msiexec.exe" {
            let guidPattern = #"\{[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\}"#
            guard let guid = arguments.range(of: guidPattern, options: .regularExpression) else { return nil }
            return WindowsUninstallCommand(arguments: ["msiexec", "/x", String(arguments[guid])], workingDirectory: nil)
        }
        guard let file = WindowsLaunchers.localURL(executable, prefix: prefix),
              file.pathExtension.lowercased() == "exe" else { return nil }
        let stem = file.deletingPathExtension().lastPathComponent.lowercased()
        guard ["unins", "uninstall", "uninst", "remove", "setup"].contains(where: { stem.hasPrefix($0) }) else {
            return nil
        }
        return WindowsUninstallCommand(arguments: [LocalFiles.windowsPath(file, prefix: prefix)]
                                       + WindowsLaunchers.splitArguments(arguments),
                                       workingDirectory: file.deletingLastPathComponent())
    }

    // Match the uninstall record to the selected application before using it.
    static func uninstallCommand(for entry: BridgeEntry, prefix: URL) -> WindowsUninstallCommand? {
        var matches: [(Int, WindowsUninstallCommand)] = []
        for filename in ["system.reg", "user.reg"] {
            let file = prefix.appendingPathComponent(filename)
            guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  size <= 32 * 1024 * 1024, let contents = try? String(contentsOf: file, encoding: .utf8) else { continue }
            var inSection = false
            var fields: [String: String] = [:]
            func flush() {
                guard inSection, let name = fields["DisplayName"], let raw = fields["UninstallString"],
                      let uninstall = command(raw, prefix: prefix) else { return }
                let location = fields["InstallLocation"].flatMap { WindowsLaunchers.localURL($0, prefix: prefix) }
                let icon = fields["DisplayIcon"].flatMap { value -> URL? in
                    guard let end = value.range(of: ".exe", options: .caseInsensitive) else { return nil }
                    return WindowsLaunchers.localURL(String(value[..<end.upperBound])
                        .trimmingCharacters(in: CharacterSet(charactersIn: " \"")), prefix: prefix)
                }
                let sameName = ApplicationLibrary.nameKey(name) == ApplicationLibrary.nameKey(entry.name)
                let inLocation = location.map { contains($0, entry.launchURL) && $0.path != prefix.appendingPathComponent("drive_c").path } ?? false
                let sameIcon = icon.map { WindowsLaunchers.sameTarget($0, entry.launchURL) } ?? false
                // A record with a known installation directory must contain the selected launcher.
                if location != nil && !inLocation && !sameIcon { return }
                guard sameName || inLocation || sameIcon else { return }
                matches.append(((inLocation ? 4 : 0) + (sameIcon ? 4 : 0) + (sameName ? 2 : 0), uninstall))
            }
            for raw in contents.split(separator: "\n", omittingEmptySubsequences: false) {
                let line = String(raw).trimmingCharacters(in: .whitespacesAndNewlines)
                if line.hasPrefix("[") {
                    flush()
                    let section = line.lowercased()
                    inSection = section.contains("currentversion") && section.contains("uninstall")
                    fields = [:]
                } else if inSection {
                    for key in ["DisplayName", "UninstallString", "InstallLocation", "DisplayIcon"] {
                        if let value = WindowsLaunchers.registryString(line, key: key) { fields[key] = value }
                    }
                }
            }
            flush()
        }
        return matches.max { $0.0 < $1.0 }?.1
    }
}
