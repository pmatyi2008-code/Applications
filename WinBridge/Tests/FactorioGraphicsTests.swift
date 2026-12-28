import Foundation

@main
struct FactorioGraphicsTests {
    static func main() throws {
        let fm = FileManager.default
        if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--apply" {
            let prefix = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
            let backups = URL(fileURLWithPath: CommandLine.arguments[3], isDirectory: true)
            let executable = prefix.appendingPathComponent("drive_c/Program Files/Factorio/bin/x64/factorio.exe")
            print("Patched shaders:", try FactorioGraphics.prepare(executable: executable, prefix: prefix, backups: backups))
            return
        }
        let base = fm.temporaryDirectory.appendingPathComponent("FactorioGraphicsTests-" + UUID().uuidString)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        let prefix = base.appendingPathComponent("prefix")
        let game = prefix.appendingPathComponent("drive_c/Program Files/Factorio")
        let executable = game.appendingPathComponent("bin/x64/factorio.exe")
        let shaders = game.appendingPathComponent("data/core/graphics/shaders")
        let backups = base.appendingPathComponent("backups")
        try fm.createDirectory(at: shaders, withIntermediateDirectories: true)
        let definitions = ["", "2", "3", "4"].map { suffix in
            "float" + suffix + " mod(float" + suffix + " x, float" + suffix + " y)\n{\n    return x - y * floor(x / y);\n}\n"
        }.joined()
        let original = definitions + "float value = mod(2.0f, 3.0f);\n"
        let shader = shaders.appendingPathComponent("example.vsh")
        try Data(original.utf8).write(to: shader)
        let prepared = try FactorioGraphics.prepare(executable: executable, prefix: prefix, backups: backups)
        precondition(prepared == 1)
        let patched = try String(contentsOf: shader, encoding: .utf8)
        precondition(patched.contains("WB_MOD(2.0f, 3.0f)"))
        let repeated = try FactorioGraphics.prepare(executable: executable, prefix: prefix, backups: backups)
        precondition(repeated == 0)
        try Data((patched + "// updated\n").utf8).write(to: shader)
        let conflict = try FactorioGraphics.restore(executable: executable, prefix: prefix, backups: backups)
        precondition(conflict == 0)
        try Data(patched.utf8).write(to: shader)
        let restoredCount = try FactorioGraphics.restore(executable: executable, prefix: prefix, backups: backups)
        precondition(restoredCount == 1)
        let restored = try String(contentsOf: shader, encoding: .utf8)
        precondition(restored == original)
        print("Factorio graphics tests passed")
    }
}
