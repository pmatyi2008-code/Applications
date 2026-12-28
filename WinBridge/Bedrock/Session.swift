import Foundation
import Combine

enum BedrockAction {
    case check, play, update, signOut

    var options: [String] {
        switch self {
        case .check: return ["--status"]
        case .play: return []
        case .update: return ["--update-game"]
        case .signOut: return ["--sign-out"]
        }
    }
}

struct BedrockStatus: Decodable {
    let state: String
    let title: String
    let detail: String
    let progress: Double?

    init(_ state: String, _ title: String = "", _ detail: String = "", _ progress: Double? = nil) {
        self.state = state
        self.title = title
        self.detail = detail
        self.progress = progress
    }

    var heading: String {
        if title == "Signed out" { return "Signed out" }
        if title == "Minecraft is up to date" { return "The game is up to date" }
        switch state {
        case "ready": return "Ready to play"
        case "new": return "First launch"
        case "update": return "Continue setup"
        case "playing": return "The game runs in a separate window"
        case "error": return "Launch failed"
        case "cancelled": return "Cancelled"
        case "stopping": return "Cancelling…"
        case "checking": return "Checking files…"
        default:
            return [
                "Signing you in": "Microsoft sign-in",
                "Sign in to Microsoft": "Sign in to your Microsoft account",
                "Checking your Minecraft purchase": "Checking your game license",
                "Checking download": "Verifying download",
                "Downloading Minecraft": "Downloading Minecraft",
                "Verifying Minecraft": "Check downloaded files",
                "Unpacking Minecraft": "Extracting files",
                "Setting up Minecraft": "Preparation of Windows components",
                "Finishing setup": "Setting up the game profile",
                "Updating Minecraft": "Downloading update",
                "Keeping a backup": "Creating backup",
                "Finishing update": "Finishing update",
                "Signing out": "Sign Out…"
            ][title] ?? "Getting ready…"
        }
    }

    var explanation: String {
        switch state {
        case "new":
            return "Sign in with the Microsoft account that owns Minecraft for Windows. To download this game you need at least 8 GB of free space."
        case "ready": return "The launcher checks your Microsoft license and then opens the game."
        case "playing": return "Leave the launcher open until the game is over. The first start may take a few minutes."
        case "update": return "The launcher will complete the previous operation."
        case "cancelled": return "You can try again. An interrupted download may restart from the beginning."
        case "error":
            let t = detail.lowercased()
            if t.contains("license") { return "Microsoft has not verified the game license. Check Store region and account." }
            if t.contains("rosetta") { return "To run the Windows version, Rosetta is required." }
            if t.contains("8 gb") { return "Free at least 8 GB of disk space before installing." }
            if t.contains("sign-in") || t.contains("keychain") { return "The login is not complete. Check the Internet connection and try again." }
            if t.contains("already running") { return "Another launch is underway. Return to that window." }
            if t.contains("incomplete") { return "The game files are incomplete. Choose the menu to update the Game." }
            if t.contains("download") { return "Download or check failed. Check the connection and free space." }
            if t.contains("missing") || t.contains("worker") { return "A component of the launcher is not available. Check if you have opened the entire application package." }
            return "Try again. If the error is repeated, you can open the log folder in the menu."
        default:
            if title == "Sign in to Microsoft" || title == "Signing you in" {
                return "Follow the steps of the Microsoft window that opens itself. After first login, download will start automatically."
            }
            if title == "Downloading Minecraft", detail.range(of: #"^\d+\.\d GiB of \d+\.\d GiB$"#, options: .regularExpression) != nil {
                return detail.replacingOccurrences(of: " of ", with: " / ")
            }
            return "Keep this window open until the operation is complete."
        }
    }
}

@MainActor
final class BedrockSession: ObservableObject {
    @Published private(set) var status = BedrockStatus("checking")
    @Published private(set) var active = false
    @Published private(set) var action: BedrockAction = .check
    private var worker: Process?
    private var stopRequested = false
    static let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/WinBridge/Bedrock")
    static let logs = home.appendingPathComponent("logs/standalone")

    static func validMarket(_ code: String) -> Bool {
        code.utf8.count == 2 && code.utf8.allSatisfy { (65...90).contains($0) }
    }

    var mainTitle: String {
        switch status.state {
        case "new": return "Sign In and Download"
        case "ready": return "Play"
        case "error": return "Try Again"
        default: return "Continue"
        }
    }

    var canStop: Bool {
        active && action != .check && action != .signOut && !stopRequested && status.state != "playing"
    }

    func stop() {
        guard canStop, let worker, worker.isRunning else { return }
        stopRequested = true
        status = BedrockStatus("stopping")
        worker.terminate()
    }

    func start(_ request: BedrockAction, country: String) {
        guard !active, Self.validMarket(country), let resources = Bundle.main.resourceURL else { return }
        let script = resources.appendingPathComponent("worker.py")
        guard FileManager.default.fileExists(atPath: script.path),
              FileManager.default.isExecutableFile(atPath: resources.appendingPathComponent("standalone_helper").path) else {
            status = BedrockStatus("error", "", "worker missing")
            return
        }
        let job = Process()
        let pipe = Pipe()
        job.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        job.currentDirectoryURL = resources
        job.arguments = ["-I", "-B", "-u", script.path, "--market", country] + request.options
        var env = ProcessInfo.processInfo.environment.filter { key, _ in
            !["PYTHON", "WINE", "DYLD_", "BEDROCK_", "XODUS_", "CX_"].contains(where: key.hasPrefix)
        }
        env["BEDROCK_BUNDLE"] = resources.path
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        job.environment = env
        job.standardOutput = pipe
        job.standardInput = FileHandle.nullDevice
        job.standardError = FileHandle.nullDevice
        action = request
        stopRequested = false
        status = BedrockStatus("checking")
        do { try job.run() } catch {
            status = BedrockStatus("error", "", "worker")
            return
        }
        active = true
        worker = job
        Task { [weak self] in
            do {
                for try await line in pipe.fileHandleForReading.bytes.lines {
                    guard let self, self.worker === job else { return }
                    if !self.stopRequested, line.utf8.count < 8192,
                       let event = try? JSONDecoder().decode(BedrockStatus.self, from: Data(line.utf8)) {
                        self.status = event
                    }
                }
            } catch {
                if job.isRunning { job.terminate() }
            }
            try? pipe.fileHandleForReading.close()
            let success = await Task.detached {
                job.waitUntilExit()
                return job.terminationReason == .exit && job.terminationStatus == 0
            }.value
            guard let self, self.worker === job else { return }
            if self.stopRequested {
                self.status = BedrockStatus("cancelled")
            } else if self.status.state != "error" && (!success || !["ready","new","update","cancelled"].contains(self.status.state)) {
                self.status = BedrockStatus("error", "", self.status.state == "checking" ? "worker" : "failed")
            }
            self.worker = nil
            self.active = false
        }
    }
}
