import Foundation

@main
struct LibraryTests {
    static func main() throws {
        let environment = UUID()
        var entry = BridgeEntry(id: UUID(), name: "Inkscape", path: "/test/inkscape.msi",
                                environmentID: environment, arguments: "", frameLimit: .fps60)
        precondition(entry.isInstaller)
        entry.kind = .installer
        let encoded = try JSONEncoder().encode(entry)
        let restored = try JSONDecoder().decode(BridgeEntry.self, from: encoded)
        precondition(restored.isInstaller && restored.kind == .installer)
        entry.path = "/test/inkscape.exe"
        entry.kind = .application
        precondition(!entry.isInstaller)
        entry.path = "/test/portable-install-tool.exe"
        precondition(!entry.isInstaller)
        entry.kind = nil
        precondition(entry.isInstaller)
        var legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(entry)) as! [String: Any]
        legacy.removeValue(forKey: "kind")
        let migrated = try JSONDecoder().decode(BridgeEntry.self, from: JSONSerialization.data(withJSONObject: legacy))
        precondition(migrated.kind == nil && migrated.isInstaller)
        print("Library tests passed")
    }
}
