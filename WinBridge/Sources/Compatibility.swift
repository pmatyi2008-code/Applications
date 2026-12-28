import Foundation

enum Compatibility {
    // Arguments that only select options can be reused without pointing the
    // trial at files outside its copied Windows environment.
    static func canReuseArguments(_ arguments: [String]) -> Bool {
        arguments.allSatisfy { argument in
            guard let first = argument.first, first == "-" || first == "/" else { return false }
            let value = argument.dropFirst()
            return !value.isEmpty && !value.contains(where: {
                $0 == "/" || $0 == "\\" || $0 == ":" || $0.isWhitespace || $0.isNewline
            })
        }
    }

    // Only retry a quick, unsuccessful launch. These codes commonly mean cancellation.
    static func alternative(for engine: BridgeEngine) -> BridgeEngine? {
        switch engine {
        case .standard: return .crossover
        case .crossover: return .standard
        case .steam: return nil
        }
    }

    static func retryEngine(entry: BridgeEntry, engine: BridgeEngine, status: Int32,
                            elapsed: TimeInterval, stopped: Bool) -> BridgeEngine? {
        guard !stopped, status != 0, ![2, 5, 6, 66].contains(status),
              elapsed < 45, elapsed >= 0, !entry.isSteamSetup, !entry.isSteamClient,
              !entry.isVSCodeUserSetup, entry.minecraftStore != true, entry.compatibility?.backup == nil,
              canReuseArguments(entry.launchArguments), let target = alternative(for: engine),
              !(entry.compatibility?.attempted.contains(target) ?? false) else { return nil }
        return target
    }

    // Require a path component boundary and resolve links before mapping.
    static func relativePath(_ file: URL, under root: URL) -> String? {
        let parent = root.standardizedFileURL.resolvingSymlinksInPath().path
        let child = file.standardizedFileURL.resolvingSymlinksInPath().path
        guard child.hasPrefix(parent + "/") else { return nil }
        return String(child.dropFirst(parent.count + 1))
    }

