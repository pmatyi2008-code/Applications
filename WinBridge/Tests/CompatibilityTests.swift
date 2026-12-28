import Foundation

@main
struct CompatibilityTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("WinBridgeCompatibilityTests-" + UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("Source/Prefix")
        let destination = root.appendingPathComponent("Trial/Prefix")
        let app = source.appendingPathComponent("drive_c/Program Files/Example/example.exe")
        try fm.createDirectory(at: app.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("original".utf8).write(to: app)
        let entry = BridgeEntry(id: UUID(), name: "Example", path: app.path,
            environmentID: UUID(), arguments: "", frameLimit: .fps60, kind: .application)
        precondition(Compatibility.retryEngine(entry: entry, engine: .standard, status: 1, elapsed: 2, stopped: false) == .crossover)
        precondition(Compatibility.retryEngine(entry: entry, engine: .crossover, status: 1, elapsed: 2, stopped: false) == .standard)
        for status: Int32 in [0, 2, 5, 6, 66] {
            precondition(Compatibility.retryEngine(entry: entry, engine: .standard, status: status, elapsed: 2, stopped: false) == nil)
        }
        precondition(Compatibility.retryEngine(entry: entry, engine: .standard, status: 1, elapsed: 45, stopped: false) == nil)
        precondition(Compatibility.retryEngine(entry: entry, engine: .standard, status: 1, elapsed: 2, stopped: true) == nil)
        var attempted = entry
        attempted.compatibility = CompatibilityState(attempted: [.standard, .crossover])
        precondition(Compatibility.retryEngine(entry: attempted, engine: .standard, status: 1, elapsed: 2, stopped: false) == nil)
        precondition(Compatibility.retryEngine(entry: entry, engine: .steam, status: 1, elapsed: 2, stopped: false) == nil)
        precondition(Compatibility.canReuseArguments(["--enable-feature", "/S", "-flag=value"]))
        for argument in ["C:\\file.txt", "--file=/tmp/file", "/tmp/file", "file.txt", "--file=C:\\file"] {
            precondition(!Compatibility.canReuseArguments([argument]))
        }
        precondition(Compatibility.relativePath(root.appendingPathComponent("Source/Prefix-other/file"), under: source) == nil)
        try Compatibility.copyDirectory(source, to: destination)
        let mapped = try Compatibility.prepareEntry(entry, source: source, destination: destination, trialID: UUID(), root: root)
        precondition(mapped.environmentID != entry.environmentID)
        precondition(mapped.path.hasPrefix(destination.path + "/"))
        try Data("changed".utf8).write(to: mapped.launchURL)
        let originalData = try Data(contentsOf: app)
        precondition(String(decoding: originalData, as: UTF8.self) == "original")
        let outside = root.appendingPathComponent("outside.exe")
        try Data().write(to: outside)
        let link = source.appendingPathComponent("external.exe")
        try fm.createSymbolicLink(at: link, withDestinationURL: outside)
        precondition(Compatibility.relativePath(link, under: source) == nil)
        var external = entry
        external.path = outside.path
        do {
            _ = try Compatibility.prepareEntry(external, source: source, destination: destination, trialID: UUID(), root: root)
            preconditionFailure("External programs must be copied into WinBridge first")
        } catch {}
        let legacy = Data("""
        {"entries":[],"environments":[],"runs":[]}
        """.utf8)
        let decoded = try JSONDecoder().decode(BridgeData.self, from: legacy)
        precondition(decoded.compatibilityTrials == nil)
        let restored = try JSONDecoder().decode(BridgeEntry.self, from: JSONEncoder().encode(attempted))
        precondition(restored.compatibility == attempted.compatibility)
        var backed = entry
        backed.compatibility = CompatibilityState(backup: CompatibilityBackup(environmentID: UUID(),
            path: entry.path, managedPath: nil, workingDirectory: nil))
        precondition(Compatibility.retryEngine(entry: backed, engine: .standard, status: 1, elapsed: 2, stopped: false) == nil)
        let run = UUID()
        func plan(_ value: BridgeEntry, silent: Bool = false) throws -> Compatibility.LaunchPlan {
            try Compatibility.launchPlan(entry: value, file: value.launchURL, prefix: source,
                runID: run, engine: .standard, silent: silent)
        }
        let plain = try plan(entry)
        precondition(plain.arguments == [#"C:\Program Files\Example\example.exe"#] && plain.installerLog == nil)
        var installer = entry
        installer.kind = .installer
        try Data("header Inno Setup Setup Data".utf8).write(to: app)
        let inno = try plan(installer)
        let windowsLog = #"C:\WinBridge\Logs\"# + run.uuidString + ".log"
        precondition(inno.arguments == plain.arguments + ["/LOG=" + windowsLog] && inno.format == .inno)
        installer.arguments = "/LOG=custom.log"
        let custom = try plan(installer)
        precondition(custom.installerLog == nil && custom.arguments == plain.arguments + [installer.arguments])
        installer.arguments = ""
        try Data("NullsoftInst".utf8).write(to: app)
        let interactive = try plan(installer)
        let silent = try plan(installer, silent: true)
        precondition(interactive.arguments == plain.arguments && silent.arguments == plain.arguments + ["/S"])
        installer.path = source.appendingPathComponent("drive_c/A B.msi").path
        let msi = try plan(installer)
        precondition(msi.arguments == ["msiexec", "/i", #"C:\A B.msi"#, "/L*", windowsLog])
        installer.arguments = "/L*v\ncustom.log"
        let customMSI = try plan(installer)
        precondition(customMSI.installerLog == nil && customMSI.arguments.suffix(2) == ["/L*v", "custom.log"])
        for (error, hint) in [("err:module:import_dll Library VCRUNTIME140.dll", "Visual C++"),
                              ("Wine Mono is not installed", ".NET"), ("Failed to compile shader", "graphics"),
                              ("Error 1311. Source file not found", "Folder"), ("No space left on device", "storage space")] {
            precondition(Compatibility.guidance(log: error, status: 1, installer: true)?.contains(hint) == true)
            precondition(Compatibility.guidance(log: error, status: 0, installer: true) == nil)
        }
        installer.minecraftStore = true
        precondition(Compatibility.retryEngine(entry: installer, engine: .standard, status: 1, elapsed: 2, stopped: false) == nil)
        let log = "System.IO.FileNotFoundException: Windows.Foundation.UniversalApiContract"
        precondition(Compatibility.guidance(log: log, status: 1, installer: true)?.contains("Minecraft") == false)
        precondition(Compatibility.guidance(log: log + " at MinecraftInstaller.App.Main ()",
            status: 1, installer: true)?.contains("Bedrock") == true)
        print("Compatibility tests passed")
    }
}
