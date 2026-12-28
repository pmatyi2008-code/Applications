import SwiftUI
import AppKit
import ApplicationServices

class Model:ObservableObject {
    @Published var visible:Bool?
    @Published var switching = false
    private var revision = 0
    private let prefs = DispatchQueue(label:"hu.local.rejtek.preferences")
    private var staleValue: Bool?
    private func validated(_ state:Bool?) -> Bool? {
        guard let state else { return nil }
        if state == staleValue { return nil }
        staleValue = nil
        return state
    }
    func syncVisibility() {
        guard !switching else { return }
        revision += 1
        let now = revision
        prefs.async {
            let state = self.readVisibility()
            DispatchQueue.main.async {
                guard self.revision == now else { return }
                let confirmed = self.validated(state)
                if self.visible != confirmed { self.visible = confirmed }
            }
        }
    }
    @Published var root = FileManager.default.homeDirectoryForCurrentUser
    @Published var query = ""
    @Published var hiddenOnly = true
    @Published var recursive = false
    @Published var hits = [Hit]()
    @Published var busy = false
    @Published var errors = 0
    @Published var volumes = [URL]()
    @Published var usage = 0.0
    @Published var capacity = ""
    @Published var note = ""
    private var job:Progress?
    private var generation = 0
    func refresh() {
        if needsAccess && hasAccess() { needsAccess = false; note = "" }
        syncVisibility()
        let url = root
        DispatchQueue.global(qos:.utility).async {
            let disks = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys:nil,options:.skipHiddenVolumes) ?? []
            let v = try? url.resourceValues(forKeys:[.volumeTotalCapacityKey,.volumeAvailableCapacityKey])
            DispatchQueue.main.async {
                guard self.root == url else { return }
                self.volumes = disks
                if let total = v?.volumeTotalCapacity, let available = v?.volumeAvailableCapacity, total > 0 {
                    self.usage = min(1,max(0,1-Double(available)/Double(total)))
                    self.capacity = ByteCountFormatter.string(fromByteCount:Int64(available),countStyle:.file) + " free"
                } else { self.usage = 0; self.capacity = "Unavailable" }
            }
        }
    }
    @Published var needsAccess = false
    var hasAccess: () -> Bool = { FinderShortcut.access(prompt:false) }
    var promptAccess: () -> Void = { _ = FinderShortcut.access(prompt:true) }
    var openAccess: () -> Void = {
        if #available(macOS 27.3, *) {
            _ = FinderShortcut.access(prompt:true)
        } else if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
    private var requested = false
    private var requestID = 0
    func requestAccess(resume: (() -> Void)? = nil) {
        requestID += 1
        let token = requestID
        if hasAccess() {
            needsAccess = false
            note = ""
            resume?()
            return
        }
        needsAccess = true
        note = "Allow Finder control to continue."
        if !requested {
            requested = true
            promptAccess()
        } else {
            openAccess()
        }
        pollAccess(token, 180, resume)
    }
    private func pollAccess(_ token:Int, _ remaining:Int, _ resume:(() -> Void)?) {
        guard remaining > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.5) { [weak self] in
            guard let self, self.requestID == token else { return }
            if self.hasAccess() {
                self.needsAccess = false
                self.note = ""
                resume?()
            } else {
                self.pollAccess(token,remaining-1,resume)
            }
        }
    }
    var readVisibility: () -> Bool? = { Visibility.read() }
    var sendShortcut: () -> ShortcutResult = FinderShortcut.send
    func toggle(_ newValue:Bool?, retry:Bool = true) {
        guard !switching else { return }
        requestID += 1
        revision += 1
        switching = true
        needsAccess = false
        note = "Checking…"
        let read = readVisibility
        prefs.async {
            let raw = read()
            DispatchQueue.main.async {
                let current = self.validated(raw)
                self.visible = current
                guard newValue == nil || current != newValue else { self.finish(current); return }
                switch self.sendShortcut() {
                case .access:
                    self.needsAccess = true
                    self.finish(current, "Allow Finder control.")
                    if retry {
                        self.requestAccess { [weak owner = self] in owner?.toggle(newValue,retry:false) }
                    }
                case .unavailable:
                    self.finish(current,"Open Finder and try again.")
                case .sent:
                    self.note = "Switching…"
                    self.verify(newValue ?? current.map { !$0 }, attempts:10)
                }
            }
        }
    }
    private func verify(_ expected:Bool?, attempts:Int) {
        let read = readVisibility
        prefs.asyncAfter(deadline:.now()+0.2) {
            let state = read()
            DispatchQueue.main.async {
                if expected == nil || state == expected { self.finish(self.validated(state)) }
                else if attempts > 1 { self.verify(expected,attempts:attempts-1) }
                else {
                    self.staleValue = expected.map { !$0 }
                    self.finish(nil,"Finder did not confirm the change.")
                }
            }
        }
    }
    private func finish(_ state:Bool?, _ message:String = "") {
        visible = state
        switching = false
        note = message
    }
    func stop() { pending?.cancel(); pending = nil; generation += 1; job?.cancel(); job = nil; busy = false }
    private var pending:DispatchWorkItem?
    func schedule() {
        stop()
        hits = []
        errors = 0
        busy = true
        let next = DispatchWorkItem { [weak self] in self?.search() }
        pending = next
        DispatchQueue.main.asyncAfter(deadline:.now()+0.35,execute:next)
    }
    func search() {
        stop()
        hits = []; errors = 0; busy = true
        let token = generation, path = root, term = query, deep = recursive, only = hiddenOnly
        let task = Progress(totalUnitCount:1)
        job = task
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let slots = DispatchSemaphore(value:2)
            scan(path,term,deep,only,cancelled:{ task.isCancelled }) { list,n in
                slots.wait()
                DispatchQueue.main.async { [weak self] in
                    defer { slots.signal() }
                    guard let self, self.generation == token else { return }
                    self.hits.append(contentsOf:list); self.errors = n
                }
            }
            DispatchQueue.main.async { [weak self] in
                if self?.generation == token { self?.busy = false }
            }
        }

    }
}

enum ShortcutResult { case access, unavailable, sent }
enum FinderShortcut {
    static func access(prompt:Bool) -> Bool {
        var options:[String:Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:prompt]
        if #available(macOS 27.3, *) {
            options[kAXTrustedCheckOptionTargetBundleIdentifier as String] = "com.apple.finder"
        }
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }
    static func send() -> ShortcutResult {
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.finder")
            .first(where:{ !$0.isTerminated && $0.isFinishedLaunching && $0.processIdentifier > 0 }) else { return .unavailable }
        guard access(prompt:false) else { return .access }
        guard let source = CGEventSource(stateID:.privateState),
              let down = CGEvent(keyboardEventSource:source,virtualKey:47,keyDown:true),
              let up = CGEvent(keyboardEventSource:source,virtualKey:47,keyDown:false) else { return .unavailable }
        let pid = finder.processIdentifier
        NSApp.activate(ignoringOtherApps:true)
        guard !finder.isTerminated, finder.activate(options:[]) else { return .unavailable }
        // Only the Finder process receives Command-Shift-period.
        down.flags = [.maskCommand,.maskShift]
        up.flags = down.flags
        down.postToPid(pid)
        up.postToPid(pid)
        return .sent
    }
}