    static func prepareEntry(_ entry: BridgeEntry, source: URL, destination: URL,
                             trialID: UUID, root: URL) throws -> BridgeEntry {
        var result = entry
        let launch = entry.launchURL
        if let relative = relativePath(launch, under: source) {
            let mapped = destination.appendingPathComponent(relative)
            if entry.managedPath != nil { result.managedPath = mapped.path }
            else { result.path = mapped.path }
            if let directory = entry.workingDirectory,
               let relativeDirectory = relativePath(URL(fileURLWithPath: directory), under: source) {
                result.workingDirectory = destination.appendingPathComponent(relativeDirectory).path
            } else {
                result.workingDirectory = mapped.deletingLastPathComponent().path
            }
        } else if let owned = ApplicationManagement.ownedProgramDirectory(entry, root: root),
                  let relative = relativePath(launch, under: owned) {
            let target = destination.appendingPathComponent("drive_c/WinBridge/TrialPrograms")
                .appendingPathComponent(trialID.uuidString)
            try copyDirectory(owned, to: target)
            let mapped = target.appendingPathComponent(relative)
            result.managedPath = mapped.path
            if let directory = entry.workingDirectory,
               let relativeDirectory = relativePath(URL(fileURLWithPath: directory), under: owned) {
                result.workingDirectory = target.appendingPathComponent(relativeDirectory).path
            } else {
                result.workingDirectory = mapped.deletingLastPathComponent().path
            }
        } else {
            throw NSError(domain: "WinBridge", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "The program is located outside the Windows environment. To make a safe trial, copy the entire folder of the program into WinBridge."
            ])
        }
        guard FileManager.default.fileExists(atPath: result.launchURL.path) else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        result.environmentID = trialID
        return result
    }

    static func copyDirectory(_ source: URL, to destination: URL) throws {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: destination.path) else { throw CocoaError(.fileWriteFileExists) }
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        func copy(_ option: String) throws -> Int32 {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/cp")
            process.arguments = [option, source.path, destination.path]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        }
        if try copy("-cR") == 0 { return }
        // The destination is newly created by this copy operation.
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        guard try copy("-R") == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    struct LaunchPlan {
        let arguments: [String]
        let installerLog: URL?
        let format: LocalFiles.InstallerFormat
    }

    static func launchPlan(entry: BridgeEntry, file: URL, prefix: URL, runID: UUID,
                           engine: BridgeEngine, silent: Bool = false) throws -> LaunchPlan {
        let format: LocalFiles.InstallerFormat = entry.isInstaller ? LocalFiles.installerFormat(file) : .unknown
        let path = LocalFiles.windowsPath(file, prefix: prefix)
        var arguments = entry.isMSI ? ["msiexec", "/i", path] : [path]
        let extra = entry.launchArguments
        if (silent || entry.isSteamSetup) && format == .nsis && !extra.contains("/S") {
            arguments.append("/S")
        }
        arguments += extra
        if entry.isSteamClient && engine == .steam && !extra.contains("-cef-force-gpu") {
            arguments.append("-cef-force-gpu")
        }
        var log: URL?
        if (format == .inno || format == .msi) && !extra.contains(where: {
            let option = $0.lowercased()
            return option.hasPrefix("/log") || (format == .msi && (option.hasPrefix("/l") || option.hasPrefix("-l")))
        }) {
            let folder = prefix.appendingPathComponent("drive_c/WinBridge/Logs", isDirectory: true)
            if relativePath(folder, under: prefix) != nil,
               (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil {
                let url = folder.appendingPathComponent(runID.uuidString + ".log")
                let logPath = LocalFiles.windowsPath(url, prefix: prefix)
                arguments += format == .msi ? ["/L*", logPath] : ["/LOG=" + logPath]
                log = url
            }
        }
        return LaunchPlan(arguments: arguments, installerLog: log, format: format)
    }

    static func guidance(log: String, status: Int32, installer: Bool) -> String? {
        guard status != 0 else { return nil }
        let text = log.lowercased()
        if text.contains("windows.foundation.universalapicontract") && text.contains("filenotfoundexception") {
            if text.contains("minecraftinstaller.app") {
                return "The Windows services needed for the Minecraft installer are missing from Wine. On the library minecraft card, choose Java or Bedrock release."
            }
            return "The program requires a Windows component that is not available in this Wine environment. Try under Windows."
        }
        if text.contains("err:module:import_dll") || text.contains("status c0000135") {
            let dll = log.split(separator: "\n").first { $0.lowercased().contains("err:module:import_dll") }
                .flatMap { line -> String? in
                    guard let range = line.range(of: #"[A-Za-z0-9._+-]{1,100}\.dll\b"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
                    return String(line[range])
                }
            let name = dll?.lowercased() ?? ""
            if name.hasPrefix("vcruntime") || name.hasPrefix("msvcp") || name.hasPrefix("mfc") {
                return "The program cannot load the \(dll ?? "") file. Install the Visual C++ runtime of the program into the same Windows environment."
            }
            return "A required component could not be loaded" + (dll.map { " (\($0))" } ?? "") +
                ". If you use a portable program, add the entire unpacked folder."
        }
        if text.contains("failed to compile shader") || text.contains("failed to create opengl context") {
            return "The graphics system failed to initialize. If available, try the other engine in the card menu."
        }
        if text.contains("wine mono is not installed") || text.contains("you must install or update .net") ||
            text.contains("hostfxr.dll could not be found") {
            return "The program requires a .NET component. Install the version required for this program into the same Windows environment."
        }
        if text.contains("not enough space") || text.contains("no space left on device") {
            return "There’s not enough available storage space."
        }
        if text.contains("bad exe format") || text.contains("status c000007b") {
            return "The program or one of its components cannot be loaded. Check whether you downloaded Windows x64 or x86."
        }
        if installer && (text.contains("next disk") || text.contains("source file not found") || text.contains("error 1311.")) {
            return "The installer is looking for more files. Choose Folder and select the directory containing all installation files."
        }
        return nil
    }

    static func wineEnvironment(wine: URL, prefix: URL, engine: BridgeEngine, entry: BridgeEntry,
                                root: URL) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["WINEPREFIX"] = prefix.path
        env["WINEARCH"] = "win64"
        env["WINESERVER"] = wine.deletingLastPathComponent().appendingPathComponent("wineserver").path
        env["WINELOADER"] = wine.path
        env["WINEDEBUG"] = "-all,err+all"
        env["PATH"] = wine.deletingLastPathComponent().path + ":" + (env["PATH"] ?? "/usr/bin:/bin")
        let frameworks = Bundle.main.bundleURL.appendingPathComponent("Contents/Frameworks", isDirectory: true)
        let gst = frameworks.appendingPathComponent("GStreamer.framework/Versions/1.0", isDirectory: true)
        if engine == .standard {
            let wineRoot = wine.deletingLastPathComponent().deletingLastPathComponent()
            let paths = [wineRoot.appendingPathComponent("lib/wine/x86_64-unix").path,
                         frameworks.path, gst.appendingPathComponent("lib").path].joined(separator: ":")
            env["DYLD_LIBRARY_PATH"] = paths
            env["DYLD_FALLBACK_LIBRARY_PATH"] = paths + ":/usr/lib"
            env["DYLD_FRAMEWORK_PATH"] = frameworks.path
            if let resources = Bundle.main.resourceURL {
                let manifest = resources.appendingPathComponent("Vulkan/MoltenVK.json").path
                env["VK_DRIVER_FILES"] = manifest
                env["VK_ICD_FILENAMES"] = manifest
            }
            env["GST_PLUGIN_SYSTEM_PATH_1_0"] = gst.appendingPathComponent("lib/gstreamer-1.0").path
            env["GST_PLUGIN_SCANNER"] = gst.appendingPathComponent("libexec/gstreamer-1.0/gst-plugin-scanner").path
            env["GST_REGISTRY_1_0"] = root.appendingPathComponent("GStreamerRegistry.bin").path
            if entry.frameLimit != .unlimited {
                env["DXMT_CONFIG"] = "d3d11.preferredMaxFrameRate=\(entry.frameLimit.rawValue)"
            } else {
                env.removeValue(forKey: "DXMT_CONFIG")
            }
        } else {
            for key in ["DYLD_LIBRARY_PATH", "DYLD_FALLBACK_LIBRARY_PATH", "DYLD_FRAMEWORK_PATH",
                        "GST_PLUGIN_SYSTEM_PATH_1_0", "GST_PLUGIN_SCANNER", "GST_REGISTRY_1_0", "DXMT_CONFIG"] {
                env.removeValue(forKey: key)
            }
        }
        var overrides: [String] = []
        if engine == .steam, let resources = Bundle.main.resourceURL {
            let manifest = resources.appendingPathComponent("Vulkan/MoltenVK.json").path
            env["VK_DRIVER_FILES"] = manifest
            env["VK_ICD_FILENAMES"] = manifest
            env["WINEDLLPATH_PREPEND"] = resources.appendingPathComponent("Graphics/DXVK/Wine").path
            overrides.append("d3d11,d3d10core=n,b;dxgi=b")
        }
        if entry.muteAudio == true || entry.isSteamSetup { overrides.append("winecoreaudio.drv=d") }
        if !overrides.isEmpty { env["WINEDLLOVERRIDES"] = overrides.joined(separator: ";") }
        return env
    }
}
