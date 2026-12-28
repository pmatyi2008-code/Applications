import Combine
import SwiftUI
import AppKit
struct Location:View {
    @ObservedObject var m:Model
    var beforePicker: ()->Void = {}
    var afterPicker: ()->Void = {}
    let changed:()->Void
    func select(_ url:URL) { m.root = url; m.refresh(); changed() }
    var body:some View {
        Menu {
            Button("Home Folder") { select(FileManager.default.homeDirectoryForCurrentUser) }
            Button("This Mac (/)") { select(URL(fileURLWithPath:"/")) }
            ForEach(m.volumes,id:\.self) { url in
                if url.path != "/" { Button(url.lastPathComponent) { select(url) } }
            }
            Divider()
            Button("Choose Folder…") {
                beforePicker()
                let p = NSOpenPanel()
                p.canChooseFiles = false; p.canChooseDirectories = true; p.showsHiddenFiles = true
                p.prompt = "Choose"; p.directoryURL = m.root
                defer { afterPicker() }
                if p.runModal() == .OK, let url = p.url { select(url) }
            }
        } label: {
            Label(FileManager.default.displayName(atPath:m.root.path),systemImage:"internaldrive").lineLimit(1)
        }.help(m.root.path)
    }
}
struct SearchBox:View {
    @ObservedObject var m:Model
    var submit:()->Void
    var body:some View {
        HStack(spacing:6) {
            Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
            TextField("Search…",text:$m.query).textFieldStyle(.plain).onSubmit(submit)
            if !m.query.isEmpty {
                Button { m.query = "" } label:{ Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain)
            }
        }.padding(7).background(Color.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:8))
    }
}
struct Panel:View {
    @ObservedObject var m:Model
    let show:()->Void
    let restore:()->Void
    let close:()->Void
    var body:some View {
        VStack(spacing:14) {
            HStack {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:30,height:30)
                Text("Rejtek").font(.system(size:18,weight:.semibold))
                Text("1.3.1").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Toggle("Hidden items only",isOn:$m.hiddenOnly)
                    Toggle("Include subfolders",isOn:$m.recursive)
                    Divider()
                    Button("Quit Rejtek") { NSApp.terminate(nil) }
                } label:{ Image(systemName:"gearshape").font(.title3) }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Settings")
                Button(action:close) { Image(systemName:"xmark.circle.fill").font(.title3).foregroundStyle(.secondary) }.buttonStyle(.plain).help("Close")
            }
            Divider()
            VStack(alignment:.leading,spacing:8) {
                Text("Hidden Files").font(.headline)
                if m.visible != nil {
                    Toggle("Show hidden files in Finder",isOn:Binding(get:{m.visible == true},set:{m.toggle($0)})).disabled(m.switching).toggleStyle(.switch).frame(maxWidth:.infinity,alignment:.leading).tint(.blue)
                } else {
                    Button { m.toggle(nil) } label: {
                        Label("Toggle hidden files in Finder",systemImage:"eye").frame(maxWidth:.infinity)
                    }.disabled(m.switching).controlSize(.large)
                }
                Text(m.note.isEmpty ? "Finder windows will stay open." : m.note).font(.caption).foregroundStyle(.secondary).frame(height:30,alignment:.topLeading)
                if m.needsAccess {
                    Button("Request permission again") {
                        m.requestAccess()
                    }.controlSize(.small)
                }
                Location(m:m,beforePicker:close,afterPicker:restore,changed:{})
                SearchBox(m:m,submit:show)
            }
            Divider()
            VStack(alignment:.leading,spacing:8) {
                HStack { Text("Storage usage").font(.headline); Spacer(); Text("\(Int(m.usage*100))%").foregroundStyle(.secondary) }
                ProgressView(value:m.usage).tint(.blue)
                Text(m.capacity).font(.caption).foregroundStyle(.secondary)
            }
            Button(action:show) {
                Text("Find Files").fontWeight(.medium).frame(maxWidth:.infinity).padding(.vertical,9)
                    .background(Color.blue,in:RoundedRectangle(cornerRadius:9)).foregroundStyle(.white)
            }.buttonStyle(.plain)
        }.padding(18).frame(width:320).frame(maxHeight:.infinity).background(.regularMaterial)
    }
}
struct Results:View {
    @ObservedObject var m:Model
    func reveal(_ h:Hit) { NSWorkspace.shared.activateFileViewerSelecting([h.url]) }
    func copy(_ h:Hit) { let p = NSPasteboard.general; p.clearContents(); p.setString(h.url.path,forType:.string) }
    var body:some View {
        VStack(spacing:0) {
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Location(m:m,changed:m.search).frame(width:180)
                    SearchBox(m:m,submit:m.search).onChange(of:m.query) { _ in m.schedule() }
                    Button("Search",action:m.search).buttonStyle(.borderedProminent)
                }
                HStack(spacing:18) {
                    Toggle("Hidden items only",isOn:$m.hiddenOnly).onChange(of:m.hiddenOnly){_ in m.search()}
                    Toggle("Include subfolders",isOn:$m.recursive).onChange(of:m.recursive){_ in m.search()}
                    Spacer()
                    if m.busy { ProgressView().controlSize(.small); Button("Stop",action:m.stop) }
                }
                Text(m.root.path).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            }.padding()
            Divider()
            List(m.hits) { h in
                HStack(spacing:12) {
                    Image(systemName:h.folder ? "folder.fill":"doc").font(.title2).foregroundStyle(.blue).frame(width:30)
                    VStack(alignment:.leading,spacing:3) {
                        Text(h.url.lastPathComponent).fontWeight(.medium).lineLimit(1)
                        Text(h.url.deletingLastPathComponent().path).foregroundStyle(.secondary).font(.caption).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    if h.hidden { Image(systemName:"eye.slash").foregroundStyle(.secondary).help("Hidden") }
                    Button { copy(h) } label:{ Image(systemName:"doc.on.doc") }.help("Copy Path")
                    Button { reveal(h) } label:{ Image(systemName:"magnifyingglass") }.help("Show in Finder")
                }.padding(.vertical,5).buttonStyle(.borderless).contentShape(Rectangle()).onTapGesture(count:2) { reveal(h) }
                .contextMenu {
                    Button("Show in Finder") { reveal(h) }
                    Button("Copy Path") { copy(h) }
                    if h.folder { Button("Search This Folder") { m.root = h.url; m.query = ""; m.hiddenOnly = false; m.recursive = false; m.search() } }
                }
            }.listStyle(.inset).overlay {
                if m.hits.isEmpty { Text(m.busy ? "Search…" : (m.errors > 0 ? "Some folders could not be read. Check your permissions." : "No results")).foregroundStyle(.secondary) }
            }
            Divider()
            HStack {
                Text("\(m.hits.count) results")
                Spacer()
                if m.errors > 0 { Text("\(m.errors) unreadable items") }
            }.font(.caption).foregroundStyle(.secondary).padding(10)
        }.frame(minWidth:600,minHeight:360)
    }
}
class StatusPanel:NSPanel {
    override var canBecomeKey:Bool { true }
    override func cancelOperation(_ sender:Any?) { orderOut(nil) }
}
class Delegate:NSObject, NSApplicationDelegate,NSWindowDelegate {
    let model = Model()
    let browser = Model()
    let pop = StatusPanel(contentRect:NSRect(x:0,y:0,width:320,height:426),styleMask:[.titled,.fullSizeContentView],backing:.buffered,defer:false)
    var monitor:Any?
    var stateObserver:Any?
    var refreshTimer:Timer?
    var item:NSStatusItem!
    var window:NSWindow?
    func applicationDidFinishLaunching(_ notification:Notification) {
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        refreshTimer = Timer.scheduledTimer(withTimeInterval:1.0,repeats:true) { [weak self] _ in
            guard let self, self.pop.isVisible else { return }
            self.model.syncVisibility()
        }
        item.autosaveName = "RejtekStatus"
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        item.button?.sendAction(on:[.leftMouseDown,.rightMouseDown])
        stateObserver = model.$visible.removeDuplicates().sink { [weak self] visible in
            let icon = NSImage(systemSymbolName:visible == true ? "eye.fill":"eye",accessibilityDescription:"Rejtek")
            icon?.isTemplate = true
            self?.item.button?.image = icon
            self?.item.button?.toolTip = visible == nil ? "Rejtek – Hidden Files" : visible == true ? "Rejtek – Hidden files visible" : "Rejtek – Hidden files concealed"
        }
        pop.titleVisibility = .hidden
        pop.titlebarAppearsTransparent = true
        pop.isMovable = false
        pop.isReleasedWhenClosed = false
        pop.hidesOnDeactivate = false
        pop.animationBehavior = .none
        pop.level = .floating
        pop.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
        let host = NSHostingView(rootView:Panel(m:model,show:{[weak self] in self?.results()},restore:{[weak self] in
            self?.showPanel()
        },close:{[weak self] in self?.hidePanel()}))
        host.sizingOptions = []
        pop.contentView = host
        monitor = NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown]) { [weak self] event in
            if let self, self.pop.isVisible, let window = self.window, event.window === window { self.hidePanel() }
            return event
        }
        DispatchQueue.main.async {
            if !self.pop.isVisible { self.showPanel() }
            self.model.requestAccess()
        }
    }
    func applicationDidResignActive(_ notification:Notification) { hidePanel() }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        if item != nil { showPanel() }
        return true
    }
    func hidePanel() { pop.orderOut(nil) }
    @objc func togglePanel() {
        if pop.isVisible { hidePanel() } else { showPanel() }
    }
    func showPanel() {
        guard let b = item.button, let screen = NSScreen.screens.first(where:{$0.frame.contains(NSEvent.mouseLocation)}) ?? NSScreen.main else { return }
        let rect = b.window?.convertToScreen(b.convert(b.bounds,to:nil)) ?? .zero
        let fallback = NSRect(x:screen.visibleFrame.maxX-165,y:screen.visibleFrame.maxY,width:1,height:1)
        let anchor = rect.intersects(screen.frame) && rect.width > 0 ? rect : fallback
        model.refresh()
        pop.setFrame(panelFrame(anchor:anchor,screen:screen.visibleFrame,size:NSSize(width:320,height:426)),display:true)
        NSApp.activate(ignoringOtherApps:true)
        pop.makeKeyAndOrderFront(nil)
    }
    func results() {
        hidePanel()
        browser.volumes = model.volumes
        browser.root = model.root
        browser.hiddenOnly = model.hiddenOnly
        browser.recursive = model.recursive
        browser.query = model.query
        if window == nil {
            let w = NSWindow(contentRect:NSRect(x:0,y:0,width:780,height:490),styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
            w.title = "Rejtek – File Search"; w.isReleasedWhenClosed = false; w.delegate = self
            w.contentView = NSHostingView(rootView:Results(m:browser)); w.center(); window = w
        }
        NSApp.activate(ignoringOtherApps:true); window?.makeKeyAndOrderFront(nil)
        browser.search()
    }
    func windowWillClose(_ notification:Notification) { browser.stop(); browser.hits = [] }
}
let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
let bar = NSMenu(), edit = NSMenu(title:"Edit")
let fileMenu = NSMenu(title:"Rejtek")
bar.addItem(withTitle:"Rejtek",action:nil,keyEquivalent:"").submenu = fileMenu
fileMenu.addItem(withTitle:"Quit Rejtek",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
bar.addItem(withTitle:"Edit",action:nil,keyEquivalent:"").submenu = edit
for (name,selector,key) in [("Copy","copy:","c"),("Cut","cut:","x"),("Paste","paste:","v"),("Select All","selectAll:","a"),("Close","performClose:","w")] {
    edit.addItem(withTitle:name,action:NSSelectorFromString(selector),keyEquivalent:key)
}
app.mainMenu = bar
app.run()
