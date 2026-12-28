import AppKit
import Combine
import Foundation
import UniformTypeIdentifiers

private struct CleanRemovalPlan {
    var environments: [UUID: URL] = [:]
    var programs: [UUID: URL] = [:]
    var entries: [BridgeEntry] = []
}

private struct CompatibilityContext {
    var original: BridgeEntry
    var trial: CompatibilityTrialRecord
    var runID: UUID
    var mapped: BridgeEntry?
    var process: Process?
    var awaitingConfirmation = false
    var stopping = false
}

@MainActor
final class BridgeStore: ObservableObject {
    @Published private(set) var data = BridgeData()
    @Published var page: BridgePage = .library
    @Published var libraryKind: BridgeEntryKind = .application
    @Published var editor: EditorRequest?
    @Published var message: String?
    @Published private(set) var running: Set<UUID> = []
    @Published private(set) var copying: Set<UUID> = []
    @Published private(set) var stoppingEnvironments: Set<UUID> = []
    @Published private(set) var preparingEnvironments: Set<UUID> = []
    @Published private(set) var selectedRun: UUID?
    @Published private(set) var wineReady: Bool?
    @Published private(set) var wineCheckMessage = ""
    @Published private(set) var compatibilityProgress: [UUID: String] = [:]

    private let fm = FileManager.default
    private var processes: [UUID: Process] = [:]
    private var requestedStops: Set<UUID> = []
    private var queuedFiles: [(URL, UUID?)] = []
    private var canSave = true
    private var handledLaunchArguments = false
    private var pendingLaunch: Set<UUID> = []
    @Published private(set) var scanningFolder = false
    private var monitorTask: Task<Void, Never>?
    private var launcherFingerprints: [UUID: String] = [:]
    private var checkingFingerprints = false
    private var monitorTick = 0
    private var compatibilityContexts: [UUID: CompatibilityContext] = [:]
    @Published private(set) var scanningEnvironments: Set<UUID> = []
    let root: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        root = support.appendingPathComponent("WinBridge", isDirectory: true)
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            let file = root.appendingPathComponent("Library.json")
            if fm.fileExists(atPath: file.path) {
                data = try JSONDecoder().decode(BridgeData.self, from: Data(contentsOf: file))
            }
        } catch {
            canSave = false
            message = "The library cannot be read. Original data remains. " + error.localizedDescription
        }
        if canSave {
            var changed = false
            for trial in data.compatibilityTrials ?? [] {
                if let index = data.entries.firstIndex(where: { $0.id == trial.entryID }),
                   data.entries[index].compatibility?.lastResult == "Testing in progress · " + trial.engine.title {
                    data.entries[index].compatibility?.lastResult = "The previous test has been interrupted. The remaining test can be handled on the Running Environment page."
                    changed = true
                }
            }
            for index in data.entries.indices where data.entries[index].kind == nil {
                let entry = data.entries[index]
                let installer = entry.installerSourcePrepared == true || entry.isInstaller
                    || LocalFiles.looksLikeInstaller(entry.launchURL)
                data.entries[index].kind = installer ? .installer : .application
                changed = true
            }
            for i in data.entries.indices where data.entries[i].isInstaller {
                let entry = data.entries[i]
                guard entry.managedPath != nil || !LocalFiles.needsLocalCopy(entry.url),
                      fm.fileExists(atPath: entry.launchURL.path) else { continue }
                let recognized = LocalFiles.installerFormat(entry.launchURL) == .minecraftStore
                if recognized != (entry.minecraftStore == true) {
                    data.entries[i].minecraftStore = recognized ? true : nil
                    changed = true
                }
            }
            let environments = data.environments.filter { !$0.isArchived }
                .sorted { $0.engine == .steam && $1.engine != .steam }
            for environment in environments {
                if discoverSteam(in: environment.id) { changed = true }
                if discoverFactorio(in: environment.id) { changed = true }
            }
            if changed { save() }
            for environment in environments { scanInstalledApplications(in: environment.id) }
        }
        checkWine()
        startLauncherMonitoring()
    }

    var wine: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("Runtime/wswine.bundle/bin/wine")
    }
    var runtimeAvailable: Bool {
        guard let wine else { return false }
        return fm.isExecutableFile(atPath: wine.path)
    }
    var runtimeVersion: String {
        guard let file = Bundle.main.resourceURL?.appendingPathComponent("Runtime/wswine.bundle/version"),
              let value = try? String(contentsOf: file, encoding: .utf8) else { return "Not available" }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var metalAvailable: Bool {
        guard let wine else { return false }
        let lib = wine.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("lib/wine")
        return fm.fileExists(atPath: lib.appendingPathComponent("x86_64-unix/winemetal.so").path)
            && fm.fileExists(atPath: lib.appendingPathComponent("x86_64-windows/d3d11.dll").path)
    }
    var steamEngineAvailable: Bool {
        guard #available(macOS 26.0, *), let resources = Bundle.main.resourceURL else { return false }
        return fm.isExecutableFile(atPath: resources.appendingPathComponent("Runtime/SteamWine/bin/wine").path)
    }
    var needsRosetta: Bool {
        #if arch(arm64)
        return true
        #else
        return false
        #endif
    }
    func checkWine() {
        guard runtimeAvailable, let wine else {
            wineReady = false
            wineCheckMessage = "The Wine engine is missing."
            return
        }
        wineReady = nil
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let process = Process()
            let output = Pipe()
            process.executableURL = wine
            process.arguments = ["--version"]
            process.standardOutput = output
            process.standardError = output
            let result: (Bool, String)
            do {
                try process.run()
                let bytes = output.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                result = (process.terminationStatus == 0,
                          String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
            } catch {
                result = (false, error.localizedDescription)
            }
            Task { @MainActor in
                self?.wineReady = result.0
                self?.wineCheckMessage = result.1
            }
        }
    }
    func prefix(_ id: UUID) -> URL {
        let folder = data.environments.first(where: { $0.id == id })?.prefixFolder ?? "Prefix"
        return root.appendingPathComponent("Environments", isDirectory: true)
            .appendingPathComponent(id.uuidString, isDirectory: true)
            .appendingPathComponent(folder, isDirectory: true)
    }
    private func engine(_ id: UUID) -> BridgeEngine {
        data.environments.first(where: { $0.id == id })?.engine ?? .standard
    }
    func engineTitle(_ id: UUID) -> String { engine(id).title }
    private func wine(for id: UUID) -> URL? {
        runtimeWine(engine(id))
    }
    private func environmentFolder(_ id: UUID) -> URL {
        root.appendingPathComponent("Environments", isDirectory: true)
            .appendingPathComponent(id.uuidString, isDirectory: true)
    }
    func environmentName(_ id: UUID) -> String {
        data.environments.first { $0.id == id }?.name ?? "Unknown environment"
    }
    var applicationGroups: [ApplicationGroup] {
        ApplicationLibrary.groups(data.entries, environments: data.environments,
                                  preferred: data.preferredEntryIDs ?? [:], exists: exists)
    }
    func group(for entry: BridgeEntry) -> ApplicationGroup? {
        applicationGroups.first { $0.id == ApplicationLibrary.key(entry) }
    }
    func prefer(_ entry: BridgeEntry) {
        guard data.entries.contains(where: { $0.id == entry.id }) else { return }
        var preferred = data.preferredEntryIDs ?? [:]
        preferred[ApplicationLibrary.key(entry)] = entry.id
        data.preferredEntryIDs = preferred
        save()
    }
    func inkview(for entry: BridgeEntry) -> BridgeEntry? {
        data.entries.first {
            $0.environmentID == entry.environmentID &&
                ApplicationLibrary.companionOwner($0, in: data.entries)?.id == entry.id
        }
    }

    func removeInkview(_ companion: BridgeEntry, from owner: BridgeEntry) {
        let id = owner.environmentID
        guard !isEnvironmentBusy(id), inkview(for: owner)?.id == companion.id,
              let wine = wine(for: id) else { return }
        let target = prefix(id)
        let executable = companion.launchURL
        guard ApplicationManagement.contains(target, executable),
              executable.standardizedFileURL.path == executable.resolvingSymlinksInPath().path else {
            message = "The Inkview file cannot be safely removed from this environment."
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Remove the Inkview viewer?"
        alert.informativeText = "The inkview.exe and the Windows commands that point to it will go to Trash. Inkscape and its common files will remain. An Inkscape update can restore Inkview."
        alert.addButton(withTitle: "Move to Trash").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let steam = engine(id) != .standard
        preparingEnvironments.insert(id)
        Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .userInitiated) { () -> (Bool, [String]) in
                guard ApplicationManagement.waitForIdle(prefix: target, wine: wine, steam: steam) else {
                    return (false, ["The Windows environment is still running. Close the programs and try again."])
                }
                let shortcuts = WindowsLaunchers.shortcutFiles(for: executable, in: target)
                let fm = FileManager.default
                do {
                    guard ApplicationManagement.contains(target, executable),
                          executable.standardizedFileURL.path == executable.resolvingSymlinksInPath().path else {
                        throw CocoaError(.fileWriteNoPermission)
                    }
                    try fm.trashItem(at: executable, resultingItemURL: nil)
                } catch {
                    return (false, ["Cannot delete Inkview. " + error.localizedDescription])
                }
                var errors: [String] = []
                for shortcut in shortcuts {
                    guard ApplicationManagement.contains(target, shortcut),
                          shortcut.standardizedFileURL.path == shortcut.resolvingSymlinksInPath().path else {
                        errors.append(shortcut.lastPathComponent + ": the path is a symbolic link.")
                        continue
                    }
                    do { try fm.trashItem(at: shortcut, resultingItemURL: nil) }
                    catch { errors.append(shortcut.lastPathComponent + ": " + error.localizedDescription) }
                }
                return (true, errors)
            }.value
            guard let self else { return }
            self.preparingEnvironments.remove(id)
            if result.0 {
                self.remove(companion)
                self.message = result.1.isEmpty ? "Inkview was moved to the Trash."
                    : "Inkview was moved to the Trash. " + result.1.joined(separator: "\n")
            } else {
                self.message = result.1.joined(separator: "\n")
            }
        }
    }
    func exists(_ entry: BridgeEntry) -> Bool {
        // Avoid repeatedly reading a protected source path while drawing the library.
        if entry.managedPath == nil && LocalFiles.needsLocalCopy(entry.url) { return true }
        return fm.fileExists(atPath: entry.launchURL.path)
    }
    func isEnvironmentBusy(_ id: UUID) -> Bool {
        stoppingEnvironments.contains(id) || preparingEnvironments.contains(id) ||
            data.entries.contains { $0.environmentID == id && (running.contains($0.id) || copying.contains($0.id)) }
    }
    func runRecord(_ id: UUID) -> RunRecord? { data.runs.first { $0.id == id } }
    func selectRun(_ id: UUID) { selectedRun = id }

    func handleLaunchArguments() {
        guard !handledLaunchArguments else { return }
        handledLaunchArguments = true
        guard ProcessInfo.processInfo.arguments.contains("--launch-steam") else { return }
        guard let steam = data.entries.first(where: { $0.isSteamClient && fm.fileExists(atPath: $0.url.path) }) else {
            message = "Steam installed not found in the library."
            return
        }
        launch(steam)
    }

    private func save() {
        guard canSave else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(data).write(to: root.appendingPathComponent("Library.json"), options: .atomic)
        } catch {
            message = "Could not save directory: " + error.localizedDescription
        }
    }

    func chooseFiles(environmentID: UUID? = nil) {
        let panel = NSOpenPanel()
        panel.title = "Add Windows program or installer"
        panel.prompt = "Add"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = ["exe", "msi"].compactMap { UTType(filenameExtension: $0) }
        if environmentID == nil {
            panel.directoryURL = fm.urls(for: .downloadsDirectory, in: .userDomainMask).first
        }
        if let environmentID {
            let drive = prefix(environmentID).appendingPathComponent("drive_c", isDirectory: true)
            if fm.fileExists(atPath: drive.path) { panel.directoryURL = drive }
        }
        if panel.runModal() == .OK { queueImports(panel.urls, environmentID: environmentID) }
    }
    func chooseProgramFolder() {
        let panel = NSOpenPanel()
        panel.title = "Add Program Folder"
        panel.message = "Select the program’s own folder."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        queueImports([folder])
    }

    private func scanImportFolder(_ folder: URL, environmentID: UUID?) {
        guard LocalFiles.canImportFolder(folder, root: root) else {
            message = "Choose the program’s own folder. The full Download Folder and WinBridge internal folders cannot be added like this."
            return
        }
        scanningFolder = true
        Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Result { try LocalFiles.folderLaunchers(in: folder) }
            }.value
            guard let self else { return }
            self.scanningFolder = false
            do {
                let files = try result.get()
                guard var executable = files.first else {
                    self.message = "I can’t find .exe or .msi file in the folder. If you have a compressed file, unpack first."
                    return
                }
                if files.count > 1 {
                    let alert = NSAlert()
                    alert.messageText = "Which file do you want to start?"
                    alert.informativeText = "I’ll copy the entire folder with the selected startup file."
                    let picker = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 420, height: 26), pullsDown: false)
                    for file in files { picker.addItem(withTitle: String(file.path.dropFirst(folder.path.count + 1))) }
                    alert.accessoryView = picker
                    alert.addButton(withTitle: "Choose")
                    alert.addButton(withTitle: "Cancel")
                    guard alert.runModal() == .alertFirstButtonReturn, files.indices.contains(picker.indexOfSelectedItem) else {
                        self.advanceImport()
                        return
                    }
                    executable = files[picker.indexOfSelectedItem]
                }
                self.editor = EditorRequest(entry: nil, file: executable, environmentID: environmentID, programFolder: folder)
            } catch {
                self.message = "Could not read folder. " + error.localizedDescription
            }
        }
    }

    func queueImports(_ urls: [URL], environmentID: UUID? = nil) {
        let valid = urls.filter { url in
            url.isFileURL && (["exe", "msi"].contains(url.pathExtension.lowercased()) ||
                (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true)
        }
        guard !valid.isEmpty else {
            message = "Choose .exe or .msi file, or unpacked folder of the program."
            return
        }
        queuedFiles.append(contentsOf: valid.map { ($0, environmentID) })
        advanceImport()
    }

    func advanceImport() {
        guard editor == nil, !scanningFolder, message == nil, !queuedFiles.isEmpty else { return }
        let (file, environment) = queuedFiles.removeFirst()
        page = .library
        if (try? file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            scanImportFolder(file.resolvingSymlinksInPath(), environmentID: environment)
            return
        }
        let owner = data.environments.first { !$0.isArchived &&
            ApplicationManagement.contains(prefix($0.id).appendingPathComponent("drive_c"), file)
        }
        editor = EditorRequest(entry: nil, file: file, environmentID: environment ?? owner?.id)
    }

    func editorDismissed() {
        for id in pendingLaunch.subtracting(copying) {
            pendingLaunch.remove(id)
            if let entry = data.entries.first(where: { $0.id == id }) { launch(entry) }
        }
        advanceImport()
    }
    func edit(_ entry: BridgeEntry) {
        editor = EditorRequest(entry: entry, file: entry.url, environmentID: entry.environmentID)
    }
    func upsert(_ request: EditorRequest, name: String, environmentID: UUID?, newEnvironmentName: String,
                arguments: String, frameLimit: FrameLimit, muteAudio: Bool, kind: BridgeEntryKind, preferredEngine: BridgeEngine? = nil) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        if var entry = request.entry {
            entry.name = cleanName
            if entry.arguments != arguments || entry.kind != kind {
                entry.launchArgumentValues = nil
                entry.discoveredFrom = nil
            }
            entry.arguments = arguments
            entry.frameLimit = frameLimit
            entry.muteAudio = muteAudio
            entry.kind = kind
            if let i = data.entries.firstIndex(where: { $0.id == entry.id }) { data.entries[i] = entry }
        } else {
            let minecraft = LocalFiles.installerFormat(request.file) == .minecraftStore
            if minecraft, data.entries.contains(where: { $0.minecraftStore == true }) {
                libraryKind = .application
                return
            }
            let envID: UUID
            if let environmentID, data.environments.contains(where: { $0.id == environmentID }) {
                envID = environmentID
            } else {
                envID = UUID()
                let cleanEnv = newEnvironmentName.trimmingCharacters(in: .whitespacesAndNewlines)
                let selected = preferredEngine ?? (steamEngineAvailable && kind == .installer &&
                    request.file.lastPathComponent.lowercased().hasPrefix("vscodeusersetup") ? .crossover : nil)
                data.environments.append(BridgeEnvironment(id: envID, name: cleanEnv.isEmpty ? cleanName : cleanEnv,
                                                           engine: selected))
            }
            var entry = BridgeEntry(id: UUID(), name: cleanName, path: request.file.path,
                                    environmentID: envID, arguments: arguments,
                                    frameLimit: frameLimit, lastLaunch: nil)
            entry.muteAudio = muteAudio
            entry.kind = kind
            if minecraft {
                entry.minecraftStore = true
                entry.kind = .installer
            }
            data.entries.append(entry)
            if entry.minecraftStore != true { pendingLaunch.insert(entry.id) }
            data.ignoredProgramPaths?.removeAll { $0 == entry.launchURL.standardizedFileURL.path.lowercased() }
            if request.programFolder != nil || LocalFiles.needsLocalCopy(request.file) || kind == .installer {
                importProgramFolder(minecraft ? nil : request.programFolder, entry: entry)
            }
        }
        libraryKind = kind
        save()
    }

    private func importProgramFolder(_ folder: URL?, entry: BridgeEntry) {
        copying.insert(entry.id)
        let destinationRoot = root
        let targetPrefix = prefix(entry.environmentID)
        let installer = isInstaller(entry)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result {
                if installer {
                    return try LocalFiles.stageInstaller(entry.url, folder: folder, prefix: targetPrefix, entryID: entry.id)
                }
                guard let folder else { return try LocalFiles.copyFile(entry.url, to: destinationRoot, entryID: entry.id) }
                let relative = try LocalFiles.relativeExecutable(entry.url, in: folder)
                return try LocalFiles.copyProgramFolder(folder, executable: relative, to: destinationRoot, entryID: entry.id)
            }
            Task { @MainActor in
                guard let self else { return }
                self.copying.remove(entry.id)
                switch result {
                case .success(let copy):
                    if let index = self.data.entries.firstIndex(where: { $0.id == entry.id }) {
                        self.data.entries[index].managedPath = copy.path
                        self.data.entries[index].minecraftStore = LocalFiles.installerFormat(copy) == .minecraftStore ? true : nil
                        if folder != nil {
                            self.data.entries[index].path = entry.path
                            self.data.entries[index].workingDirectory = nil
                        }
                        if installer { self.data.entries[index].installerSourcePrepared = true }
                        self.save()
                        if self.editor == nil, self.pendingLaunch.remove(entry.id) != nil {
                            self.launch(self.data.entries[index])
                        }
                    }
                case .failure(let error):
                    self.pendingLaunch.remove(entry.id)
                    self.message = "Cannot copy. Reselect file or program folder. " + error.localizedDescription
                }
            }
        }
    }

    @discardableResult
    private func discoverSteam(in environmentID: UUID) -> Bool {
        guard !data.entries.contains(where: { $0.environmentID == environmentID && $0.isSteamClient && exists($0) }) else { return false }
        let drive = prefix(environmentID).appendingPathComponent("drive_c", isDirectory: true)
        for path in ["Program Files (x86)/Steam", "Program Files/Steam"] {
            let folder = drive.appendingPathComponent(path, isDirectory: true)
            guard let files = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil),
                  let executable = files.first(where: { $0.lastPathComponent.lowercased() == "steam.exe" }) else { continue }
            guard !(data.ignoredProgramPaths ?? []).contains(executable.standardizedFileURL.path.lowercased()),
                  !data.entries.contains(where: { $0.environmentID == environmentID && $0.path == executable.path }) else {
                return false
            }
            data.entries.append(BridgeEntry(id: UUID(), name: "Steam", path: executable.path,
                environmentID: environmentID, arguments: "", frameLimit: .fps60))
            return true
        }
        return false
    }

    @discardableResult
    private func discoverFactorio(in environmentID: UUID) -> Bool {
        let drive = prefix(environmentID).appendingPathComponent("drive_c", isDirectory: true)
        let paths = ["Program Files/Factorio/bin/x64/factorio.exe",
                     "Program Files (x86)/Factorio/bin/x64/factorio.exe",
                     "Program Files (x86)/Steam/steamapps/common/Factorio/bin/x64/factorio.exe"]
        for path in paths {
            let file = drive.appendingPathComponent(path)
            guard fm.fileExists(atPath: file.path), !(data.ignoredProgramPaths ?? []).contains(file.standardizedFileURL.path.lowercased()) else { continue }
            guard !data.entries.contains(where: {
                $0.environmentID == environmentID && $0.launchURL.path.caseInsensitiveCompare(file.path) == .orderedSame
            }) else { continue }
            data.entries.append(BridgeEntry(id: UUID(), name: "Factorio", path: file.path,
                environmentID: environmentID, arguments: "", frameLimit: .fps60))
            return true
        }
        return false
    }

    func installedSteam(in environmentID: UUID) -> BridgeEntry? {
        data.entries.first {
            $0.environmentID == environmentID && $0.isSteamClient && fm.fileExists(atPath: $0.url.path)
        }
    }

    @discardableResult
    func chooseReplacement(_ entry: BridgeEntry) -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Select your program file again"
        panel.prompt = "Copy to WinBridge"
        panel.nameFieldStringValue = entry.url.lastPathComponent
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: entry.url.pathExtension)].compactMap { $0 }
        guard panel.runModal() == .OK, let selected = panel.url else { return nil }
        do {
            let copy = try LocalFiles.copyFile(selected, to: root, entryID: entry.id)
            if let i = data.entries.firstIndex(where: { $0.id == entry.id }) {
                data.entries[i].installerSourcePrepared = nil
                data.entries[i].compatibility?.attempted = []
                data.entries[i].path = selected.path
                data.entries[i].managedPath = copy.path
                data.entries[i].minecraftStore = LocalFiles.installerFormat(copy) == .minecraftStore ? true : nil
                data.entries[i].launchArgumentValues = nil
                data.entries[i].workingDirectory = nil
                data.entries[i].discoveredFrom = nil
                save()
            }
            return copy
        } catch {
            message = "Could not copy file. " + error.localizedDescription
            return nil
        }
    }

    func copyProgramFolder(_ entry: BridgeEntry) {
        guard !isEnvironmentBusy(entry.environmentID) else { return }
        let panel = NSOpenPanel()
        panel.title = "Select the program folder"
        panel.message = "In the folder or one of the alpps in the folder (s) \(entry.url.lastPathComponent) file. Copy the entire folder to WinBridge."
        panel.prompt = "Copy Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        guard LocalFiles.canImportFolder(folder, root: root),
              let files = try? LocalFiles.folderLaunchers(in: folder) else {
            message = "Choose the program’s own, read folder."
            return
        }
        let matches = files.filter { $0.lastPathComponent.caseInsensitiveCompare(entry.url.lastPathComponent) == .orderedSame }
        guard matches.count == 1, let file = matches.first else {
            message = "Select a folder where you can use " + entry.url.lastPathComponent + " appears exactly once."
            return
        }
        var source = entry
        source.path = file.path
        importProgramFolder(folder, entry: source)
    }

    private func localLaunchURL(_ entry: BridgeEntry) -> URL? {
        if entry.managedPath != nil, fm.fileExists(atPath: entry.launchURL.path) { return entry.launchURL }
        if entry.managedPath == nil && !LocalFiles.needsLocalCopy(entry.url) {
            return fm.fileExists(atPath: entry.url.path) ? entry.url : chooseReplacement(entry)
        }
        if entry.managedPath == nil {
            do {
                let copy = try LocalFiles.copyFile(entry.url, to: root, entryID: entry.id)
                if let i = data.entries.firstIndex(where: { $0.id == entry.id }) {
                    data.entries[i].managedPath = copy.path
                    save()
                }
                return copy
            } catch {
                return chooseReplacement(entry)
            }
        }
        return chooseReplacement(entry)
    }

    private func prepareEngine(for entry: BridgeEntry, target: BridgeEngine) {
        guard canSave else {
            message = "The environment cannot be updated until the library can be saved."
            return
        }
        guard let standardWine = wine else { return }
        guard steamEngineAvailable else {
            message = "WineCX engine missing or MacOS 26 required."
            return
        }
        let id = entry.environmentID
        let oldPrefix = prefix(id)
        let folder = (target == .steam ? "PrefixSteam-" : "PrefixCX-") + UUID().uuidString
        let destination = environmentFolder(id).appendingPathComponent(folder, isDirectory: true)
        let server = standardWine.deletingLastPathComponent().appendingPathComponent("wineserver")
        let frameworks = Bundle.main.bundleURL.appendingPathComponent("Contents/Frameworks", isDirectory: true)
        let gst = frameworks.appendingPathComponent("GStreamer.framework/Versions/1.0", isDirectory: true)
        let libraries = [standardWine.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("lib/wine/x86_64-unix").path, frameworks.path,
            gst.appendingPathComponent("lib").path].joined(separator: ":")
        var env = ProcessInfo.processInfo.environment
        env["WINEPREFIX"] = oldPrefix.path
        env["DYLD_LIBRARY_PATH"] = libraries
        env["DYLD_FALLBACK_LIBRARY_PATH"] = libraries + ":/usr/lib"
        env["DYLD_FRAMEWORK_PATH"] = frameworks.path
        preparingEnvironments.insert(id)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result: Result<Void, Error> = Result {
                if target == .crossover && !WindowsLaunchers.discover(in: oldPrefix).isEmpty {
                    throw NSError(domain: "WinBridge", code: 3, userInfo: [
                        NSLocalizedDescriptionKey: "This environment already contains an installed program. Add the VS Code installer to a new, separate environment."
                    ])
                }
                if FileManager.default.fileExists(atPath: oldPrefix.path) {
                    let check = Process()
                    let completed = DispatchSemaphore(value: 0)
                    check.executableURL = server
                    check.arguments = ["-w"]
                    check.environment = env
                    check.standardOutput = FileHandle.nullDevice
                    check.standardError = FileHandle.nullDevice
                    check.terminationHandler = { _ in completed.signal() }
                    try check.run()
                    if completed.wait(timeout: .now() + 2) == .timedOut {
                        if check.isRunning { check.terminate() }
                        check.waitUntilExit()
                        throw NSError(domain: "WinBridge", code: 1, userInfo: [
                            NSLocalizedDescriptionKey: "The old Windows environment is still running. Stop it in the card menu and try again."
                        ])
                    }
                    guard check.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
                } else {
                    try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
                    return
                }
                let copy = Process()
                copy.executableURL = URL(fileURLWithPath: "/bin/cp")
                copy.arguments = ["-cR", oldPrefix.path, destination.path]
                copy.standardOutput = FileHandle.nullDevice
                copy.standardError = FileHandle.nullDevice
                try copy.run()
                copy.waitUntilExit()
                guard copy.terminationStatus == 0 else {
                    try? FileManager.default.removeItem(at: destination)
                    throw NSError(domain: "WinBridge", code: 2, userInfo: [
                        NSLocalizedDescriptionKey: "Unable to copy the environment. The original environment remains."
                    ])
                }
            }
            Task { @MainActor in
                guard let self else { return }
                self.preparingEnvironments.remove(id)
                switch result {
                case .failure(let error):
                    self.message = error.localizedDescription
                case .success:
                    guard let index = self.data.environments.firstIndex(where: { $0.id == id }) else { return }
                    self.data.environments[index].engine = target
                    self.data.environments[index].prefixFolder = folder
                    let oldPath = oldPrefix.path + "/"
                    for i in self.data.entries.indices where self.data.entries[i].environmentID == id {
                        if self.data.entries[i].path.hasPrefix(oldPath) {
                            self.data.entries[i].path = destination.path + "/" + String(self.data.entries[i].path.dropFirst(oldPath.count))
                        }
                        if let path = self.data.entries[i].managedPath, path.hasPrefix(oldPath) {
                            self.data.entries[i].managedPath = destination.path + "/" + String(path.dropFirst(oldPath.count))
                        }
                        if let path = self.data.entries[i].workingDirectory, path.hasPrefix(oldPath) {
                            self.data.entries[i].workingDirectory = destination.path + "/" + String(path.dropFirst(oldPath.count))
                        }
                    }
                    self.save()
                    if let updated = self.data.entries.first(where: { $0.id == entry.id }) { self.launch(updated) }
                }
            }
        }
    }
    func prepareCleanRemoval(_ selection: [BridgeEntry]) {
        guard canSave, !selection.isEmpty else { return }
        let selectedIDs = Set(selection.map(\.id))
        let selected = data.entries.filter { selectedIDs.contains($0.id) && !$0.isInstaller }
        let ids = Set(selected.map(\.environmentID))
        guard selected.count == selectedIDs.count, !ids.contains(where: isEnvironmentBusy) else {
            message = "The selected environment is still in use."
            return
        }
        let targets = ids.map { ($0, prefix($0)) }
        preparingEnvironments.formUnion(ids)
        Task { @MainActor [weak self] in
            let scans = await Task.detached(priority: .utility) {
                Dictionary(uniqueKeysWithValues: targets.map { ($0.0, WindowsLaunchers.discover(in: $0.1)) })
            }.value
            guard let self else { return }
            self.preparingEnvironments.subtract(ids)
            guard ids.allSatisfy({ id in self.data.environments.contains(where: { $0.id == id }) }) else { return }
            guard !ids.contains(where: self.isEnvironmentBusy),
                  selected.allSatisfy({ item in self.data.entries.contains(where: { $0.id == item.id }) }) else {
                self.message = "The library changed during. Try again."
                return
            }
            var plan = CleanRemovalPlan()
            for id in ids {
                let members = selected.filter { $0.environmentID == id }
                let managed = members.compactMap { item -> (UUID, URL)? in
                    guard !ApplicationManagement.contains(self.prefix(id), item.url),
                          let folder = ApplicationManagement.ownedProgramDirectory(item, root: self.root) else { return nil }
                    return (item.id, folder)
                }
                if managed.count == members.count {
                    for (entryID, folder) in managed { plan.programs[entryID] = folder }
                    continue
                }
                let folder = self.environmentFolder(id)
                guard members.allSatisfy({ ApplicationManagement.contains(self.prefix(id), $0.launchURL) }),
                      folder.standardizedFileURL.path == folder.resolvingSymlinksInPath().path,
                      self.fm.fileExists(atPath: folder.path),
                      ApplicationManagement.canRemoveEnvironment(id, selected: selected, entries: self.data.entries,
                                                                 launchers: scans[id] ?? []) else {
                    self.message = "A(z) \(self.environmentName(id)) Could not safely separate the environment. Choose a single copy and start its Windows removal."
                    return
                }
                plan.environments[id] = folder
            }
            plan.entries = self.data.entries.filter {
                plan.environments[$0.environmentID] != nil || plan.programs[$0.id] != nil
            }
            self.confirmCleanRemoval(plan)
        }
    }

    private func confirmCleanRemoval(_ plan: CleanRemovalPlan) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Move the selected programs to the Trash?"
        let names = Set(plan.entries.filter { !$0.isInstaller }.map(\.name)).sorted().joined(separator: ", ")
        var details = "Affected apps: " + names + "."
        if !plan.environments.isEmpty {
            details += "\n\nThe full Windows environment, associated installation entries and all files, games, backups, settings and old copies of the environment will be sent to the Trash."
        }
        if !plan.programs.isEmpty {
            details += "\n\nThe program folders created by WinBridge will go to the Trash. Original source files will remain."
        }
        let removedEntryIDs = Set(plan.entries.map(\.id))
        let affectedBackups = data.entries.filter {
            guard !removedEntryIDs.contains($0.id), let backup = $0.compatibility?.backup else { return false }
            return plan.environments[backup.environmentID] != nil
        }
        if !affectedBackups.isEmpty {
            details += "\n\nThese apps will lose the option to restore the previous environment: "
                + affectedBackups.map(\.name).joined(separator: ", ") + "."
        }
        details += "\n\nFirst, close the programs in affected environments."
        alert.informativeText = details
        alert.addButton(withTitle: "Move to Trash").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let ids = Set(plan.entries.map(\.environmentID))
        guard !ids.contains(where: isEnvironmentBusy) else {
            message = "The environment concerned is still in use."
            return
        }
        var checks: [(URL, URL, Bool)] = []
        for id in ids {
            guard let activeWine = wine(for: id) else {
                message = "Environmental status not verified."
                return
            }
            checks.append((prefix(id), activeWine, engine(id) != .standard))
            if plan.environments[id] != nil {
                let folders = (try? fm.contentsOfDirectory(at: environmentFolder(id), includingPropertiesForKeys: nil)) ?? []
                for folder in folders where folder.lastPathComponent.hasPrefix("Prefix")
                    && folder.standardizedFileURL.path != prefix(id).standardizedFileURL.path {
                    guard folder.standardizedFileURL.path == folder.resolvingSymlinksInPath().path else {
                        message = "The route of an old copy of the environment cannot be checked."
                        return
                    }
                    let isCX = folder.lastPathComponent.hasPrefix("PrefixSteam-") || folder.lastPathComponent.hasPrefix("PrefixCX-")
                    let oldWine = isCX
                        ? Bundle.main.resourceURL?.appendingPathComponent("Runtime/SteamWine/bin/wine") : wine
                    guard let oldWine else {
                        message = "The engine of an old copy of the environment is missing."
                        return
                    }
                    checks.append((folder, oldWine, isCX))
                }
            }
        }
        let backups = plan.environments.keys.map {
            root.appendingPathComponent("GraphicsBackups", isDirectory: true).appendingPathComponent($0.uuidString, isDirectory: true)
        }
        let owned = plan.entries.compactMap { ApplicationManagement.ownedProgramDirectory($0, root: root) }
        let entryIDs = Set(plan.entries.map(\.id))
        let logs = data.runs.filter { entryIDs.contains($0.entryID) }.compactMap { run -> (UUID, URL)? in
            let expected = root.appendingPathComponent("Logs").appendingPathComponent(run.id.uuidString + ".log")
            return URL(fileURLWithPath: run.logPath).standardizedFileURL == expected.standardizedFileURL
                ? (run.entryID, expected) : nil
        }
        preparingEnvironments.formUnion(ids)
        Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .userInitiated) { () -> (Set<UUID>, Set<UUID>, [String]) in
                guard checks.allSatisfy({ ApplicationManagement.waitForIdle(prefix: $0.0, wine: $0.1, steam: $0.2) }) else {
                    return ([], [], ["One of the Windows environments is still running. Close it, then try again."])
                }
                let fm = FileManager.default
                var removedEnvironments: Set<UUID> = [], removedPrograms: Set<UUID> = [], errors: [String] = []
                func trash(_ url: URL) -> Bool {
                    guard fm.fileExists(atPath: url.path) else { return true }
                    guard url.standardizedFileURL.path == url.resolvingSymlinksInPath().path else {
                        errors.append(url.lastPathComponent + ": the route referred to cannot be deleted.")
                        return false
                    }
                    do { try fm.trashItem(at: url, resultingItemURL: nil); return true }
                    catch { errors.append(url.lastPathComponent + ": " + error.localizedDescription); return false }
                }
                for (id, folder) in plan.environments {
                    if trash(folder) { removedEnvironments.insert(id) }
                }
                for (id, folder) in plan.programs {
                    if trash(folder) { removedPrograms.insert(id) }
                }
                for entry in plan.entries where removedEnvironments.contains(entry.environmentID) {
                    for folder in owned where folder.lastPathComponent == entry.id.uuidString { _ = trash(folder) }
                }
                if removedEnvironments.count == plan.environments.count {
                    for folder in backups { _ = trash(folder) }
                }
                let removedIDs = Set(plan.entries.filter {
                    removedEnvironments.contains($0.environmentID) || removedPrograms.contains($0.id)
                }.map(\.id))
                for (id, log) in logs where removedIDs.contains(id) { _ = trash(log) }
                return (removedEnvironments, removedPrograms, errors)
            }.value
            guard let self else { return }
            self.preparingEnvironments.subtract(ids)
            let removedIDs = Set(plan.entries.filter {
                result.0.contains($0.environmentID) || result.1.contains($0.id)
            }.map(\.id))
            self.data.entries.removeAll { removedIDs.contains($0.id) }
            self.data.environments.removeAll { result.0.contains($0.id) }
            for i in self.data.entries.indices {
                if let backup = self.data.entries[i].compatibility?.backup, result.0.contains(backup.environmentID) {
                    self.data.entries[i].compatibility?.backup = nil
                }
            }
            self.data.preferredEntryIDs = self.data.preferredEntryIDs?.filter { !removedIDs.contains($0.value) }
            self.data.runs.removeAll { removedIDs.contains($0.entryID) }
            self.save()
            self.message = result.2.isEmpty
                ? "The selected files have been sent to the Trash."
                : "The deletion was partially or completely unsuccessful. " + result.2.joined(separator: "\n")
        }
    }

    func requestWindowsUninstall(_ entry: BridgeEntry) {
        guard !isEnvironmentBusy(entry.environmentID) else { return }
        let target = prefix(entry.environmentID)
        preparingEnvironments.insert(entry.environmentID)
        Task { @MainActor [weak self] in
            let command = await Task.detached(priority: .utility) {
                ApplicationManagement.uninstallCommand(for: entry, prefix: target)
            }.value
            guard let self else { return }
            self.preparingEnvironments.remove(entry.environmentID)
            guard !self.isEnvironmentBusy(entry.environmentID),
                  self.data.entries.contains(where: { $0.id == entry.id }) else { return }
            guard let command else {
                self.message = "The Windows uninstaller could not be found. The entire environment can only be placed in the Trash if no other application is used."
                return
            }
            let alert = NSAlert()
            alert.messageText = "Run the \(entry.name) Windows uninstaller?"
            alert.informativeText = "This app shares its Windows environment with other programs. Its uninstaller determines which settings and saves are kept."
            alert.addButton(withTitle: "Run Uninstaller")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn { self.launch(entry, uninstall: command) }
        }
    }

    private func finishedUninstall(entry: BridgeEntry, runID: UUID, status: Int32) {
        processes.removeValue(forKey: entry.id)
        running.remove(entry.id)
        if let index = data.runs.firstIndex(where: { $0.id == runID }) { data.runs[index].exitCode = status }
        save()
        guard status == 0 else {
            message = "The uninstaller \(status) The entry has been kept."
            return
        }
        Task { @MainActor [weak self] in
            for delay in [UInt64(0), 3, 10, 30] {
                if delay > 0 { try? await Task.sleep(nanoseconds: delay * 1_000_000_000) }
                guard let self, self.data.environments.contains(where: { $0.id == entry.environmentID }) else { return }
                if !self.fm.fileExists(atPath: entry.launchURL.path) {
                    let prefix = self.prefix(entry.environmentID)
                    let removed = self.data.entries.filter {
                        $0.environmentID == entry.environmentID && !$0.isInstaller &&
                            ApplicationManagement.contains(prefix, $0.launchURL) && !self.fm.fileExists(atPath: $0.launchURL.path)
                    }
                    let ids = Set(removed.map(\.id))
                    self.data.entries.removeAll { ids.contains($0.id) }
                    self.data.preferredEntryIDs = self.data.preferredEntryIDs?.filter { !ids.contains($0.value) }
                    self.save()
                    self.scanInstalledApplications(in: entry.environmentID)
                    return
                }
            }
            self?.message = "The removal is closed, but the boot file is still available. Check the program status."
        }
    }

    func remove(_ entry: BridgeEntry) {
        guard !isEnvironmentBusy(entry.environmentID) else {
            message = "In this environment, there is still a starting process."
            return
        }
        if !entry.isInstaller {
            var ignored = Set(data.ignoredProgramPaths ?? [])
            ignored.insert(entry.launchURL.standardizedFileURL.path.lowercased())
            data.ignoredProgramPaths = Array(ignored).sorted()
        }
        data.entries.removeAll { $0.id == entry.id }
        save()
    }
    func openDrive(_ id: UUID) {
        let drive = prefix(id).appendingPathComponent("drive_c", isDirectory: true)
        guard fm.fileExists(atPath: drive.path) else {
            message = "The C: Drive is created at the first start."
            return
        }
        NSWorkspace.shared.open(drive)
    }
    func openLogs() {
        let folder = root.appendingPathComponent("Logs", isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }
    func logTail(_ record: RunRecord) -> String {
        let wine = fileTail(record.logPath)
        if let path = record.installerLogPath, let installer = fileTail(path) {
            return "Installation log\n" + installer + "\n\nWine log\n" + (wine ?? "")
        }
        return wine ?? "Log not found."
    }

    private func fileTail(_ path: String) -> String? {
        guard let file = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? file.close() }
        do {
            let bom = try file.read(upToCount: 2) ?? Data()
            let utf16 = bom == Data([0xff, 0xfe])
            let end = try file.seekToEnd()
            let offset = end > 65536 ? end - 65536 : 0
            try file.seek(toOffset: utf16 ? offset - offset % 2 : offset)
            let bytes = try file.readToEnd() ?? Data()
            return utf16 ? String(data: bytes, encoding: .utf16LittleEndian) : String(decoding: bytes, as: UTF8.self)
        } catch { return nil }
    }

    func canRetryInstaller(_ entry: BridgeEntry) -> Bool {
        if entry.isSteamSetup && installedSteam(in: entry.environmentID) != nil { return false }
        guard entry.isInstaller, let run = data.runs.first(where: { $0.entryID == entry.id }) else { return false }
        return run.exitCode == 255 && run.nsis == true
    }
    func isInstaller(_ entry: BridgeEntry) -> Bool {
        entry.isInstaller
    }

    private func factorioBackups(_ id: UUID) -> URL {
        root.appendingPathComponent("GraphicsBackups", isDirectory: true)
            .appendingPathComponent(id.uuidString, isDirectory: true)
            .appendingPathComponent("Factorio", isDirectory: true)
    }

    func toggleFactorioShaderFix(_ entry: BridgeEntry) {
        guard entry.isFactorio, !isEnvironmentBusy(entry.environmentID),
              let index = data.entries.firstIndex(where: { $0.id == entry.id }) else { return }
        if entry.factorioShaderFixEnabled == false {
            data.entries[index].factorioShaderFixEnabled = true
            save()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Disable the Factorio shader fix?"
        alert.informativeText = "WinBridge will restore the original shader files. The fix will be off on the next launch."
        alert.addButton(withTitle: "Disable and restore")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try FactorioGraphics.restore(executable: entry.launchURL, prefix: prefix(entry.environmentID),
                                         backups: factorioBackups(entry.environmentID))
            data.entries[index].factorioShaderFixEnabled = false
            save()
        } catch {
            message = "Could not restore shader files. " + error.localizedDescription
        }
    }

    // Keep the entire installer source together, including split data files.
    func chooseInstallerSource(_ entry: BridgeEntry, launchAfter: Bool = false) {
        guard !isEnvironmentBusy(entry.environmentID), let local = localLaunchURL(entry) else { return }
        let alert = NSAlert()
        alert.messageText = "Where are the installer’s files?"
        alert.informativeText = "If the installer includes .bin, .cab or other files, select the folder containing all the parts. Otherwise, choose the installer file alone."
        alert.addButton(withTitle: "Choose Folder…")
        alert.addButton(withTitle: "Installer File Only")
        alert.addButton(withTitle: "Cancel")
        let response = alert.runModal()
        var folder: URL?
        if response == .alertFirstButtonReturn {
            let panel = NSOpenPanel()
            panel.title = "Installer Folder"
            panel.message = "A(z) " + local.lastPathComponent + " choose the folder of files and related files."
            panel.prompt = "Use Folder"
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = false
            panel.directoryURL = entry.url.deletingLastPathComponent()
            guard panel.runModal() == .OK, let selected = panel.url else { return }
            guard fm.fileExists(atPath: selected.appendingPathComponent(local.lastPathComponent).path) else {
                message = "Not in the selected folder " + local.lastPathComponent + ". Select the folder containing the installer."
                return
            }
            folder = selected
        } else if response != .alertSecondButtonReturn { return }
        let source = folder?.appendingPathComponent(local.lastPathComponent) ?? local
        let targetPrefix = prefix(entry.environmentID)
        copying.insert(entry.id)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try LocalFiles.stageInstaller(source, folder: folder, prefix: targetPrefix, entryID: entry.id) }
            Task { @MainActor in
                guard let self else { return }
                self.copying.remove(entry.id)
                switch result {
                case .success(let staged):
                    guard let index = self.data.entries.firstIndex(where: { $0.id == entry.id }) else { return }
                    self.data.entries[index].managedPath = staged.path
                    self.data.entries[index].minecraftStore = LocalFiles.installerFormat(staged) == .minecraftStore ? true : nil
                    self.data.entries[index].installerSourcePrepared = true
                    self.save()
                    if launchAfter { self.launch(self.data.entries[index]) }
                case .failure(let error):
                    self.message = "Cannot copy installer’s files. " + error.localizedDescription
                }
            }
        }
    }
    func retryInstaller(_ entry: BridgeEntry) {
        guard !isEnvironmentBusy(entry.environmentID) else { return }
        guard let local = localLaunchURL(entry) else { return }
        guard LocalFiles.installerFormat(local) == .nsis else {
            message = "The selected file is not an NSIS installer."
            return
        }
        let alert = NSAlert()
        alert.messageText = "Install with basic settings?"
        alert.informativeText = "The installer starts without a window. During installation you cannot choose settings."
        alert.addButton(withTitle: "Installation")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { launch(entry, silentInstaller: true) }
    }
    func launch(_ entry: BridgeEntry, silentInstaller: Bool = false, uiFontsPrepared: Bool = false,
                uninstall: WindowsUninstallCommand? = nil) {
        if uninstall == nil && entry.minecraftStore == true {
            page = .library
            libraryKind = .application
            return
        }
        guard let wine = wine(for: entry.environmentID), fm.isExecutableFile(atPath: wine.path) else {
            message = "The Wine engine is not found. Rebuild the application."
            return
        }
        guard !isEnvironmentBusy(entry.environmentID) else {
            message = "In this environment you already run a program or copy. Once finished, restart the card."
            return
        }
        if uninstall == nil && entry.isVSCodeUserSetup && steamEngineAvailable &&
            data.environments.first(where: { $0.id == entry.environmentID })?.engine == nil {
            if !data.entries.contains(where: { $0.environmentID == entry.environmentID && !$0.isInstaller }) {
                prepareEngine(for: entry, target: .crossover)
                return
            }
        }
        if uninstall == nil && entry.isGimp && !uiFontsPrepared && !UIFonts.isPrepared(in: prefix(entry.environmentID)),
           let standardWine = self.wine {
            let id = entry.environmentID
            let target = prefix(id)
            let wineRoot = wine.deletingLastPathComponent().deletingLastPathComponent()
            let frameworks = Bundle.main.bundleURL.appendingPathComponent("Contents/Frameworks", isDirectory: true)
            let gst = frameworks.appendingPathComponent("GStreamer.framework/Versions/1.0", isDirectory: true)
            let paths = [wineRoot.appendingPathComponent("lib/wine/x86_64-unix").path,
                         frameworks.path, gst.appendingPathComponent("lib").path].joined(separator: ":")
            var environment = ProcessInfo.processInfo.environment
            environment["WINEPREFIX"] = target.path
            environment["WINEARCH"] = "win64"
            environment["WINESERVER"] = wine.deletingLastPathComponent().appendingPathComponent("wineserver").path
            environment["WINELOADER"] = wine.path
            environment["WINEDEBUG"] = "-all"
            if engine(id) == .standard {
                environment["DYLD_LIBRARY_PATH"] = paths
                environment["DYLD_FALLBACK_LIBRARY_PATH"] = paths + ":/usr/lib"
                environment["DYLD_FRAMEWORK_PATH"] = frameworks.path
            } else {
                for key in ["DYLD_LIBRARY_PATH", "DYLD_FALLBACK_LIBRARY_PATH", "DYLD_FRAMEWORK_PATH"] {
                    environment.removeValue(forKey: key)
                }
            }
            let fontEnvironment = environment
            preparingEnvironments.insert(id)
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let result = Result {
                    try UIFonts.prepare(prefix: target, wine: wine, standardWine: standardWine, environment: fontEnvironment)
                }
                Task { @MainActor in
                    guard let self else { return }
                    self.preparingEnvironments.remove(id)
                    if case .failure(let error) = result {
                        self.message = "Cannot prepare GIMP font sets. " + error.localizedDescription
                    }
                    self.launch(entry, silentInstaller: silentInstaller, uiFontsPrepared: true)
                }
            }
            return
        }
        if uninstall == nil && entry.isSteamClient && engine(entry.environmentID) == .standard && steamEngineAvailable {
            if #available(macOS 26.0, *) {
                prepareEngine(for: entry, target: .steam)
                return
            }
        }
        if uninstall == nil && entry.isSteamSetup && !silentInstaller {
            if discoverSteam(in: entry.environmentID) { save() }
            if let steam = installedSteam(in: entry.environmentID) {
                launch(steam)
                return
            }
        }
        guard let launchFile = uninstall != nil ? entry.launchURL : localLaunchURL(entry) else { return }
        if uninstall == nil, let updated = data.entries.first(where: { $0.id == entry.id }),
           updated.launchURL != entry.launchURL {
            launch(updated, silentInstaller: silentInstaller, uiFontsPrepared: uiFontsPrepared)
            return
        }
        if uninstall == nil && !silentInstaller && !entry.isSteamSetup && isInstaller(entry) && entry.installerSourcePrepared != true {
            chooseInstallerSource(entry, launchAfter: true)
            return
        }
        let runID = UUID()
        let logs = root.appendingPathComponent("Logs", isDirectory: true)
        let logFile = logs.appendingPathComponent(runID.uuidString + ".log")
        do {
            try fm.createDirectory(at: logs, withIntermediateDirectories: true)
            try fm.createDirectory(at: prefix(entry.environmentID).deletingLastPathComponent(), withIntermediateDirectories: true)
            try LocalFiles.prepareProfile(in: prefix(entry.environmentID))
            if engine(entry.environmentID) != .standard {
                try LocalFiles.prepareProfile(in: prefix(entry.environmentID), username: "crossover")
            }
            if uninstall == nil && entry.isFactorio && entry.factorioShaderFixEnabled != false {
                try FactorioGraphics.prepare(executable: launchFile, prefix: prefix(entry.environmentID),
                                            backups: factorioBackups(entry.environmentID))
            }
            if uninstall == nil && entry.isSteamClient {
                try SteamGraphics.prepare(client: launchFile, backupRoot: root, environmentID: entry.environmentID)
            }
            let plan = try uninstall.map { Compatibility.LaunchPlan(arguments: $0.arguments, installerLog: nil, format: .unknown) }
                ?? Compatibility.launchPlan(entry: entry, file: launchFile, prefix: prefix(entry.environmentID),
                                            runID: runID, engine: engine(entry.environmentID), silent: silentInstaller)
            guard fm.createFile(atPath: logFile.path, contents: nil),
                  let handle = FileHandle(forWritingAtPath: logFile.path) else {
                throw CocoaError(.fileWriteUnknown)
            }
            let process = Process()
            process.executableURL = wine
            process.arguments = plan.arguments
            if let directory = uninstall?.workingDirectory {
                process.currentDirectoryURL = directory
            } else if let directory = entry.workingDirectory, fm.fileExists(atPath: directory) {
                process.currentDirectoryURL = URL(fileURLWithPath: directory, isDirectory: true)
            } else {
                process.currentDirectoryURL = launchFile.deletingLastPathComponent()
            }
            var env = Compatibility.wineEnvironment(wine: wine, prefix: prefix(entry.environmentID),
                                                     engine: engine(entry.environmentID), entry: entry, root: root)
            if entry.isSteamClient {
                let graphicsLogs = logs.appendingPathComponent("Graphics", isDirectory: true)
                try fm.createDirectory(at: graphicsLogs, withIntermediateDirectories: true)
                env["DXVK_LOG_PATH"] = "Z:" + graphicsLogs.path.replacingOccurrences(of: "/", with: "\\")
                env["DXVK_LOG_LEVEL"] = "warn"
            }
            process.environment = env
            process.qualityOfService = entry.frameLimit == .fps30 ? .utility : .userInitiated
            process.standardOutput = handle
            process.standardError = handle
            process.terminationHandler = { [weak self] finished in
                let status = finished.terminationStatus
                Task { @MainActor in
                    if uninstall != nil {
                        self?.finishedUninstall(entry: entry, runID: runID, status: status)
                    } else {
                        self?.finished(entryID: entry.id, runID: runID, status: status, silentInstaller: silentInstaller)
                    }
                }
            }
            do { try process.run() } catch {
                try? handle.close()
                throw error
            }
            try? handle.close()
            processes[entry.id] = process
            running.insert(entry.id)
            data.runs.insert(RunRecord(id: runID, entryID: entry.id, name: uninstall == nil ? entry.name : entry.name + " – removal", started: Date(),
                                       exitCode: nil, logPath: logFile.path, installerLogPath: plan.installerLog?.path,
                                       engine: engine(entry.environmentID), nsis: plan.format == .nsis), at: 0)
            if uninstall == nil, let i = data.entries.firstIndex(where: { $0.id == entry.id }) { data.entries[i].lastLaunch = Date() }
            selectedRun = runID
            save()
        } catch {
            message = "Cannot start. " + error.localizedDescription
        }
    }
    private func finished(entryID: UUID, runID: UUID, status: Int32, silentInstaller: Bool) {
        processes.removeValue(forKey: entryID)
        running.remove(entryID)
        let environmentID = data.entries.first(where: { $0.id == entryID })?.environmentID
        let wasStopped = environmentID.map { requestedStops.contains($0) } ?? false
        if let environmentID, !stoppingEnvironments.contains(environmentID), !hasTrackedProcesses(in: environmentID) {
            requestedStops.remove(environmentID)
        }
        let started = data.runs.first(where: { $0.id == runID })?.started
        if let i = data.runs.firstIndex(where: { $0.id == runID }) { data.runs[i].exitCode = status }
        let entry = data.entries.first(where: { $0.id == entryID })
        if let entry {
            discoverSteam(in: entry.environmentID)
            discoverFactorio(in: entry.environmentID)
            if entry.isInstaller && !wasStopped {
                rescanAfterInstallation(in: entry.environmentID, installerName: entry.url.deletingPathExtension().lastPathComponent)
            }
        }
        let advice = !wasStopped ? recordGuidance(runID, status: status, installer: entry?.isInstaller == true) : nil
        save()
        if !silentInstaller, let entry, let started,
           let target = Compatibility.retryEngine(entry: entry, engine: engine(entry.environmentID),
               status: status, elapsed: Date().timeIntervalSince(started), stopped: wasStopped),
           startCompatibility(for: entry, target: target) {
            return
        }
        if let entry, entry.isSteamSetup, installedSteam(in: entry.environmentID) != nil {
            if status != 0 { message = "The installed specimen of Steam can be found in the library." }
        } else if let advice {
            message = advice
        } else if entry?.isVSCodeUserSetup == true && status != 0 && !wasStopped {
            message = "The VS Code installer \(status) The installation log is located on the Log page."
        } else if status != 0 && !wasStopped && !(entry?.isSteamClient == true && status == 42) {
            message = "The launcher \(status) The details can be found on the Journal page."
        }
    }
    private func recordGuidance(_ id: UUID, status: Int32, installer: Bool) -> String? {
        guard status != 0, let index = data.runs.firstIndex(where: { $0.id == id }) else { return nil }
        let advice = Compatibility.guidance(log: logTail(data.runs[index]), status: status, installer: installer)
        data.runs[index].guidance = advice
        return advice
    }

    private func addInstalledProgram(_ launcher: WindowsLauncher, environmentID: UUID,
                                     frameLimit: FrameLimit, automatic: Bool = false) {
        let file = launcher.executable
        if automatic && (data.ignoredProgramPaths ?? []).contains(where: {
            WindowsLaunchers.sameTarget(URL(fileURLWithPath: $0), file)
        }) { return }
        if let index = data.entries.firstIndex(where: {
            guard $0.environmentID == environmentID, !$0.isInstaller else { return false }
            if WindowsLaunchers.sameTarget($0.launchURL, file) { return true }
            if $0.discoveredFrom != nil, launcher.source == .shortcut,
               WindowsLaunchers.nameKey($0.name) == WindowsLaunchers.nameKey(launcher.name) { return true }
            return $0.discoveredFrom != nil && !fm.fileExists(atPath: $0.launchURL.path)
                && $0.name.caseInsensitiveCompare(launcher.name) == .orderedSame
        }) {
            // Improve a previously discovered folder match when a shortcut appears.
            if automatic, let old = data.entries[index].discoveredFrom,
               launcher.source.rawValue < old.rawValue
                || !fm.fileExists(atPath: data.entries[index].launchURL.path)
                || (launcher.source == .shortcut && old == .shortcut &&
                    (!WindowsLaunchers.sameTarget(data.entries[index].launchURL, file) ||
                     data.entries[index].launchArgumentValues != launcher.arguments ||
                     data.entries[index].workingDirectory != launcher.workingDirectory?.path)) {
                data.entries[index].path = file.path
                data.entries[index].managedPath = nil
                data.entries[index].arguments = launcher.arguments.joined(separator: "\n")
                data.entries[index].launchArgumentValues = launcher.arguments
                data.entries[index].workingDirectory = launcher.workingDirectory?.path
                data.entries[index].discoveredFrom = launcher.source
                save()
            }
            return
        }
        let name = launcher.name.lowercased() == "gimp" ? "GIMP"
            : (launcher.source == .folder && launcher.name == launcher.name.lowercased()
                ? launcher.name.capitalized : launcher.name)
        data.entries.append(BridgeEntry(id: UUID(), name: name, path: file.path,
            environmentID: environmentID, arguments: launcher.arguments.joined(separator: "\n"),
            frameLimit: frameLimit, kind: .application, launchArgumentValues: launcher.arguments,
            workingDirectory: launcher.workingDirectory?.path, discoveredFrom: automatic ? launcher.source : nil))
        data.ignoredProgramPaths?.removeAll { WindowsLaunchers.sameTarget(URL(fileURLWithPath: $0), file) }
        libraryKind = .application
        save()
    }

    func refreshInstalledApplications() {
        guard canSave else { return }
        for environment in data.environments where !environment.isArchived { scanInstalledApplications(in: environment.id) }
    }

    private func scanInstalledApplications(in environmentID: UUID, installerName: String? = nil) {
        guard data.environments.contains(where: { $0.id == environmentID && !$0.isArchived }),
              !scanningEnvironments.contains(environmentID), !preparingEnvironments.contains(environmentID) else { return }
        scanningEnvironments.insert(environmentID)
        let target = prefix(environmentID)
        Task { @MainActor [weak self] in
            let apps = await Task.detached(priority: .utility) {
                WindowsLaunchers.discover(in: target, installerName: installerName)
            }.value
            guard let self else { return }
            defer { self.scanningEnvironments.remove(environmentID) }
            guard !self.preparingEnvironments.contains(environmentID),
                  self.prefix(environmentID).standardizedFileURL == target.standardizedFileURL,
                  self.data.environments.contains(where: { $0.id == environmentID && !$0.isArchived }) else { return }
            let limit = self.data.entries.first(where: { $0.environmentID == environmentID })?.frameLimit ?? .fps60
            for app in apps {
                self.addInstalledProgram(app, environmentID: environmentID, frameLimit: limit, automatic: true)
            }
        }
    }

    // Some installers leave a child process running after their launcher exits.
    private func rescanAfterInstallation(in environmentID: UUID, installerName: String) {
        Task { @MainActor [weak self] in
            for delay in [UInt64(0), 3, 10, 30, 90] {
                if delay > 0 { try? await Task.sleep(nanoseconds: delay * 1_000_000_000) }
                guard let self, self.data.environments.contains(where: { $0.id == environmentID }) else { return }
                self.scanInstalledApplications(in: environmentID, installerName: installerName)
            }
        }
    }

    private func startLauncherMonitoring() {
        monitorTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard !Task.isCancelled, let self else { return }
                self.monitorTick += 1
                self.checkForInstalledChanges(force: self.monitorTick % 9 == 0)
            }
        }
    }

    func checkForInstalledChanges(force: Bool = false) {
        guard canSave, !checkingFingerprints else { return }
        checkingFingerprints = true
        let targets = data.environments.filter { !$0.isArchived }.map { ($0.id, prefix($0.id)) }
        Task { @MainActor [weak self] in
            let fingerprints = await Task.detached(priority: .utility) {
                targets.map { ($0.0, WindowsLaunchers.fingerprint(in: $0.1)) }
            }.value
            guard let self else { return }
            self.checkingFingerprints = false
            for (id, fingerprint) in fingerprints {
                if force || self.launcherFingerprints[id] != fingerprint {
                    self.launcherFingerprints[id] = fingerprint
                    self.scanInstalledApplications(in: id)
                }
            }
        }
    }

    func chooseInstalledProgram(for entry: BridgeEntry) {
        guard !isEnvironmentBusy(entry.environmentID) else { return }
        let target = prefix(entry.environmentID)
        preparingEnvironments.insert(entry.environmentID)
        Task { @MainActor [weak self] in
            let apps = await Task.detached(priority: .userInitiated) {
                WindowsLaunchers.discover(in: target, installerName: entry.url.deletingPathExtension().lastPathComponent)
            }.value
            guard let self else { return }
            self.preparingEnvironments.remove(entry.environmentID)
            let candidates = apps.filter { app in
                !self.data.entries.contains(where: {
                    $0.environmentID == entry.environmentID && !$0.isInstaller &&
                        WindowsLaunchers.sameTarget($0.launchURL, app.executable)
                })
            }
            guard !candidates.isEmpty else {
                self.message = "In this environment there is no further program found."
                return
            }
            let alert = NSAlert()
            alert.messageText = "Add installed program"
            alert.informativeText = "Select the program startup file."
            let picker = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 460, height: 26), pullsDown: false)
            for app in candidates {
                picker.addItem(withTitle: app.name + " — " + app.executable.lastPathComponent)
            }
            alert.accessoryView = picker
            alert.addButton(withTitle: "Add")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn, candidates.indices.contains(picker.indexOfSelectedItem) else { return }
            self.addInstalledProgram(candidates[picker.indexOfSelectedItem], environmentID: entry.environmentID,
                                     frameLimit: entry.frameLimit)
        }
    }
    private func hasTrackedProcesses(in id: UUID) -> Bool {
        data.entries.contains { $0.environmentID == id && processes[$0.id] != nil }
    }
    func stopEnvironment(_ id: UUID) {
        guard !stoppingEnvironments.contains(id), let wine = wine(for: id) else { return }
        let server = wine.deletingLastPathComponent().appendingPathComponent("wineserver")
        let wineRoot = wine.deletingLastPathComponent().deletingLastPathComponent()
        let frameworks = Bundle.main.bundleURL.appendingPathComponent("Contents/Frameworks", isDirectory: true)
        let gstreamer = frameworks.appendingPathComponent("GStreamer.framework/Versions/1.0", isDirectory: true)
        let paths = [wineRoot.appendingPathComponent("lib/wine/x86_64-unix").path,
                     frameworks.path, gstreamer.appendingPathComponent("lib").path].joined(separator: ":")
        var env = ProcessInfo.processInfo.environment
        env["WINEPREFIX"] = prefix(id).path
        env["WINEARCH"] = "win64"
        env["DYLD_LIBRARY_PATH"] = paths
        env["DYLD_FALLBACK_LIBRARY_PATH"] = paths + ":/usr/lib"
        env["DYLD_FRAMEWORK_PATH"] = frameworks.path
        if engine(id) != .standard {
            for key in ["DYLD_LIBRARY_PATH", "DYLD_FALLBACK_LIBRARY_PATH", "DYLD_FRAMEWORK_PATH"] {
                env.removeValue(forKey: key)
            }
        }
        stoppingEnvironments.insert(id)
        requestedStops.insert(id)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let process = Process()
            process.executableURL = server
            process.arguments = ["-k"]
            process.environment = env
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            let status: Int32
            do {
                try process.run()
                process.waitUntilExit()
                status = process.terminationStatus
            } catch {
                status = -1
            }
            Task { @MainActor in
                guard let self else { return }
                self.stoppingEnvironments.remove(id)
                if !self.hasTrackedProcesses(in: id) { self.requestedStops.remove(id) }
                if status != 0 {
                    // A tracked launcher can still exist if its server has already stopped.
                    for entry in self.data.entries where entry.environmentID == id {
                        if let process = self.processes[entry.id], process.isRunning { process.terminate() }
                    }
                    self.message = status == -1
                        ? "The Wine stop didn’t start."
                        : "The Wine server was no longer available. WinBridge stopped the observed launchers."
                }
            }
        }
    }
}

