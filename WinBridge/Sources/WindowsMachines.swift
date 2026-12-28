import Foundation

enum WindowsMachines {
    // Do not guess from the name of the VM or open an unregistered VM.
    static func registered(in inventory: String) -> [URL] {
        let fm = FileManager.default
        var results: [URL] = []
        for line in inventory.components(separatedBy: .newlines) {
            guard let match = line.firstMatch(of: #/^vmlist[0-9]+\.config\s*=\s*"(/[^"]+\.vmx)"\s*$/#) else { continue }
            let vmx = URL(fileURLWithPath: String(match.1)).standardizedFileURL
            let bundle = vmx.deletingLastPathComponent()
            guard bundle.pathExtension.lowercased() == "vmwarevm",
                  !results.contains(bundle),
                  let info = try? vmx.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  info.isRegularFile == true, (info.fileSize ?? Int.max) < 1024 * 1024,
                  let config = try? String(contentsOf: vmx, encoding: .utf8),
                  config.range(of: #"(?im)^\s*guestOS\s*=\s*"(?:arm-)?windows(?:10|11)[^"]*""#, options: .regularExpression) != nil,
                  fm.fileExists(atPath: bundle.path) else { continue }
            results.append(bundle)
        }
        return results
    }
}
