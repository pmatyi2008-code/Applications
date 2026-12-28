import Foundation

@main
struct LocalFilesTests {
    static func main() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("WinBridgeTests-" + UUID().uuidString)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        let home = base.appendingPathComponent("home")
        let prefix = base.appendingPathComponent("prefix")
        let profile = prefix.appendingPathComponent("drive_c/users/test")
        let documents = home.appendingPathComponent("Documents")
        try fm.createDirectory(at: documents, withIntermediateDirectories: true)
        try Data("original".utf8).write(to: documents.appendingPathComponent("note.txt"))
        try fm.createDirectory(at: profile, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: profile.appendingPathComponent("Documents"), withDestinationURL: documents)
        let other = base.appendingPathComponent("other")
        try fm.createDirectory(at: other, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: profile.appendingPathComponent("Music"), withDestinationURL: other)

        try LocalFiles.prepareProfile(in: prefix, homeDirectory: home, username: "test")
        try LocalFiles.prepareProfile(in: prefix, homeDirectory: home, username: "test")
        precondition((try? fm.destinationOfSymbolicLink(atPath: profile.appendingPathComponent("Documents").path)) == nil)
        precondition((try? fm.destinationOfSymbolicLink(atPath: profile.appendingPathComponent("Music").path)) == other.path)
        let original = try Data(contentsOf: documents.appendingPathComponent("note.txt"))
        precondition(original == Data("original".utf8))
        precondition(fm.fileExists(atPath: profile.appendingPathComponent("Videos").path))

