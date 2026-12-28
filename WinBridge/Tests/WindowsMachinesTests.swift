import Foundation

@main
struct WindowsMachinesTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("WinBridgeVM-" + UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        var inventory = ""
        var expected: [URL] = []
        for (i, guest) in ["arm-windows11-64", "ubuntu-64", "windows10-64", "windows7"].enumerated() {
            let folder = root.appendingPathComponent("Guest \(i).vmwarevm", isDirectory: true)
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent("Windows 11.vmx")
            try Data("displayName = \"Windows\"\nguestOS = \"\(guest)\"\n".utf8).write(to: file)
            inventory += "vmlist\(i).config = \"\(file.path)\"\n"
            if i == 0 || i == 2 { expected.append(folder) }
        }
        precondition(WindowsMachines.registered(in: inventory + inventory).map(\.path) == expected.map(\.path))
        precondition(WindowsMachines.registered(in: "vmlist1.config = \"missing.vmx\"").isEmpty)
        print("Windows machine discovery tests passed")
    }
}
