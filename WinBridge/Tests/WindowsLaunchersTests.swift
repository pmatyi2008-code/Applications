import Foundation

@main
struct WindowsLaunchersTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("WinBridgeLaunchers-" + UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let drive = root.appendingPathComponent("drive_c")
        let folder = drive.appendingPathComponent("Program Files/Example/bin")
        let menu = drive.appendingPathComponent("ProgramData/Microsoft/Windows/Start Menu/Programs")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try fm.createDirectory(at: menu, withIntermediateDirectories: true)
        let exe = folder.appendingPathComponent("example.exe")
        try Data("test".utf8).write(to: exe)

        func word(_ x: Int) -> [UInt8] { [UInt8(x & 255), UInt8((x >> 8) & 255)] }
        func dword(_ x: Int) -> [UInt8] { word(x) + word(x >> 16) }
        func set(_ bytes: inout [UInt8], _ offset: Int, _ value: [UInt8]) {
            bytes.replaceSubrange(offset..<(offset + value.count), with: value)
        }
        func stringData(_ s: String) -> [UInt8] {
            let bytes = Array(s.utf16).flatMap { word(Int($0)) }
            return word(s.utf16.count) + bytes
        }
        func link(path: String, args: String, working: String) -> Data {
            var header = Array(repeating: UInt8(0), count: 76)
            set(&header, 0, dword(76))
            set(&header, 4, [1,0x14,2,0,0,0,0,0,0xc0,0,0,0,0,0,0,0x46])
            set(&header, 20, dword(0xb2))
            let wide: [UInt8] = path.utf16.flatMap { (unit: UInt16) -> [UInt8] in word(Int(unit)) } + [0,0]
            var info = Array(repeating: UInt8(0), count: 36)
            set(&info, 0, dword(36 + wide.count))
            set(&info, 4, dword(36))
            set(&info, 8, dword(1))
            set(&info, 28, dword(36))
            info += wide
            return Data(header + info + stringData(working) + stringData(args))
        }
        let windowsPath = #"C:\Program Files\Example\bin\example.exe"#
        let shortcut = link(path: windowsPath, args: #"--profile "A B" "" --flag"#,
                            working: #"C:\Program Files\Example\bin"#)
        try shortcut.write(to: menu.appendingPathComponent("Example.lnk"))
        try shortcut.write(to: menu.appendingPathComponent("Example - reset preferences.lnk"))
        try Data([1,2,3]).write(to: menu.appendingPathComponent("Broken.lnk"))
        let apps = WindowsLaunchers.discover(in: root)
        precondition(apps.count == 1 && apps[0].name == "Example" && apps[0].source == .shortcut)
        precondition(apps[0].executable == exe)
        precondition(apps[0].arguments == ["--profile", "A B", "", "--flag"])
        precondition(apps[0].workingDirectory?.path == folder.path)
        precondition(WindowsLaunchers.localURL(#"C:\..\outside.exe"#, prefix: root) == nil)
        precondition(WindowsLaunchers.localURL(#"Z:\outside.exe"#, prefix: root) == nil)
        precondition(WindowsLaunchers.localURL(#"c:\program files\example\BIN\EXAMPLE.exe"#, prefix: root)?.path.lowercased() == exe.path.lowercased())
        precondition(WindowsLaunchers.sameTarget(exe, folder.appendingPathComponent("example-3.exe")))
        precondition(WindowsLaunchers.splitArguments(#"a "b c" d"#) == ["a", "b c", "d"])
        precondition(WindowsLaunchers.localURL(#"%ProgramFiles%\Example\bin\example.exe"#, prefix: root)?.path == exe.path)
        var environmentLink = link(path: #"C:\missing.exe"#, args: "", working: "")
        var block = Array(repeating: UInt8(0), count: 0x314)
        set(&block, 0, dword(0x314))
        set(&block, 4, dword(0xa0000001))
        let target: [UInt8] = #"%ProgramFiles%\Example\bin\example.exe"#.utf16.flatMap { (unit: UInt16) -> [UInt8] in word(Int(unit)) }
        set(&block, 268, target)
        environmentLink.append(contentsOf: block)
        try environmentLink.write(to: menu.appendingPathComponent("Environment.lnk"))
        precondition(WindowsLaunchers.discover(in: root).contains { $0.name == "Environment" && $0.executable.path == exe.path })
        try fm.removeItem(at: menu.appendingPathComponent("Environment.lnk"))
        let before = WindowsLaunchers.fingerprint(in: root)
        try Data([4,5,6]).write(to: menu.appendingPathComponent("New.lnk"))
        precondition(WindowsLaunchers.fingerprint(in: root) != before)

        let squirrel = drive.appendingPathComponent("users/" + NSUserName() + "/AppData/Local/ChatApp")
        for version in ["app-1.9.0", "app-1.10.0"] {
            try fm.createDirectory(at: squirrel.appendingPathComponent(version), withIntermediateDirectories: true)
            try Data().write(to: squirrel.appendingPathComponent(version + "/ChatApp.exe"))
        }
        try Data().write(to: squirrel.appendingPathComponent("Update.exe"))
        let squirrelPath = #"C:\users\"# + NSUserName() + #"\AppData\Local\ChatApp\Update.exe"#
        let squirrelLink = link(path: squirrelPath, args: #"--processStart ChatApp.exe --process-start-args "--profile test""#,
                                working: "")
        try squirrelLink.write(to: menu.appendingPathComponent("ChatApp.lnk"))
        let chat = WindowsLaunchers.discover(in: root).first { $0.name == "ChatApp" }
        precondition(chat?.executable.path.contains("app-1.10.0") == true)
        precondition(chat?.arguments == ["--profile", "test"])
        try fm.removeItem(at: menu.appendingPathComponent("ChatApp.lnk"))

        try fm.removeItem(at: menu.appendingPathComponent("Example.lnk"))
        try fm.removeItem(at: menu.appendingPathComponent("Example - reset preferences.lnk"))
        let reg = #"""
        Windows Registry Version 2
        [Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Example] 123
        "DisplayName"="Example Suite"
        "DisplayIcon"="C:\\Program Files\\Example\\bin\\example.exe,0"
        """#
        try Data(reg.utf8).write(to: root.appendingPathComponent("system.reg"))
        let records = WindowsLaunchers.discover(in: root)
        precondition(records.count == 1 && records[0].source == .installedRecord && records[0].name == "Example Suite")
        let cxProgram = drive.appendingPathComponent("users/crossover/AppData/Local/Programs/Microsoft VS Code")
        let cxMenu = drive.appendingPathComponent("users/crossover/AppData/Roaming/Microsoft/Windows/Start Menu/Programs")
        try fm.createDirectory(at: cxProgram, withIntermediateDirectories: true)
        try fm.createDirectory(at: cxMenu, withIntermediateDirectories: true)
        let code = cxProgram.appendingPathComponent("Code.exe")
        try Data().write(to: code)
        try link(path: #"%LOCALAPPDATA%\Programs\Microsoft VS Code\Code.exe"#, args: "", working: "")
            .write(to: cxMenu.appendingPathComponent("Visual Studio Code.lnk"))
        precondition(WindowsLaunchers.localURL(#"%LOCALAPPDATA%\Programs\Microsoft VS Code\Code.exe"#, prefix: root)?.path == code.path)
        precondition(WindowsLaunchers.discover(in: root).contains { $0.name == "Visual Studio Code" && $0.executable.path == code.path })
        precondition(LocalFiles.installedPrograms(in: root).contains {
            $0.resolvingSymlinksInPath().path == code.resolvingSymlinksInPath().path
        })
        let shared = drive.appendingPathComponent("users/Public/Desktop")
        try fm.createDirectory(at: shared, withIntermediateDirectories: true)
        try shortcut.write(to: shared.appendingPathComponent("Shared Example.lnk"))
        precondition(WindowsLaunchers.discover(in: root).contains {
            $0.name == "Shared Example" && $0.source == .shortcut && $0.executable.path == exe.path
        })
        print("Windows launcher tests passed")
    }
}
