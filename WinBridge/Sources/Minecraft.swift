import AppKit
import Foundation

enum Minecraft {
    static let download = URL(string: "https://www.minecraft.net/download")!
    static let storeLink = "ms-windows-store://pdp/?ProductId=9NBLGGH2JHXJ"

    @MainActor static var javaLauncher: URL? {
        let id = "com.mojang.minecraftlauncher"
        let paths = [URL(fileURLWithPath: "/Applications/Minecraft.app"),
                     FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Minecraft.app"),
                     NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)]
        return paths.compactMap { $0 }.first {
            Bundle(url: $0)?.bundleIdentifier == id && Bundle(url: $0)?.executableURL.map {
                FileManager.default.isExecutableFile(atPath: $0.path)
            } == true
        }
    }
}

extension BridgeStore {
    func openMinecraftJava() {
        guard let app = Minecraft.javaLauncher else {
            NSWorkspace.shared.open(Minecraft.download)
            return
        }
        NSWorkspace.shared.openApplication(at: app, configuration: .init()) { [weak self] _, error in
            if let error {
                Task { @MainActor in
                    self?.message = "Minecraft Launcher could not start. " + error.localizedDescription
                }
            }
        }
    }

    func openBedrock() {
        guard #available(macOS 15, *), let app = BedrockLauncher.locate() else {
            message = "For Bedrock Apple chips Mac, MacOS 15 or more and the entire WinBridge Bedrock package is required."
            return
        }
        NSWorkspace.shared.openApplication(at: app, configuration: .init()) { [weak self] _, error in
            if let error {
                Task { @MainActor in
                    self?.message = "The Bedrock starter didn’t open. " + error.localizedDescription
                }
            }
        }
    }

    func openMinecraftWindows() {
        let workspace = NSWorkspace.shared
        let fusion = workspace.urlForApplication(withBundleIdentifier: "com.vmware.fusion")
        let path = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/VMware Fusion/vmInventory")
        let machines = fusion == nil ? [] : WindowsMachines.registered(in: (try? String(contentsOf: path, encoding: .utf8)) ?? "")
        let alert = NSAlert()
        alert.messageText = "Minecraft Bedrock · Windows"
        var instructions = "If you have already installed, start Minecraft for Windows from Windows Start."
        if fusion == nil {
            instructions += "\n\nThe Bedrock PC release requires Windows. You can use the link on your Windows machine."
        }
        instructions += "\n\nTo install, click right on the Windows Start button, select Run menu, then press Ctrl + V and Enter. If the installation does not work, look in Microsoft Store for Minecraft for Windows."
        alert.informativeText = instructions
        let picker = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 300, height: 26), pullsDown: false)
        if !machines.isEmpty {
            for machine in machines { picker.menu?.addItem(withTitle: machine.deletingPathExtension().lastPathComponent,
                                                            action: nil, keyEquivalent: "") }
            picker.selectItem(at: 0)
            alert.accessoryView = picker
        }
        alert.addButton(withTitle: fusion == nil ? "Copy Store Link" : "Copy Link and Open VMware")
        if fusion != nil { alert.addButton(withTitle: "Open VMware only") }
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            NSPasteboard.general.clearContents()
            guard NSPasteboard.general.setString(Minecraft.storeLink, forType: .string) else {
                message = "Could not copy Microsoft Store link to the clipboard."
                return
            }
        } else if fusion == nil || response != .alertSecondButtonReturn { return }
        guard let fusion else { return }
        let completion: @Sendable (NSRunningApplication?, Error?) -> Void = { [weak self] _, error in
            if let error {
                Task { @MainActor in self?.message = "VMware did not open. " + error.localizedDescription }
            }
        }
        if machines.indices.contains(picker.indexOfSelectedItem) {
            workspace.open([machines[picker.indexOfSelectedItem]], withApplicationAt: fusion,
                           configuration: .init(), completionHandler: completion)
        } else {
            workspace.openApplication(at: fusion, configuration: .init(), completionHandler: completion)
        }
    }
}
