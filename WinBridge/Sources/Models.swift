import Foundation

enum FrameLimit: Int, Codable, CaseIterable, Identifiable {
    case fps30 = 30, fps60 = 60, fps120 = 120, unlimited = 0
    var id: Int { rawValue }
    var title: String { self == .unlimited ? "Unlimited" : "\(rawValue) FPS" }
    var detail: String {
        switch self {
        case .fps30: return "Low Power"
        case .fps60: return "Balanced"
        case .fps120: return "Fast"
        case .unlimited: return "Controlled by the game"
        }
    }
}

struct BridgeEnvironment: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var engine: BridgeEngine? = nil
    var prefixFolder: String? = nil
    var archived: Bool? = nil

    var isArchived: Bool { archived == true }
}

enum BridgeEngine: String, Codable {
    case standard
    case steam
    case crossover

    var title: String {
        switch self {
        case .standard: return "Wine"
        case .steam: return "Steam environment"
        case .crossover: return "WineCX"
        }
    }
}

struct CompatibilityBackup: Codable, Equatable {
    var environmentID: UUID
    var path: String
    var managedPath: String?
    var workingDirectory: String?
}

struct CompatibilityState: Codable, Equatable {
    var attempted: [BridgeEngine] = []
    var lastResult: String? = nil
    var backup: CompatibilityBackup? = nil
}

struct CompatibilityTrialRecord: Identifiable, Codable {
    var id: UUID
    var entryID: UUID
    var sourceEnvironmentID: UUID
    var engine: BridgeEngine
    var started: Date
}

enum BridgeEntryKind: String, Codable, CaseIterable, Identifiable {
    case application
    case installer

    var id: String { rawValue }
    var title: String { self == .application ? "Applications" : "Installers" }
}

enum LauncherSource: Int, Codable {
    case shortcut, installedRecord, folder
}

struct BridgeEntry: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var path: String
    var environmentID: UUID
    var arguments: String
    var frameLimit: FrameLimit
    var lastLaunch: Date?
    var managedPath: String? = nil
    var muteAudio: Bool? = nil
    var installerSourcePrepared: Bool? = nil
    var factorioShaderFixEnabled: Bool? = nil
    var kind: BridgeEntryKind? = nil
    var launchArgumentValues: [String]? = nil
    var workingDirectory: String? = nil
    var discoveredFrom: LauncherSource? = nil
    var compatibility: CompatibilityState? = nil
    var minecraftStore: Bool? = nil

    var url: URL { URL(fileURLWithPath: path) }
    var launchURL: URL { managedPath.map { URL(fileURLWithPath: $0) } ?? url }
    var isMSI: Bool { url.pathExtension.lowercased() == "msi" }
    var isSteamSetup: Bool { url.lastPathComponent.lowercased() == "steamsetup.exe" }
    var isVSCodeUserSetup: Bool {
        isInstaller && url.deletingPathExtension().lastPathComponent.lowercased().hasPrefix("vscodeusersetup")
    }
    var isSteamClient: Bool {
        url.lastPathComponent.lowercased() == "steam.exe"
            && url.deletingLastPathComponent().lastPathComponent.lowercased() == "steam"
    }
    var isFactorio: Bool { url.lastPathComponent.lowercased() == "factorio.exe" }
    var isGimp: Bool {
        let name = url.lastPathComponent.lowercased()
        return name == "gimp.exe" || (name.hasPrefix("gimp-") && name.hasSuffix(".exe")
            && name.dropFirst(5).dropLast(4).allSatisfy { $0.isNumber || $0 == "." })
    }
    var launchArguments: [String] {
        if let launchArgumentValues { return launchArgumentValues }
        return arguments.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
    var isInstaller: Bool {
        if let kind { return kind == .installer }
        let name = url.deletingPathExtension().lastPathComponent.lowercased()
        return isMSI || name.contains("setup") || name.contains("install")
    }
}

