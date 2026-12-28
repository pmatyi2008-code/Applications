import Foundation

enum FactorioGraphics {
    private static let fm = FileManager.default
    private static let definition = try! NSRegularExpression(
        pattern: #"(?m)^float[234]? mod\(float[234]? x, float[234]? y\)\r?\n\{\r?\n    return x - y \* floor\(x / y\);\r?\n\}\r?\n"#)
    private static let calls = try! NSRegularExpression(pattern: #"\bmod\("#)

    // Wine's HLSL compiler can fail to choose between these scalar and vector
    // overloads. Use an equivalent expression and distinct function names.
    static func patchedShader(_ source: String, filename: String) -> String? {
        let range = NSRange(source.startIndex..<source.endIndex, in: source)
        guard definition.numberOfMatches(in: source, range: range) == 4 else { return nil }
        var result = definition.stringByReplacingMatches(in: source, range: range, withTemplate: "")
        result = calls.stringByReplacingMatches(in: result,
            range: NSRange(result.startIndex..<result.endIndex, in: result), withTemplate: "WB_MOD(")
        if filename == "ghost-shimmer.psh" {
            guard result.contains("float overlay(float a, float b)"),
                  result.contains("float3 overlay(float3 a, float3 b)"),
                  result.contains("float difference(float a, float b)"),
                  result.contains("float3 difference(float3 a, float3 b)"),
                  result.contains("return applyShapeOverlay(param, param_1, param_2, param_3)") else { return nil }
            for name in ["overlay", "difference"] {
                let vector = "wb_" + name + "_vec3"
                let scalar = "wb_" + name + "_scalar"
                result = result.replacingOccurrences(of: name + "(", with: vector + "(")
                result = result.replacingOccurrences(of: "float " + vector + "(float a, float b)",
                                                     with: "float " + scalar + "(float a, float b)")
                result = result.components(separatedBy: "\n").map { line in
                    line.contains("return float3(")
                        ? line.replacingOccurrences(of: vector + "(", with: scalar + "(") : line
                }.joined(separator: "\n")
            }
            result = result.replacingOccurrences(of: "applyShapeOverlay(", with: "wb_shape3(")
            result = result.replacingOccurrences(
                of: "wb_shape3(OverlayLayer ol, float3 baseColor, GlobalData globals, bool _inverse)",
                with: "wb_shape4(OverlayLayer ol, float3 baseColor, GlobalData globals, bool _inverse)")
            result = result.replacingOccurrences(of: "wb_shape3(param, param_1, param_2, param_3)",
                                                 with: "wb_shape4(param, param_1, param_2, param_3)")
        }
        return "#define WB_MOD(x, y) ((x) - (y) * floor((x) / (y)))\n" + result
    }

    private static func shaderFolder(executable: URL, prefix: URL) -> URL? {
        let game = executable.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().resolvingSymlinksInPath()
        let drive = prefix.appendingPathComponent("drive_c").resolvingSymlinksInPath()
        guard game.path.hasPrefix(drive.path + "/") else { return nil }
        let folder = game.appendingPathComponent("data/core/graphics/shaders", isDirectory: true)
        guard folder.resolvingSymlinksInPath().path.hasPrefix(game.path + "/"),
              fm.fileExists(atPath: folder.path) else { return nil }
        return folder
    }

    @discardableResult
    static func prepare(executable: URL, prefix: URL, backups: URL) throws -> Int {
        guard let folder = shaderFolder(executable: executable, prefix: prefix) else { return 0 }
        let files = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        var changes: [(URL, String, String)] = []
        for file in files where ["vsh", "psh"].contains(file.pathExtension.lowercased()) {
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else { continue }
            let original = try String(contentsOf: file, encoding: .utf8)
            if let patched = patchedShader(original, filename: file.lastPathComponent) {
                changes.append((file, original, patched))
            }
        }
        guard !changes.isEmpty else { return 0 }
        let snapshot = backups.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: snapshot, withIntermediateDirectories: true)
        for (file, original, _) in changes {
            try Data(original.utf8).write(to: snapshot.appendingPathComponent(file.lastPathComponent), options: .atomic)
        }
        var written: [(URL, String)] = []
        do {
            for (file, original, patched) in changes {
                try Data(patched.utf8).write(to: file, options: .atomic)
                written.append((file, original))
            }
        } catch {
            for (file, original) in written { try? Data(original.utf8).write(to: file, options: .atomic) }
            throw error
        }
        return changes.count
    }

    @discardableResult
    static func restore(executable: URL, prefix: URL, backups: URL) throws -> Int {
        guard let folder = shaderFolder(executable: executable, prefix: prefix),
              fm.fileExists(atPath: backups.path) else { return 0 }
        let snapshots = try fm.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil)
        var restored = 0
        for snapshot in snapshots {
            guard let files = try? fm.contentsOfDirectory(at: snapshot, includingPropertiesForKeys: nil) else { continue }
            for saved in files where ["vsh", "psh"].contains(saved.pathExtension.lowercased()) {
                let target = folder.appendingPathComponent(saved.lastPathComponent)
                guard let original = try? String(contentsOf: saved, encoding: .utf8),
                      let patched = patchedShader(original, filename: saved.lastPathComponent),
                      let current = try? String(contentsOf: target, encoding: .utf8),
                      current == patched else { continue }
                try Data(original.utf8).write(to: target, options: .atomic)
                restored += 1
            }
        }
        return restored
    }
}