        let source = base.appendingPathComponent("setup.exe")
        try Data("installer".utf8).write(to: source)
        let copy = try LocalFiles.copyFile(source, to: base.appendingPathComponent("store"), entryID: UUID())
        let copied = try Data(contentsOf: copy)
        precondition(copied == Data("installer".utf8))
        let program = base.appendingPathComponent("portable")
        try fm.createDirectory(at: program, withIntermediateDirectories: true)
        try Data("app".utf8).write(to: program.appendingPathComponent("app.exe"))
        try Data("dependency".utf8).write(to: program.appendingPathComponent("data.bin"))
        let executable = try LocalFiles.copyProgramFolder(program, executable: "app.exe",
            to: base.appendingPathComponent("store"), entryID: UUID())
        precondition(fm.fileExists(atPath: executable.deletingLastPathComponent().appendingPathComponent("data.bin").path))
        let installer = base.appendingPathComponent("installer")
        try fm.createDirectory(at: installer, withIntermediateDirectories: true)
        let setup = installer.appendingPathComponent("setup.exe")
        try Data("setup".utf8).write(to: setup)
        try Data("part".utf8).write(to: installer.appendingPathComponent("setup-1.bin"))
        let staged = try LocalFiles.stageInstaller(setup, folder: installer, prefix: prefix, entryID: UUID())
        precondition(fm.fileExists(atPath: staged.deletingLastPathComponent().appendingPathComponent("setup-1.bin").path))
        precondition(LocalFiles.windowsPath(staged, prefix: prefix).hasPrefix("C:\\WinBridge\\Installers\\"))
        precondition(LocalFiles.windowsPath(setup, prefix: prefix).hasPrefix("Z:\\"))
        precondition(fm.fileExists(atPath: setup.path))
        let installed = prefix.appendingPathComponent("drive_c/Program Files/Example/bin")
        try fm.createDirectory(at: installed, withIntermediateDirectories: true)
        try Data("app".utf8).write(to: installed.appendingPathComponent("example.exe"))
        try Data("uninstall".utf8).write(to: installed.appendingPathComponent("unins000.exe"))
        let programs = LocalFiles.installedPrograms(in: prefix)
        precondition(programs.map(\.lastPathComponent) == ["example.exe"])
        let gimp = URL(fileURLWithPath: "/test/GIMP 3/bin/gimp.exe")
        let version = URL(fileURLWithPath: "/test/GIMP 3/bin/gimp-3.2.exe")
        let console = URL(fileURLWithPath: "/test/GIMP 3/bin/gimp-console.exe")
        precondition(LocalFiles.primaryProgram(in: [console, version, gimp],
            installerName: "gimp-3.2.8-setup") == gimp)
        precondition(LocalFiles.primaryProgram(in: [console],
            installerName: "gimp-3.2.8-setup") == nil)
        precondition(LocalFiles.primaryProgram(in: [URL(fileURLWithPath: "/test/factorio.exe")],
            installerName: "Setup_FactorioDemo_2.1.23")?.lastPathComponent == "factorio.exe")
        let inkscape = URL(fileURLWithPath: "/test/Program Files/Inkscape/bin/inkscape.exe")
        let gdb = URL(fileURLWithPath: "/test/Program Files/Inkscape/bin/gdb.exe")
        let python = URL(fileURLWithPath: "/test/Program Files/Inkscape/bin/python.exe")
        precondition(LocalFiles.primaryProgram(in: [gdb, python, inkscape],
            installerName: "inkscape-1.4.4_2026-05-05_dcaf3e7-x64.signed_xMx7DJV") == inkscape)
        precondition(LocalFiles.primaryApplications(in: [gdb, python, inkscape, console, version, gimp])
            .map(\.lastPathComponent).sorted() == ["gimp.exe", "inkscape.exe"])
        precondition(LocalFiles.looksLikeInstaller(base.appendingPathComponent("inkscape.msi")))
        let nsis = base.appendingPathComponent("download.exe")
        try Data("header NullsoftInst".utf8).write(to: nsis)
        precondition(LocalFiles.looksLikeInstaller(nsis))
        precondition(!LocalFiles.looksLikeInstaller(inkscape))
        let wine = base.appendingPathComponent("wine")
        let fonts = wine.appendingPathComponent("share/wine/fonts")
        try fm.createDirectory(at: fonts, withIntermediateDirectories: true)
        for font in ["tahoma.ttf", "tahomabd.ttf"] {
            try Data("font".utf8).write(to: fonts.appendingPathComponent(font))
        }
        try LocalFiles.prepareUIFonts(in: prefix, wineRoot: wine)
        let installedFont = prefix.appendingPathComponent("drive_c/windows/Fonts/tahoma.ttf")
        try Data("existing".utf8).write(to: installedFont)
        try LocalFiles.prepareUIFonts(in: prefix, wineRoot: wine)
        let retainedFont = try Data(contentsOf: installedFont)
        precondition(retainedFont == Data("existing".utf8))
        for name in ["Setup-2.BIN", "setup.cab", "setup.001", "setupXYZ.bin", "unrelated.bin", "private.dat"] {
            try Data().write(to: installer.appendingPathComponent(name))
        }
        try fm.createSymbolicLink(at: installer.appendingPathComponent("setup-3.bin"), withDestinationURL: setup)
        let single = try LocalFiles.stageInstaller(setup, folder: nil, prefix: prefix, entryID: UUID())
        let stagedNames = try fm.contentsOfDirectory(atPath: single.deletingLastPathComponent().path)
        precondition(Set(stagedNames) == ["setup.exe", "setup-1.bin", "Setup-2.BIN", "setup.cab", "setup.001"])
        let nested = installer.appendingPathComponent("Al mappa/bin")
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        let nestedFile = nested.appendingPathComponent("setup.exe")
        for name in ["setup.exe", "app.msi", "unins000.exe", "app.dll"] {
            try Data().write(to: nested.appendingPathComponent(name))
        }
        let escaped = nested.appendingPathComponent("bad.exe")
        try fm.createSymbolicLink(at: escaped, withDestinationURL: nsis)
        precondition((try? LocalFiles.relativeExecutable(escaped, in: installer)) == nil)
        precondition((try? LocalFiles.relativeExecutable(installer.appendingPathComponent("../download.exe"), in: installer)) == nil)
        let choices = try LocalFiles.folderLaunchers(in: installer)
        precondition(choices.map(\.lastPathComponent) == ["setup.exe", "app.msi", "setup.exe"])
        let relative = try LocalFiles.relativeExecutable(nestedFile, in: installer)
        precondition(relative == "Al mappa/bin/setup.exe")
        let nestedStage = try LocalFiles.stageInstaller(nestedFile, folder: installer, prefix: prefix, entryID: UUID())
        precondition(nestedStage.path.hasSuffix("/" + relative))
        let portable = try LocalFiles.copyProgramFolder(installer, executable: relative, to: prefix, entryID: UUID())
        for file in [portable, nestedStage] {
            precondition(fm.fileExists(atPath: file.deletingLastPathComponent().appendingPathComponent("app.dll").path))
        }
        precondition(!LocalFiles.canImportFolder(base, root: prefix))
        precondition(!LocalFiles.canImportFolder(portable.deletingLastPathComponent(), root: prefix))
        let bootstrap = base.appendingPathComponent("MinecraftInstaller (1).exe")
        try Data("MZ MinecraftInstaller.App Windows.Foundation.UniversalApiContract".utf8).write(to: bootstrap)
        precondition(LocalFiles.installerFormat(bootstrap) == .minecraftStore)
        let renamed = base.appendingPathComponent("download-2.EXE")
        try fm.copyItem(at: bootstrap, to: renamed)
        precondition(LocalFiles.installerFormat(renamed) == .minecraftStore)
        for contents in ["MZ MinecraftInstaller.App", "MZ Windows.Foundation.UniversalApiContract", "Java"] {
            try Data(contents.utf8).write(to: bootstrap)
            precondition(LocalFiles.installerFormat(bootstrap) != .minecraftStore)
        }
        precondition(LocalFiles.installerFormat(base.appendingPathComponent("MinecraftInstaller.msi")) == .msi)
        print("LocalFiles tests passed")
    }
}
