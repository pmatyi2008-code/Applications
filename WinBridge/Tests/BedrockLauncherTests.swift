import Foundation

@main
struct BedrockLauncherTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("WinBridgeBedrock-" + UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let locations = ["User Applications", "System Applications"].map { root.appendingPathComponent($0) }
        precondition(BedrockLauncher.locate(in: locations) == nil)
        for folder in locations.reversed() {
            let app = folder.appendingPathComponent(BedrockLauncher.name)
            let contents = app.appendingPathComponent("Contents")
            let bin = contents.appendingPathComponent("MacOS/" + BedrockLauncher.executable)
            let helper = contents.appendingPathComponent("Resources/standalone_helper")
            try fm.createDirectory(at: bin.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.createDirectory(at: helper.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: bin)
            func configure(_ id: String) throws {
                let plist = ["CFBundleIdentifier": id, "CFBundleExecutable": BedrockLauncher.executable]
                try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                    .write(to: contents.appendingPathComponent("Info.plist"))
            }
            try configure(BedrockLauncher.identifier)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
            precondition(BedrockLauncher.locate(in: [folder]) == nil)
            try Data().write(to: helper)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
            try configure("unrelated.launcher")
            precondition(BedrockLauncher.locate(in: [folder]) == nil)
            try configure(BedrockLauncher.identifier)
            precondition(BedrockLauncher.locate(in: locations)?.path == app.path)
        }
        print("Bedrock launcher discovery tests passed")
    }
}
