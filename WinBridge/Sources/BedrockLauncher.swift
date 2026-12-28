import Foundation

enum BedrockLauncher {
    static let name = "WinBridge Bedrock.app"
    static let identifier = "local.winbridge.bedrock"
    static let executable = "WinBridgeBedrock"

    static func locate(in directories: [URL] = [
        Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers", isDirectory: true),
        Bundle.main.bundleURL.deletingLastPathComponent()
    ]) -> URL? {
        for directory in directories {
            let url = directory.appendingPathComponent(name, isDirectory: true)
            let contents = url.appendingPathComponent("Contents")
            let executableURL = contents.appendingPathComponent("MacOS/" + executable)
            guard let data = try? Data(contentsOf: contents.appendingPathComponent("Info.plist")),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  plist["CFBundleIdentifier"] as? String == identifier,
                  plist["CFBundleExecutable"] as? String == executable,
                  (try? executableURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  FileManager.default.isExecutableFile(atPath: executableURL.path),
                  FileManager.default.isExecutableFile(atPath: contents.appendingPathComponent("Resources/standalone_helper").path)
            else { continue }
            return url
        }
        return nil
    }
}
