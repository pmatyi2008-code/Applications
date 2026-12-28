import Foundation

@main
struct ApplicationManagementTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("WinBridgeManagementTests-" + UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let prefix = root.appendingPathComponent("Prefix")
        let app = prefix.appendingPathComponent("drive_c/Program Files/Example")
        try fm.createDirectory(at: app, withIntermediateDirectories: true)
        let exe = app.appendingPathComponent("example.exe")
        let uninstaller = app.appendingPathComponent("unins000.exe")
        try Data().write(to: exe)
        try Data().write(to: uninstaller)
        let env = UUID()
        let entry = BridgeEntry(id: UUID(), name: "Example", path: exe.path,
                                environmentID: env, arguments: "", frameLimit: .fps60, kind: .application)
        let registry = #"""
        [Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Example] 123
        "DisplayName"="Example"
        "InstallLocation"="C:\\Program Files\\Example\\"
        "UninstallString"="\"C:\\Program Files\\Example\\unins000.exe\" /SILENT"
        """#
        try Data(registry.utf8).write(to: prefix.appendingPathComponent("system.reg"))
        let command = ApplicationManagement.uninstallCommand(for: entry, prefix: prefix)
        precondition(command?.arguments == [#"C:\Program Files\Example\unins000.exe"#, "/SILENT"])
        precondition(command?.workingDirectory?.path == app.path)

        let msi = #"""
        [Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Example] 123
        "DisplayName"="Example"
        "InstallLocation"="C:\\Program Files\\Example\\"
        "UninstallString"=str(2):"MsiExec.exe /I{15D8477C-2591-49DF-B5E9-A69E1CDE95AD}"
        """#
        try Data(msi.utf8).write(to: prefix.appendingPathComponent("system.reg"))
        precondition(ApplicationManagement.uninstallCommand(for: entry, prefix: prefix)?.arguments
                     == ["msiexec", "/x", "{15D8477C-2591-49DF-B5E9-A69E1CDE95AD}"])

        var other = entry
        other.id = UUID()
        other.name = "Other"
        other.path = app.appendingPathComponent("other.exe").path
        let launcher = WindowsLauncher(name: "Other", executable: other.launchURL)
        precondition(!ApplicationManagement.canRemoveEnvironment(env, selected: [entry],
                     entries: [entry, other], launchers: []))
        precondition(!ApplicationManagement.canRemoveEnvironment(env, selected: [entry],
                     entries: [entry], launchers: [launcher]))
        precondition(ApplicationManagement.canRemoveEnvironment(env, selected: [entry],
                     entries: [entry], launchers: [WindowsLauncher(name: "Example", executable: exe)]))

        let inkscape = BridgeEntry(id: UUID(), name: "Inkscape", path: app.appendingPathComponent("inkscape.exe").path,
                                   environmentID: env, arguments: "", frameLimit: .fps60)
        let inkview = BridgeEntry(id: UUID(), name: "Inkview", path: app.appendingPathComponent("inkview.exe").path,
                                  environmentID: env, arguments: "", frameLimit: .fps60)
        let inkLaunchers = [WindowsLauncher(name: "Inkscape", executable: inkscape.launchURL),
                            WindowsLauncher(name: "Inkview", executable: inkview.launchURL)]
        let inkGroups = ApplicationLibrary.groups([inkview, inkscape], environments: [], preferred: [:], exists: { _ in true })
        precondition(inkGroups.count == 1 && inkGroups[0].primary.id == inkscape.id)
        precondition(ApplicationLibrary.companionOwner(inkview, in: [inkscape, inkview])?.id == inkscape.id)
        precondition(ApplicationManagement.canRemoveEnvironment(env, selected: [inkscape],
                     entries: [inkscape, inkview], launchers: inkLaunchers))
        precondition(!ApplicationManagement.canRemoveEnvironment(env, selected: [inkview],
                     entries: [inkscape, inkview], launchers: inkLaunchers))
        precondition(!ApplicationLibrary.isInkscapeCompanion(
            root.appendingPathComponent("elsewhere/inkview.exe"), of: inkscape.launchURL))

        let program = root.appendingPathComponent("Programs").appendingPathComponent(entry.id.uuidString)
        try fm.createDirectory(at: program, withIntermediateDirectories: true)
        var managed = entry
        managed.managedPath = program.appendingPathComponent("example.exe").path
        precondition(ApplicationManagement.ownedProgramDirectory(managed, root: root)?.path == program.path)
        managed.managedPath = exe.path
        precondition(ApplicationManagement.ownedProgramDirectory(managed, root: root) == nil)

        let steam1 = BridgeEntry(id: UUID(), name: "Steam", path: "/a/Steam/steam.exe",
                                 environmentID: UUID(), arguments: "", frameLimit: .fps60)
        let steam2 = BridgeEntry(id: UUID(), name: "steam", path: "/b/Steam/Steam.exe",
                                 environmentID: UUID(), arguments: "", frameLimit: .fps60)
        let environments = [BridgeEnvironment(id: steam1.environmentID, name: "Old"),
                            BridgeEnvironment(id: steam2.environmentID, name: "New", engine: .steam)]
        let groups = ApplicationLibrary.groups([steam1, steam2, entry], environments: environments,
                                                preferred: [:], exists: { _ in true })
        precondition(groups.count == 2 && groups[0].entries.count == 2 && groups[0].primary.id == steam2.id)
        let preferred = ApplicationLibrary.groups([steam1, steam2], environments: environments,
                            preferred: ["steam": steam1.id], exists: { _ in true })
        precondition(preferred[0].primary.id == steam1.id)
        let missing = ApplicationLibrary.groups([steam1, steam2], environments: environments,
                            preferred: ["steam": steam1.id], exists: { $0.id != steam1.id })
        precondition(missing[0].primary.id == steam2.id)
        print("Application management tests passed")
    }
}
