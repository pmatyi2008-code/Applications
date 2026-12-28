import Foundation

enum UIFonts {
    // Keep an existing Wine font replacement intact.
    static func prepare(prefix: URL, wine: URL, standardWine: URL,
                        environment: [String: String]) throws {
        let wineRoot = standardWine.deletingLastPathComponent().deletingLastPathComponent()
        try LocalFiles.prepareUIFonts(in: prefix, wineRoot: wineRoot)
        let key = #"HKCU\Software\Wine\Fonts\Replacements"#

        func runRegistry(_ arguments: [String]) throws -> Int32 {
            let process = Process()
            let finished = DispatchSemaphore(value: 0)
            process.executableURL = wine
            process.arguments = ["reg"] + arguments
            process.environment = environment
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { _ in finished.signal() }
            try process.run()
            guard finished.wait(timeout: .now() + 30) == .success else {
                if process.isRunning { process.terminate() }
                throw CocoaError(.fileReadUnknown)
            }
            return process.terminationStatus
        }

        for name in ["Segoe UI", "Segoe UI Variable"] {
            if try runRegistry(["query", key, "/v", name]) == 0 { continue }
            guard try runRegistry(["add", key, "/v", name, "/t", "REG_SZ", "/d", "Tahoma", "/f"]) == 0 else {
                throw CocoaError(.fileWriteUnknown)
            }
        }
        let marker = prefix.appendingPathComponent(".winbridge-ui-fonts-v1")
        try Data().write(to: marker, options: .atomic)
    }

    static func isPrepared(in prefix: URL) -> Bool {
        FileManager.default.fileExists(atPath: prefix.appendingPathComponent(".winbridge-ui-fonts-v1").path)
    }
}