struct RunRecord: Identifiable, Codable {
    var id: UUID
    var entryID: UUID
    var name: String
    var started: Date
    var exitCode: Int32?
    var logPath: String
    var installerLogPath: String? = nil
    var engine: BridgeEngine? = nil
    var guidance: String? = nil
    var nsis: Bool? = nil
}

struct BridgeData: Codable {
    var entries: [BridgeEntry] = []
    var environments: [BridgeEnvironment] = []
    var runs: [RunRecord] = []
    var ignoredProgramPaths: [String]? = nil
    var preferredEntryIDs: [String: UUID]? = nil
    var compatibilityTrials: [CompatibilityTrialRecord]? = nil
}

struct ApplicationGroup: Identifiable {
    let id: String
    var entries: [BridgeEntry]
    var primary: BridgeEntry { entries[0] }
}

enum ApplicationLibrary {
    // Inkview is distributed alongside Inkscape in the same bin directory.
    static func isInkscapeCompanion(_ child: URL, of parent: URL) -> Bool {
        child.lastPathComponent.lowercased() == "inkview.exe" &&
            parent.lastPathComponent.lowercased() == "inkscape.exe" &&
            child.deletingLastPathComponent().standardizedFileURL.path.lowercased() ==
                parent.deletingLastPathComponent().standardizedFileURL.path.lowercased()
    }

    static func companionOwner(_ entry: BridgeEntry, in entries: [BridgeEntry]) -> BridgeEntry? {
        guard !entry.isInstaller else { return nil }
        return entries.first {
            !$0.isInstaller && $0.environmentID == entry.environmentID &&
                isInkscapeCompanion(entry.launchURL, of: $0.launchURL)
        }
    }

    static func nameKey(_ name: String) -> String {
        name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"[\s_-]+v?\d+(?:\.\d+)*$"#, with: "", options: .regularExpression)
    }

    static func key(_ entry: BridgeEntry) -> String {
        entry.isSteamClient ? "steam" : nameKey(entry.name)
    }

    static func groups(_ entries: [BridgeEntry], environments: [BridgeEnvironment],
                       preferred: [String: UUID], exists: (BridgeEntry) -> Bool) -> [ApplicationGroup] {
        let applications = entries.filter { !$0.isInstaller && companionOwner($0, in: entries) == nil }
        let availability = Dictionary(uniqueKeysWithValues: applications.map { ($0.id, exists($0)) })
        let keys = applications.map(key).reduce(into: [String]()) { result, key in
            if !result.contains(key) { result.append(key) }
        }
        let engines = Dictionary(uniqueKeysWithValues: environments.map { ($0.id, $0.engine ?? .standard) })
        return keys.map { key in
            let members = applications.filter { self.key($0) == key }
            let ordered = members.enumerated().sorted { a, b in
                let x = a.element, y = b.element
                if availability[x.id] != availability[y.id] { return availability[x.id] == true }
                if (preferred[key] == x.id) != (preferred[key] == y.id) { return preferred[key] == x.id }
                if key == "steam", (engines[x.environmentID] == .steam) != (engines[y.environmentID] == .steam) {
                    return engines[x.environmentID] == .steam
                }
                if x.lastLaunch != y.lastLaunch { return (x.lastLaunch ?? .distantPast) > (y.lastLaunch ?? .distantPast) }
                return a.offset < b.offset
            }.map(\.element)
            return ApplicationGroup(id: key, entries: ordered)
        }
    }
}

struct EditorRequest: Identifiable {
    let id = UUID()
    var entry: BridgeEntry?
    var file: URL
    var environmentID: UUID?
    var programFolder: URL? = nil
}

enum BridgePage: String, CaseIterable, Identifiable {
    case library = "Library"
    case runtime = "Runtime"
    case logs = "Log"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .library: return "square.grid.2x2"
        case .runtime: return "cpu"
        case .logs: return "text.alignleft"
        }
    }
}
