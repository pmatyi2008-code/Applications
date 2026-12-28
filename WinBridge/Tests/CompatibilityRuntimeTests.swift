import Foundation

@main
struct CompatibilityRuntimeTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("WinBridgeRuntimeTests-" + UUID().uuidString)
        let resources = Bundle.main.resourceURL!
        let standard = resources.appendingPathComponent("Runtime/wswine.bundle/bin/wine")
        let crossover = resources.appendingPathComponent("Runtime/SteamWine/bin/wine")
        let source = root.appendingPathComponent("Source")
        let trial = root.appendingPathComponent("Trial")
        let reverse = root.appendingPathComponent("Reverse")
        let entry = BridgeEntry(id: UUID(), name: "Test", path: "test.exe",
            environmentID: UUID(), arguments: "", frameLimit: .unlimited)
        defer {
            for (wine, prefix, engine) in [(standard, source, BridgeEngine.standard), (crossover, trial, .crossover),
                                           (standard, reverse, .standard)] {
                let server = Process()
                server.executableURL = wine.deletingLastPathComponent().appendingPathComponent("wineserver")
                server.arguments = ["-k"]
                server.environment = Compatibility.wineEnvironment(wine: wine, prefix: prefix, engine: engine, entry: entry, root: root)
                server.standardOutput = FileHandle.nullDevice
                server.standardError = FileHandle.nullDevice
                if (try? server.run()) != nil { server.waitUntilExit() }
                _ = ApplicationManagement.waitForIdle(prefix: prefix, wine: wine, steam: engine != .standard)
            }
            try? fm.removeItem(at: root)
        }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try LocalFiles.prepareProfile(in: source)
        try LocalFiles.prepareProfile(in: source, username: "crossover")
        func run(_ wine: URL, _ prefix: URL, _ engine: BridgeEngine, _ code: String, directory: String = "system32") throws -> Int32 {
            let process = Process()
            process.executableURL = wine
            let file = prefix.appendingPathComponent("drive_c/windows/" + directory + "/cmd.exe")
            var test = entry
            test.path = file.path
            test.launchArgumentValues = ["/c", "exit", "/b", code]
            process.arguments = try Compatibility.launchPlan(entry: test, file: file, prefix: prefix,
                runID: UUID(), engine: engine).arguments
            process.environment = Compatibility.wineEnvironment(wine: wine, prefix: prefix, engine: engine, entry: entry, root: root)
            let log = root.appendingPathComponent(prefix.lastPathComponent + ".log")
            fm.createFile(atPath: log.path, contents: nil)
            let handle = try FileHandle(forWritingTo: log)
            process.standardOutput = handle
            process.standardError = handle
            try process.run()
            process.waitUntilExit()
            try handle.close()
            if process.terminationStatus != Int32(code) {
                let output = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
                print("Unexpected status \(process.terminationStatus): \(output.suffix(2000))")
            }
            return process.terminationStatus
        }
        let failed = try run(standard, source, .standard, "1")
        guard failed == 1, ApplicationManagement.waitForIdle(prefix: source, wine: standard, steam: false) else {
            throw CocoaError(.fileReadUnknown)
        }
        guard try run(standard, source, .standard, "17", directory: "syswow64") == 17,
              ApplicationManagement.waitForIdle(prefix: source, wine: standard, steam: false) else {
            throw CocoaError(.fileReadUnknown)
        }
        try Compatibility.copyDirectory(source, to: trial)
        let succeeded = try run(crossover, trial, .crossover, "0")
        guard succeeded == 0, try run(crossover, trial, .crossover, "23", directory: "syswow64") == 23 else { throw CocoaError(.fileReadUnknown) }
        guard ApplicationManagement.waitForIdle(prefix: trial, wine: crossover, steam: true) else {
            throw CocoaError(.fileReadUnknown)
        }
        try Compatibility.copyDirectory(trial, to: reverse)
        guard try run(standard, reverse, .standard, "0") == 0 else { throw CocoaError(.fileReadUnknown) }
        print("Wine x86/x64 launch and two-way engine switch passed")
    }
}