extension BridgeStore {
    private func runtimeWine(_ engine: BridgeEngine) -> URL? {
        if engine == .standard { return wine }
        guard steamEngineAvailable else { return nil }
        return Bundle.main.resourceURL?.appendingPathComponent("Runtime/SteamWine/bin/wine")
    }

    private func startCompatibility(for entry: BridgeEntry, target: BridgeEngine) -> Bool {
        guard canSave, canTryCompatibility(entry), compatibilityContexts[entry.id] == nil,
              !isEnvironmentBusy(entry.environmentID),
              let sourceWine = wine(for: entry.environmentID),
              let targetWine = runtimeWine(target),
              fm.isExecutableFile(atPath: targetWine.path) else { return false }
        let source = prefix(entry.environmentID)
        let trial = CompatibilityTrialRecord(id: UUID(), entryID: entry.id,
            sourceEnvironmentID: entry.environmentID, engine: target, started: Date())
        let destination = environmentFolder(trial.id).appendingPathComponent("Prefix", isDirectory: true)
        let root = self.root
        let sourceEngine = engine(entry.environmentID)
        var state = entry.compatibility ?? CompatibilityState()
        for value in [sourceEngine, target] where !state.attempted.contains(value) {
            state.attempted.append(value)
        }
        state.lastResult = "Testing in progress · " + target.title
        guard let index = data.entries.firstIndex(where: { $0.id == entry.id }) else { return false }
        data.entries[index].compatibility = state
        let original = data.entries[index]
        data.environments.append(BridgeEnvironment(id: trial.id,
            name: environmentName(entry.environmentID) + " · " + target.title,
            engine: target, archived: true))
        data.compatibilityTrials = (data.compatibilityTrials ?? []) + [trial]
        compatibilityContexts[entry.id] = CompatibilityContext(original: original, trial: trial, runID: UUID())
        compatibilityProgress[entry.id] = "Copy isolated environment…"
        preparingEnvironments.insert(entry.environmentID)
        save()

        Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .userInitiated) { () -> Result<BridgeEntry, Error> in
                Result {
                    guard ApplicationManagement.waitForIdle(prefix: source, wine: sourceWine,
                                                             steam: sourceEngine != .standard) else {
                        throw NSError(domain: "WinBridge", code: 2, userInfo: [
                            NSLocalizedDescriptionKey: "The original Windows environment is still running. Stop it and then allow the test again."
                        ])
                    }
                    if FileManager.default.fileExists(atPath: source.path) {
                        try Compatibility.copyDirectory(source, to: destination)
                    }
                    let mapped = try Compatibility.prepareEntry(original, source: source,
                        destination: destination, trialID: trial.id, root: root)
                    try LocalFiles.prepareProfile(in: destination)
                    if target != .standard {
                        try LocalFiles.prepareProfile(in: destination, username: "crossover")
                    }
                    if mapped.isGimp, let standardWine = Bundle.main.resourceURL?
                        .appendingPathComponent("Runtime/wswine.bundle/bin/wine"),
                       !UIFonts.isPrepared(in: destination) {
                        try UIFonts.prepare(prefix: destination, wine: targetWine, standardWine: standardWine,
                            environment: Compatibility.wineEnvironment(wine: targetWine, prefix: destination,
                                engine: target, entry: mapped, root: root))
                    }
                    if mapped.isFactorio && mapped.factorioShaderFixEnabled != false {
                        let backups = root.appendingPathComponent("GraphicsBackups")
                            .appendingPathComponent(trial.id.uuidString).appendingPathComponent("Factorio")
                        try FactorioGraphics.prepare(executable: mapped.launchURL, prefix: destination, backups: backups)
                    }
                    return mapped
                }
            }.value
            guard let self, self.compatibilityContexts[entry.id]?.trial.id == trial.id else { return }
            switch result {
            case .success(let mapped):
                self.runCompatibility(mapped, wine: targetWine, prefix: destination, engine: target)
            case .failure(let error):
                self.endCompatibility(entry.id, reason: error.localizedDescription)
            }
        }
        return true
    }

    private func runCompatibility(_ entry: BridgeEntry, wine: URL, prefix: URL, engine: BridgeEngine) {
        guard var context = compatibilityContexts[entry.id] else { return }
        let runID = context.runID
        let logFile = root.appendingPathComponent("Logs").appendingPathComponent(runID.uuidString + ".log")
        do {
            try fm.createDirectory(at: logFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard fm.createFile(atPath: logFile.path, contents: nil),
                  let handle = FileHandle(forWritingAtPath: logFile.path) else { throw CocoaError(.fileWriteUnknown) }
            let process = Process()
            process.executableURL = wine
            let plan = try Compatibility.launchPlan(entry: entry, file: entry.launchURL, prefix: prefix,
                                                    runID: runID, engine: engine)
            process.arguments = plan.arguments
            process.currentDirectoryURL = entry.workingDirectory.map { URL(fileURLWithPath: $0, isDirectory: true) }
                ?? entry.launchURL.deletingLastPathComponent()
            process.environment = Compatibility.wineEnvironment(wine: wine, prefix: prefix,
                engine: engine, entry: entry, root: root)
            process.standardOutput = handle
            process.standardError = handle
            process.terminationHandler = { [weak self] finished in
                let status = finished.terminationStatus
                Task { @MainActor in
                    self?.compatibilityFinished(entryID: entry.id, runID: runID, process: finished, status: status)
                }
            }
            do { try process.run() } catch {
                try? handle.close()
                throw error
            }
            try? handle.close()
            context.mapped = entry
            context.process = process
            compatibilityContexts[entry.id] = context
            compatibilityProgress[entry.id] = engine.title + " Test in progress"
            data.runs.insert(RunRecord(id: runID, entryID: entry.id,
                name: entry.name + " · " + engine.title + " trial", started: Date(),
                exitCode: nil, logPath: logFile.path, installerLogPath: plan.installerLog?.path,
                engine: engine, nsis: plan.format == .nsis), at: 0)
            selectedRun = runID
            save()
            if !entry.isInstaller {
                let trialID = context.trial.id
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 10_000_000_000)
                    guard let self, self.compatibilityContexts[entry.id]?.trial.id == trialID else { return }
                    self.confirmCompatibility(entry.id)
                }
            }
        } catch {
            endCompatibility(entry.id, reason: error.localizedDescription)
        }
    }

    private func compatibilityFinished(entryID: UUID, runID: UUID, process: Process, status: Int32) {
        if var context = compatibilityContexts[entryID], context.runID == runID {
            guard !context.stopping else { return }
            context.process = nil
            compatibilityContexts[entryID] = context
            if let i = data.runs.firstIndex(where: { $0.id == runID }) { data.runs[i].exitCode = status }
            let advice = recordGuidance(runID, status: status, installer: context.original.isInstaller)
            save()
            if status != 0 {
                endCompatibility(entryID, reason: advice ?? "The trial \(status) exit code.")
            } else {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    self?.confirmCompatibility(entryID)
                }
            }
        } else if processes[entryID] === process {
            finished(entryID: entryID, runID: runID, status: status, silentInstaller: false)
        }
    }

    private func confirmCompatibility(_ entryID: UUID) {
        guard var context = compatibilityContexts[entryID], context.mapped != nil,
              !context.awaitingConfirmation, !context.stopping else { return }
        context.awaitingConfirmation = true
        compatibilityContexts[entryID] = context
        let alert = NSAlert()
        alert.messageText = "Did this work for \(context.original.name)?"
        alert.informativeText = "If the app ran correctly with \(context.trial.engine.title), WinBridge will remember this environment."
        alert.addButton(withTitle: "It Works")
        alert.addButton(withTitle: "Not Working")
        NSApp.requestUserAttention(.informationalRequest)
        let answer: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            Task { @MainActor in
                guard let self, self.compatibilityContexts[entryID]?.trial.id == context.trial.id,
                      self.compatibilityContexts[entryID]?.stopping == false else { return }
                if response == .alertFirstButtonReturn {
                    self.promoteCompatibility(entryID)
                } else {
                    self.endCompatibility(entryID, reason: "The test didn’t work.")
                }
            }
        }
        if let window = NSApp.windows.first(where: { $0.isVisible && !$0.isSheet }) {
            alert.beginSheetModal(for: window, completionHandler: answer)
        } else {
            answer(alert.runModal())
        }
    }

    private func promoteCompatibility(_ entryID: UUID) {
        guard let context = compatibilityContexts[entryID], let mapped = context.mapped,
              let index = data.entries.firstIndex(where: { $0.id == entryID }),
              data.entries[index].environmentID == context.original.environmentID,
              let trialIndex = data.environments.firstIndex(where: { $0.id == context.trial.id }) else { return }
        var updated = mapped
        var state = data.entries[index].compatibility ?? CompatibilityState()
        if state.backup == nil {
            state.backup = CompatibilityBackup(environmentID: context.original.environmentID,
                path: context.original.path, managedPath: context.original.managedPath,
                workingDirectory: context.original.workingDirectory)
        }
        state.lastResult = "Confirmed working · " + context.trial.engine.title
        updated.compatibility = state
        updated.lastLaunch = Date()
        data.entries[index] = updated
        data.environments[trialIndex].archived = false
        if !data.entries.contains(where: { $0.environmentID == context.original.environmentID }),
           let old = data.environments.firstIndex(where: { $0.id == context.original.environmentID }) {
            data.environments[old].archived = true
        }
        data.compatibilityTrials?.removeAll { $0.id == context.trial.id }
        if let process = context.process {
            if process.isRunning {
                processes[entryID] = process
                running.insert(entryID)
            } else if let i = data.runs.firstIndex(where: { $0.id == context.runID }) {
                data.runs[i].exitCode = process.terminationStatus
            }
        }
        compatibilityContexts.removeValue(forKey: entryID)
        compatibilityProgress.removeValue(forKey: entryID)
        preparingEnvironments.remove(context.original.environmentID)
        save()
        if updated.isInstaller {
            rescanAfterInstallation(in: updated.environmentID, installerName: updated.url.deletingPathExtension().lastPathComponent)
        } else {
            scanInstalledApplications(in: updated.environmentID)
        }
        message = "The working \(context.trial.engine.title) I memorized the environment."
    }

    private func endCompatibility(_ entryID: UUID, reason: String) {
        guard var context = compatibilityContexts[entryID], !context.stopping else { return }
        context.stopping = true
        compatibilityContexts[entryID] = context
        compatibilityProgress[entryID] = "End Trial…"
        let trial = context.trial
        let folder = environmentFolder(trial.id)
        let target = prefix(trial.id)
        // Keep the diagnostic tail even after the trial prefix goes to the Trash.
        if let i = data.runs.firstIndex(where: { $0.id == context.runID }),
           let path = data.runs[i].installerLogPath,
           Compatibility.relativePath(URL(fileURLWithPath: path), under: target) != nil,
           let tail = fileTail(path) {
            let saved = root.appendingPathComponent("Logs").appendingPathComponent(context.runID.uuidString + "-installer.log")
            if (try? tail.write(to: saved, atomically: true, encoding: .utf8)) != nil {
                data.runs[i].installerLogPath = saved.path
            }
        }
        let wine = runtimeWine(trial.engine)
        let root = self.root
        Task { @MainActor [weak self] in
            let cleaned = await Task.detached(priority: .utility) {
                Self.cleanTrial(folder: folder, prefix: target, wine: wine, engine: trial.engine, root: root, id: trial.id)
            }.value
            guard let self else { return }
            if cleaned { self.removeTrialMetadata(trial.id) }
            if let i = self.data.entries.firstIndex(where: { $0.id == entryID }) {
                self.data.entries[i].compatibility?.lastResult = reason
            }
            self.compatibilityContexts.removeValue(forKey: entryID)
            self.compatibilityProgress.removeValue(forKey: entryID)
            self.preparingEnvironments.remove(trial.sourceEnvironmentID)
            self.save()
            self.message = reason + " The original environment remains."
                + (cleaned ? "" : " The remaining test can be handled on the Running Environment page.")
        }
    }

    // Only the UUID directory registered as a trial is ever passed here.
    nonisolated private static func cleanTrial(folder: URL, prefix: URL, wine: URL?, engine: BridgeEngine,
                                               root: URL, id: UUID) -> Bool {
        let fm = FileManager.default
        guard folder.standardizedFileURL.path == folder.resolvingSymlinksInPath().path,
              prefix.standardizedFileURL.path == prefix.resolvingSymlinksInPath().path else { return false }
        if fm.fileExists(atPath: prefix.path) {
            guard let wine else { return false }
            let stop = Process()
            stop.executableURL = wine.deletingLastPathComponent().appendingPathComponent("wineserver")
            stop.arguments = ["-k"]
            stop.environment = Compatibility.wineEnvironment(wine: wine, prefix: prefix, engine: engine,
                entry: BridgeEntry(id: id, name: "", path: "", environmentID: id, arguments: "",
                                   frameLimit: .unlimited), root: root)
            stop.standardOutput = FileHandle.nullDevice
            stop.standardError = FileHandle.nullDevice
            do {
                try stop.run()
                let deadline = Date().addingTimeInterval(5)
                while stop.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
                if stop.isRunning { stop.terminate(); return false }
            } catch { return false }
            guard ApplicationManagement.waitForIdle(prefix: prefix, wine: wine, steam: engine != .standard) else { return false }
        }
        do {
            if fm.fileExists(atPath: folder.path) { try fm.trashItem(at: folder, resultingItemURL: nil) }
            let graphics = root.appendingPathComponent("GraphicsBackups").appendingPathComponent(id.uuidString)
            if fm.fileExists(atPath: graphics.path) { try fm.trashItem(at: graphics, resultingItemURL: nil) }
            return true
        } catch { return false }
    }

    private func removeTrialMetadata(_ id: UUID) {
        guard !data.entries.contains(where: { $0.environmentID == id }),
              data.environments.contains(where: { $0.id == id && $0.isArchived }) else { return }
        data.compatibilityTrials?.removeAll { $0.id == id }
        data.environments.removeAll { $0.id == id }
    }

    func cancelCompatibility(_ entry: BridgeEntry) {
        guard let context = compatibilityContexts[entry.id], context.mapped != nil, !context.stopping else { return }
        let alert = NSAlert()
        alert.messageText = "Stop the compatibility test?"
        alert.informativeText = "The programs running in the test environment are shutting down."
        alert.addButton(withTitle: "Stop Trial")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            endCompatibility(entry.id, reason: "You stopped the test.")
        }
    }

    func canCancelCompatibility(_ id: UUID) -> Bool {
        guard let context = compatibilityContexts[id] else { return false }
        return context.mapped != nil && !context.stopping
    }

    func discardCompatibilityTrial(_ trial: CompatibilityTrialRecord) {
        guard data.compatibilityTrials?.contains(where: { $0.id == trial.id }) == true,
              !compatibilityContexts.values.contains(where: { $0.trial.id == trial.id }),
              data.environments.contains(where: { $0.id == trial.id && $0.isArchived }),
              !data.entries.contains(where: { $0.environmentID == trial.id }) else { return }
        let alert = NSAlert()
        alert.messageText = "Delete the remaining trial?"
        alert.informativeText = "The programs that run in the environment of the test will stop and then the trial will go to the Trash."
        alert.addButton(withTitle: "Delete Test")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let folder = environmentFolder(trial.id), target = prefix(trial.id)
        let wine = runtimeWine(trial.engine), root = self.root
        preparingEnvironments.insert(trial.id)
        Task { @MainActor [weak self] in
            let cleaned = await Task.detached(priority: .utility) {
                Self.cleanTrial(folder: folder, prefix: target, wine: wine, engine: trial.engine, root: root, id: trial.id)
            }.value
            guard let self else { return }
            self.preparingEnvironments.remove(trial.id)
            if cleaned { self.removeTrialMetadata(trial.id); self.save() }
            else { self.message = "The test cannot be removed. Check that the engine is available and the test can be stopped." }
        }
    }

    func resetCompatibility(_ entry: BridgeEntry) {
        guard !isEnvironmentBusy(entry.environmentID),
              let i = data.entries.firstIndex(where: { $0.id == entry.id }) else { return }
        data.entries[i].compatibility?.attempted = []
        data.entries[i].compatibility?.lastResult = nil
        save()
        message = "The compatibility test is re-approved for the next failed start."
    }

    func canTryCompatibility(_ entry: BridgeEntry) -> Bool {
        guard entry.minecraftStore != true, !entry.isSteamSetup, !entry.isSteamClient, !entry.isVSCodeUserSetup,
              Compatibility.relativePath(entry.launchURL, under: prefix(entry.environmentID)) != nil ||
                ApplicationManagement.ownedProgramDirectory(entry, root: root) != nil,
              Compatibility.canReuseArguments(entry.launchArguments), entry.compatibility?.backup == nil,
              let target = Compatibility.alternative(for: engine(entry.environmentID)),
              let executable = runtimeWine(target) else { return false }
        return fm.isExecutableFile(atPath: executable.path)
    }

    func tryCompatibility(_ entry: BridgeEntry) {
        guard canTryCompatibility(entry), !isEnvironmentBusy(entry.environmentID),
              let target = Compatibility.alternative(for: engine(entry.environmentID)),
              let i = data.entries.firstIndex(where: { $0.id == entry.id }) else { return }
        let alert = NSAlert()
        alert.messageText = "Try the \(target.title) engine?"
        alert.informativeText = "WinBridge makes a separate copy of the original Windows environment."
        alert.addButton(withTitle: "Start Trial")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        data.entries[i].compatibility?.attempted = []
        if !startCompatibility(for: data.entries[i], target: target) {
            message = "The compatibility test cannot be started."
        }
    }

    func showCompatibilityHistory(_ entry: BridgeEntry) {
        let alert = NSAlert()
        alert.messageText = "Compatibility · " + entry.name
        let state = data.entries.first(where: { $0.id == entry.id })?.compatibility
        let engines = state?.attempted.map(\.title).joined(separator: ", ") ?? ""
        alert.informativeText = (state?.lastResult ?? "There was no recorded test.")
            + (engines.isEmpty ? "" : "\n\nAffected engines: " + engines)
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    func restoreCompatibility(_ entry: BridgeEntry) {
        guard let backup = entry.compatibility?.backup, !isEnvironmentBusy(entry.environmentID),
              !isEnvironmentBusy(backup.environmentID),
              let old = data.environments.firstIndex(where: { $0.id == backup.environmentID }),
              fm.fileExists(atPath: prefix(backup.environmentID).path) else {
            message = "The previous environment is not available or one of the environments is still running."
            return
        }
        let alert = NSAlert()
        alert.messageText = "Restore the previous environment?"
        alert.informativeText = "The program starts again from the original environment."
        alert.addButton(withTitle: "Restore")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn,
              let i = data.entries.firstIndex(where: { $0.id == entry.id }) else { return }
        let currentID = data.entries[i].environmentID
        data.entries[i].environmentID = backup.environmentID
        data.entries[i].path = backup.path
        data.entries[i].managedPath = backup.managedPath
        data.entries[i].workingDirectory = backup.workingDirectory
        data.entries[i].compatibility = CompatibilityState(attempted: data.entries[i].compatibility?.attempted ?? [],
            lastResult: "Previous environment restored.", backup: nil)
        data.environments[old].archived = false
        if !data.entries.contains(where: { $0.environmentID == currentID }),
           let current = data.environments.firstIndex(where: { $0.id == currentID }) {
            data.environments[current].archived = true
        }
        save()
        scanInstalledApplications(in: backup.environmentID)
    }
}

