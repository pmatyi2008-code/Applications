import Foundation

enum SteamGraphics {
    static var resources: URL? { Bundle.main.resourceURL }

    static func prepare(client: URL, backupRoot: URL, environmentID: UUID) throws {
        guard let graphics = resources?.appendingPathComponent("Graphics", isDirectory: true) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let fm = FileManager.default
        let cef = client.deletingLastPathComponent().appendingPathComponent("bin/cef", isDirectory: true)
        guard fm.fileExists(atPath: cef.path) else { return }
        for (folder, architecture) in [("cef.win64", "x64"), ("cef.win7x64", "x64"), ("cef.win7", "x32")] {
            let destination = cef.appendingPathComponent(folder, isDirectory: true)
            guard fm.fileExists(atPath: destination.appendingPathComponent("steamwebhelper.exe").path) else { continue }
            for name in ["d3d11.dll", "d3d10core.dll"] {
                let source = graphics.appendingPathComponent("DXVK/\(architecture)/\(name)")
                let target = destination.appendingPathComponent(name)
                let bytes = try Data(contentsOf: source)
                if let existing = try? Data(contentsOf: target) {
                    if existing == bytes { continue }
                    let backup = backupRoot.appendingPathComponent("GraphicsBackups/\(environmentID.uuidString)/\(UUID().uuidString)", isDirectory: true)
                    try fm.createDirectory(at: backup, withIntermediateDirectories: true)
                    try fm.copyItem(at: target, to: backup.appendingPathComponent(name))
                }
                try bytes.write(to: target, options: .atomic)
            }
        }
    }
}