extension BridgeStore {
    func discardArchivedEnvironment(_ environment: BridgeEnvironment) {
        let id = environment.id
        guard data.environments.contains(where: { $0.id == id && $0.isArchived }),
              !(data.compatibilityTrials ?? []).contains(where: { $0.id == id || $0.sourceEnvironmentID == id }),
              !data.entries.contains(where: { $0.environmentID == id }),
              !isEnvironmentBusy(id) else { return }
        let references = data.entries.filter { $0.compatibility?.backup?.environmentID == id }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Move the previous environment to the Trash?"
        alert.informativeText = "This will move all files, game saves and settings in the previous environment to the Trash."
            + (references.isEmpty ? "" : " The possibility of reintroduction in the following programmes will be eliminated: "
                + references.map(\.name).joined(separator: ", ") + ".")
        alert.addButton(withTitle: "Move to Trash").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let folder = environmentFolder(id), activeWine = wine(for: id), activeEngine = engine(id)
        let resources = Bundle.main.resourceURL
        let graphics = root.appendingPathComponent("GraphicsBackups").appendingPathComponent(id.uuidString)
        preparingEnvironments.insert(id)
        Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .userInitiated) { () -> Result<Void, Error> in
                Result {
                    let fm = FileManager.default
                    guard folder.standardizedFileURL.path == folder.resolvingSymlinksInPath().path else {
                        throw CocoaError(.fileWriteNoPermission)
                    }
                    if fm.fileExists(atPath: folder.path) {
                        let children = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                        for child in children where child.lastPathComponent.hasPrefix("Prefix") {
                            guard child.standardizedFileURL.path == child.resolvingSymlinksInPath().path else {
                                throw CocoaError(.fileWriteNoPermission)
                            }
                            let name = child.lastPathComponent
                            let cx = name.hasPrefix("PrefixCX-") || name.hasPrefix("PrefixSteam-")
                                || (name == "Prefix" && activeEngine != .standard)
                            let executable = cx ? resources?.appendingPathComponent("Runtime/SteamWine/bin/wine") : activeWine
                            guard let executable, ApplicationManagement.waitForIdle(prefix: child, wine: executable, steam: cx) else {
                                throw NSError(domain: "WinBridge", code: 3, userInfo: [
                                    NSLocalizedDescriptionKey: "The previous environment is still running. Close it and try again."
                                ])
                            }
                        }
                        try fm.trashItem(at: folder, resultingItemURL: nil)
                    }
                    if fm.fileExists(atPath: graphics.path) { try fm.trashItem(at: graphics, resultingItemURL: nil) }
                }
            }.value
            guard let self else { return }
            self.preparingEnvironments.remove(id)
            switch result {
            case .success:
                self.data.environments.removeAll { $0.id == id }
                for i in self.data.entries.indices where self.data.entries[i].compatibility?.backup?.environmentID == id {
                    self.data.entries[i].compatibility?.backup = nil
                }
                self.save()
            case .failure(let error):
                self.message = "Unable to remove previous environment. " + error.localizedDescription
            }
        }
    }
}
