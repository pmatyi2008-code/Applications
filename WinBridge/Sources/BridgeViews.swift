import AppKit
import SwiftUI
import UniformTypeIdentifiers

private let ink = Color(red: 0.075, green: 0.10, blue: 0.19)
private let blue = Color(red: 0.27, green: 0.39, blue: 0.96)
private let violet = Color(red: 0.48, green: 0.30, blue: 0.92)
private let mint = Color(red: 0.23, green: 0.83, blue: 0.72)

struct BridgeMark: View {
    var size: CGFloat = 40
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .fill(LinearGradient(colors: [blue, violet], startPoint: .topLeading, endPoint: .bottomTrailing))
            Canvas { context, canvas in
                let w = canvas.width, h = canvas.height
                func pane(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> Path {
                    Path(roundedRect: CGRect(x: x*w, y: y*h, width: width*w, height: height*h),
                         cornerRadius: w*0.055)
                }
                context.fill(pane(0.20, 0.26, 0.26, 0.22), with: .color(.white.opacity(0.94)))
                context.fill(pane(0.50, 0.26, 0.29, 0.22), with: .color(.white.opacity(0.75)))
                context.fill(pane(0.20, 0.53, 0.26, 0.22), with: .color(.white.opacity(0.75)))
                context.fill(pane(0.50, 0.53, 0.29, 0.22), with: .color(.white.opacity(0.94)))
            }
            .padding(size * 0.04)
        }
        .frame(width: size, height: size)
    }
}

struct BridgeRootView: View {
    @EnvironmentObject private var store: BridgeStore
    @State private var search = ""
    @State private var dropActive = false
    @State private var removing: BridgeEntry?
    @State private var stopping: BridgeEntry?
    @State private var managing: BridgeEntry?

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Group {
                switch store.page {
                case .library: library
                case .runtime: RuntimePage()
                case .logs: LogsPage()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .onChange(of: store.message) { _, value in
            if value == nil { store.advanceImport() }
        }
        .sheet(item: $store.editor, onDismiss: { store.editorDismissed() }) { request in
            EntryEditor(request: request)
                .environmentObject(store)
        }
        .sheet(item: $managing) { entry in
            ApplicationManager(entry: entry).environmentObject(store)
        }
        .alert("WinBridge", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
            Button("OK", role: .cancel) { store.message = nil }
            Button("Open Log") { store.message = nil; store.page = .logs }
        } message: { Text(store.message ?? "") }
        .alert("Remove from library?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("Remove", role: .destructive) {
                if let entry = removing { store.remove(entry) }
                removing = nil
            }
            Button("Cancel", role: .cancel) { removing = nil }
        } message: {
            Text("The program files and the Windows environment remain.")
        }
        .alert("Stop this Windows environment?", isPresented: Binding(get: { stopping != nil }, set: { if !$0 { stopping = nil } })) {
            Button("Stop Environment", role: .destructive) {
                if let entry = stopping { store.stopEnvironment(entry.environmentID) }
                stopping = nil
            }
            Button("Cancel", role: .cancel) { stopping = nil }
        } message: {
            Text("All running programs of the environment are closed. Unsaved game position and ongoing download may be lost or interrupted.")
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                BridgeMark(size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text("WinBridge").font(.system(size: 21, weight: .bold, design: .rounded))
                    Text("Windows on Mac").font(.system(size: 11)).foregroundStyle(.white.opacity(0.57))
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 56)
            .padding(.bottom, 35)
            Text("WORKSPACE")
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.5)
                .foregroundStyle(.white.opacity(0.42))
                .padding(.horizontal, 22)
                .padding(.bottom, 12)
            ForEach(BridgePage.allCases) { page in
                Button {
                    store.page = page
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: page.icon)
                            .font(.system(size: 15, weight: .medium))
                            .frame(width: 22)
                        Text(page.rawValue).font(.system(size: 13, weight: .semibold))
                        Spacer()
                    }
                    .foregroundStyle(store.page == page ? .white : .white.opacity(0.70))
                    .padding(.horizontal, 13)
                    .frame(height: 39)
                    .background {
                        if store.page == page {
                            RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.13))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 11)
                .padding(.bottom, 3)
            }
            Spacer()
            Button {
                store.page = .runtime
            } label: {
                HStack(spacing: 9) {
                    Circle().fill(store.wineReady == true ? mint : .orange).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(store.wineReady == nil ? "Check…" : (store.wineReady == true ? "Engine available" : "Verification required"))
                            .font(.system(size: 12, weight: .semibold))
                        Text("Wine · Metal")
                            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.52))
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.4))
                }
                .foregroundStyle(.white)
                .padding(12)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .padding(13)
        }
        .frame(width: 218)
        .frame(maxHeight: .infinity)
        .background(LinearGradient(colors: [ink, Color(red: 0.10, green: 0.16, blue: 0.29)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .foregroundStyle(.white)
    }

    private var filteredEntries: [BridgeEntry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.data.entries.filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
                || store.environmentName($0.environmentID).localizedCaseInsensitiveContains(query)
        }
    }

    private var library: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                PageHeading(eyebrow: "MY COLLECTION", title: "Library",
                            subtitle: "Windows programs and games in one place.")
                if store.scanningFolder {
                    ProgressView("Find startup files in the folder…").controlSize(.small)
                }
                if store.data.entries.isEmpty {
                    WelcomeBanner(add: { store.chooseFiles() }, addFolder: { store.chooseProgramFolder() })
                } else {
                    HStack(spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                            TextField("Search the library", text: $search)
                                .textFieldStyle(.plain)
                        }
                        .padding(10)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                        Button { store.chooseFiles() } label: {
                            Label("Add", systemImage: "plus")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(blue)
                        Button { store.chooseProgramFolder() } label: {
                            Label("Folder", systemImage: "folder.badge.plus")
                        }
                        .help("Add program with full folder")
                        if !store.scanningEnvironments.isEmpty {
                            ProgressView().controlSize(.small)
                        } else {
                            Button { store.refreshInstalledApplications() } label: {
                                Image(systemName: "arrow.clockwise")
                            }
                            .help("Search for installed programs in Windows environments")
                            .accessibilityLabel("Search for installed programs")
                        }
                    }
                    Picker("Library type", selection: $store.libraryKind) {
                        ForEach(BridgeEntryKind.allCases) { kind in Text(kind.title).tag(kind) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 380)
                    let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
                    let groups = store.applicationGroups
                    let minecraft = store.data.entries.first {
                        $0.minecraftStore == true && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
                            || "Minecraft Java Edition Bedrock Windows".localizedCaseInsensitiveContains(query))
                    }
                    if let minecraft {
                        MinecraftCard(entry: minecraft) { removing = minecraft }
                    }
                    let visible = store.libraryKind == .installer
                        ? filteredEntries.filter { $0.isInstaller && $0.minecraftStore != true }
                        : groups.filter { group in
                            query.isEmpty || group.entries.contains {
                                $0.name.localizedCaseInsensitiveContains(query) ||
                                store.environmentName($0.environmentID).localizedCaseInsensitiveContains(query)
                            }
                        }.map(\.primary)
                    if visible.isEmpty && minecraft == nil {
                        Text(search.isEmpty
                             ? (store.libraryKind == .application
                                ? "There is not yet an app in this list. Install a program with installers on ears or search for installed programs."
                                : "No installer yet in this list.")
                             : "No results.")
                            .font(.system(size: 13)).foregroundStyle(.secondary)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                            ForEach(visible) { entry in
                                EntryCard(entry: entry, remove: { removing = entry }, stop: { stopping = entry },
                                          manage: { managing = entry },
                                          instanceCount: groups.first(where: { $0.id == ApplicationLibrary.key(entry) })?.entries.count ?? 1)
                                    .environmentObject(store)
                            }
                        }
                    }
                }
                if store.data.entries.isEmpty {
                    HStack(alignment: .top, spacing: 14) {
                        TipTile(icon: "square.stack.3d.up", title: "Separate environments",
                                text: "Each program gets its own Windows files and settings.")
                        TipTile(icon: "leaf", title: "Low Power Mode",
                                text: "You can choose a frame limit per program for Metal graphics.")
                    }
                }
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: "info.circle").foregroundStyle(.secondary)
                    Text("Pull an .exe or .msi file here. If multiple files are connected, pull the unpacked folder here.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 30)
            .padding(.top, 48)
            .padding(.bottom, 28)
            .frame(maxWidth: 1050, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .overlay {
            if dropActive {
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(blue, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $dropActive) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url { DispatchQueue.main.async { store.queueImports([url]) } }
                }
            }
            return !providers.isEmpty
        }
    }
}

private struct PageHeading: View {
    var eyebrow: String
    var title: String
    var subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(eyebrow).font(.system(size: 10, weight: .bold)).tracking(1.6).foregroundStyle(blue)
            Text(title).font(.system(size: 35, weight: .bold, design: .rounded))
            Text(subtitle).font(.system(size: 14)).foregroundStyle(.secondary)
        }
    }
}

private struct WelcomeBanner: View {
    let add: () -> Void
    let addFolder: () -> Void
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 11) {
                Text("NEW APP")
                    .font(.system(size: 10, weight: .bold)).tracking(1.5).foregroundStyle(.white.opacity(0.73))
                Text("Launch a Windows App")
                    .font(.system(size: 25, weight: .bold, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                Text("Choose an installer or executable file on your Mac.")
                    .font(.system(size: 13)).foregroundStyle(.white.opacity(0.82))
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: add) {
                    Label("Select File", systemImage: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 13).padding(.vertical, 9)
                        .background(.white, in: RoundedRectangle(cornerRadius: 9))
                        .foregroundStyle(ink)
                }
                .buttonStyle(.plain)
                Button(action: addFolder) {
                    Label("Add Program Folder", systemImage: "folder")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                Text("Or drag a file or folder here")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.64))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            BridgeArtwork()
                .frame(width: 152, height: 160)
                .accessibilityHidden(true)
        }
        .foregroundStyle(.white)
        .padding(23)
        .frame(minHeight: 227)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.12, green: 0.19, blue: 0.42), blue, violet],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

private struct BridgeArtwork: View {
    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.10), lineWidth: 1).frame(width: 145, height: 145)
            Circle().stroke(.white.opacity(0.10), lineWidth: 1).frame(width: 112, height: 112)
            windowCard(icon: "apple.logo", tint: mint)
                .rotationEffect(.degrees(-12)).offset(x: -17, y: -20)
            windowCard(icon: "square.grid.2x2.fill", tint: .white)
                .rotationEffect(.degrees(9)).offset(x: 18, y: 21)
        }
    }
    private func windowCard(icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 3) {
                ForEach(0..<3) { _ in Circle().fill(.white.opacity(0.55)).frame(width: 4, height: 4) }
            }
            Image(systemName: icon)
                .font(.system(size: 25, weight: .semibold))
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(9)
        .frame(width: 79, height: 70)
        .background(LinearGradient(colors: [Color(red: 0.29, green: 0.39, blue: 0.76), ink],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.30), lineWidth: 1))
        .shadow(color: .black.opacity(0.28), radius: 8, y: 5)
    }
}

private struct TipTile: View {
    var icon: String
    var title: String
    var text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(blue)
                .frame(width: 34, height: 34)
                .background(blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
            Text(title).font(.system(size: 14, weight: .semibold))
            Text(text).font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(15)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 15))
    }
}

private struct ApplicationManager: View {
    @EnvironmentObject private var store: BridgeStore
    @Environment(\.dismiss) private var dismiss
    let entry: BridgeEntry
    @State private var selected: Set<UUID>

    init(entry: BridgeEntry) {
        self.entry = entry
        _selected = State(initialValue: [entry.id])
    }

    private func afterDismiss(_ action: @escaping () -> Void) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: action)
    }

    var body: some View {
        let group = store.group(for: entry)
        let members = group?.entries ?? []
        let chosen = members.filter { selected.contains($0.id) }
        VStack(alignment: .leading, spacing: 16) {
            Text("Manage Copies")
                .font(.system(size: 23, weight: .semibold))
            Text(entry.name)
                .font(.title3).foregroundStyle(.secondary)
            if members.count > 1 {
                Text("The library shows these copies on a card. Select what you want to delete.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button("Select Copies") { selected = Set(members.filter { $0.id != group?.primary.id }.map(\.id)) }
                    Button("Select All") { selected = Set(members.map(\.id)) }
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(members) { member in
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle(isOn: Binding(get: { selected.contains(member.id) }, set: {
                                if $0 { selected.insert(member.id) } else { selected.remove(member.id) }
                            })) {
                                Text(store.environmentName(member.environmentID))
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .toggleStyle(.checkbox)
                            Text(member.launchURL.path)
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                                .textSelection(.enabled)
                            if group?.primary.id == member.id {
                                Text("Default Launch")
                                    .font(.caption).foregroundStyle(blue)
                            } else {
                                Button("Make it the default") { store.prefer(member) }
                                    .buttonStyle(.borderless)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .frame(maxHeight: 290)
            Text("Clean deleting also puts the entire content of the separate environment in the Trash. Use the Windows Remover of this program in a common environment.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button("Windows Uninstaller…") {
                    if let member = chosen.first { afterDismiss { store.requestWindowsUninstall(member) } }
                }
                .disabled(chosen.count != 1)
                Button("Clean Uninstall…", role: .destructive) {
                    afterDismiss { store.prepareCleanRemoval(chosen) }
                }
                .disabled(chosen.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 560)
    }
}

private struct MinecraftCard: View {
    @EnvironmentObject private var store: BridgeStore
    let entry: BridgeEntry
    let remove: () -> Void


    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "cube.fill")
                    .font(.title2).foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(Color(red: 0.16, green: 0.48, blue: 0.30), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.name.lowercased().hasPrefix("minecraftinstaller") ? "Minecraft" : entry.name)
                        .font(.title3.bold())
                    Text("Choose which edition you’d like to start on on Mac.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Menu {
                    Button("Minecraft for Windows · VMware…") { store.openMinecraftWindows() }
                    Divider()
                    if let run = store.data.runs.first(where: { $0.entryID == entry.id }) {
                        Button("Installation log") { store.selectRun(run.id); store.page = .logs }
                    }
                    Button("Remove from Library…", role: .destructive, action: remove)
                        .disabled(store.isEnvironmentBusy(entry.environmentID))
                } label: { Image(systemName: "ellipsis.circle").font(.title3) }
                    .menuStyle(.borderlessButton).fixedSize()
            }
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 7) {
                    Button { store.openBedrock() } label: {
                        Label("Bedrock · Launch on Mac", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).tint(blue)
                    Text("Minecraft for Windows · Microsoft account")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("WinBridge Bedrock · Experimental launcher")
                        .font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 7) {
                    let available = Minecraft.javaLauncher != nil
                    Button { store.openMinecraftJava() } label: {
                        Label(available ? "Java · Open Launcher" : "Java · Download", systemImage: "macwindow")
                            .frame(maxWidth: .infinity)
                    }.buttonStyle(.bordered)
                    Text(available ? "macOS · In the Launcher choose Java Edition." : "The official Minecraft download page opens.")
                        .font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.callout)
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct EntryCard: View {
    @EnvironmentObject private var store: BridgeStore
    var entry: BridgeEntry
    var remove: () -> Void
    var stop: () -> Void
    var manage: () -> Void
    var instanceCount: Int
    var body: some View {
        let active = store.running.contains(entry.id)
        let busy = store.isEnvironmentBusy(entry.environmentID)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: entry.isInstaller ? "shippingbox.fill" : "app.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 47, height: 47)
                    .background(LinearGradient(colors: [blue, violet], startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 13))
                Spacer()
                Menu {
                    Button("Settings…") { store.edit(entry) }.disabled(busy)
                    Button("Add program to environment…") { store.chooseFiles(environmentID: entry.environmentID) }
                    Button("Reselect File…") { store.chooseReplacement(entry) }
                        .disabled(busy)
                    Button("Copy Program Folder…") { store.copyProgramFolder(entry) }
                        .disabled(busy)
                    if store.isInstaller(entry) {
                        Button("Search for installed program…") { store.chooseInstalledProgram(for: entry) }
                            .disabled(busy)
                        Button("Select Installer Files…") { store.chooseInstallerSource(entry) }
                            .disabled(busy)
                    }
                    if entry.isFactorio {
                        Button(entry.factorioShaderFixEnabled == false
                               ? "Turn on Shader Repair" : "Disable and restore Shader repair…") {
                            store.toggleFactorioShaderFix(entry)
                        }
                        .disabled(busy)
                    }
                    if !entry.isInstaller {
                        Button("Copies and Clean Uninstall…", action: manage)
                            .disabled(busy)
                    }
                    Divider()
                    Button("Compatibility history…") { store.showCompatibilityHistory(entry) }
                    if store.canTryCompatibility(entry) {
                        Button("Try a Different Engine…") { store.tryCompatibility(entry) }.disabled(busy)
                    }
                    if entry.compatibility?.backup != nil {
                        Button("Restore Previous Environment…") { store.restoreCompatibility(entry) }.disabled(busy)
                    }
                    if entry.compatibility?.attempted.isEmpty == false {
                        Button("Enable another automatic test") { store.resetCompatibility(entry) }.disabled(busy)
                    }
                    if let inkview = store.inkview(for: entry) {
                        Menu("Inkview · SVG viewer") {
                            Button("Start Inkview") { store.launch(inkview) }
                                .disabled(busy)
                            Button("Delete Inkview…", role: .destructive) {
                                store.removeInkview(inkview, from: entry)
                            }
                            .disabled(busy)
                        }
                    }
                    Button("Open C Drive") { store.openDrive(entry.environmentID) }
                    Button("Stop Windows Environment…", action: stop)
                        .disabled(store.stoppingEnvironments.contains(entry.environmentID) ||
                                  store.preparingEnvironments.contains(entry.environmentID))
                    Divider()
                    Button("Remove from Library…", role: .destructive, action: remove).disabled(busy)
                } label: { Image(systemName: "ellipsis.circle").font(.system(size: 17)) }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.name).font(.system(size: 17, weight: .semibold)).lineLimit(2)
                Text(store.environmentName(entry.environmentID))
                    .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                if instanceCount > 1 {
                    Text("\(instanceCount) installed copies")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(blue)
                }
                Text(store.engineTitle(entry.environmentID) + (entry.isFactorio && entry.factorioShaderFixEnabled != false ? " · Shader repair" : ""))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(blue)
            }
            Spacer(minLength: 0)
            if let progress = store.compatibilityProgress[entry.id] {
                ProgressView(progress).font(.caption)
                if store.canCancelCompatibility(entry.id) {
                    Button("Stop Trial…") { store.cancelCompatibility(entry) }.buttonStyle(.bordered)
                }
            } else if store.preparingEnvironments.contains(entry.environmentID) {
                ProgressView("Preparation of environment…").font(.caption)
            } else if store.copying.contains(entry.id) {
                ProgressView("Copy Files…").font(.caption)
            } else if active {
                Button(action: stop) { Label("Stop Environment…", systemImage: "stop.fill") }
                    .buttonStyle(.bordered)
            } else {
                Button { store.launch(entry) } label: {
                    Label(entry.isSteamSetup && store.installedSteam(in: entry.environmentID) != nil
                          ? "Start Steam" : (entry.isInstaller ? "Start Installer" : "Start"),
                          systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(blue)
                .disabled(busy || !store.exists(entry))
                if !busy, let run = store.data.runs.first(where: { $0.entryID == entry.id }),
                   let code = run.exitCode, code != 0, !(entry.isSteamClient && code == 42) {
                    if let advice = run.guidance {
                        Text(advice).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if store.canTryCompatibility(entry) {
                        Button("Test with another engine…") { store.tryCompatibility(entry) }
                    }
                    Button("Launch Log") { store.selectRun(run.id); store.page = .logs }
                        .buttonStyle(.link)
                }
                if store.canRetryInstaller(entry) {
                    Button("Installation with default settings…") { store.retryInstaller(entry) }
                        .buttonStyle(.bordered)
                        .disabled(busy)
                    Text("For NSIS installers, start without window, with basic settings of the installer.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            if !store.exists(entry) {
                Button("Find Missing File…") { store.chooseReplacement(entry) }
                    .disabled(busy)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 180, alignment: .topLeading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct RuntimePage: View {
    @EnvironmentObject private var store: BridgeStore
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PageHeading(eyebrow: "RENDSZER", title: "Runtime",
                            subtitle: "Components used to run Windows programs.")
                VStack(spacing: 0) {
                    statusRow("cpu", "Wine engine", store.runtimeVersion, good: store.wineReady)
                    Divider().padding(.horizontal, 16)
                    statusRow("play.rectangle", "WineCX engine", "Steam and VS Code · macOS 26 or later", good: store.steamEngineAvailable)
                    Divider().padding(.horizontal, 16)
                    statusRow("cube.transparent", "Graphics", "DXMT · DXVK · MoltenVK", good: store.metalAvailable)
                    Divider().padding(.horizontal, 16)
                    statusRow("apple.logo", "Rosetta", store.needsRosetta ? "To run Intel Wine" : "Not required on Intel Macs",
                              good: store.needsRosetta ? store.wineReady : true)
                }
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 10) {
                    Label("Performance and heat production", systemImage: "leaf")
                        .font(.system(size: 17, weight: .semibold))
                    Text("In the library you can set a frame limit per program. 30 FPS may reduce graphical loads. The limit applies to games handled by DXMT; for other games use the game’s own settings.")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                    Text("At the first start, Wine creates the Windows environment, so it can last longer. The speed of running depends on the game and hardware.")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(blue.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
                HStack {
                    Button("Re-check") { store.checkWine() }
                    if store.needsRosetta && store.wineReady == false {
                        Link(destination: URL(string: "https://support.apple.com/hu-hu/102527")!) {
                            Label("Rosetta Guide", systemImage: "arrow.up.right.square")
                        }
                    }
                }
                if store.wineReady == false {
                    Text(store.wineCheckMessage).font(.system(size: 12)).foregroundStyle(.orange)
                }
                Text("The packed engine does not support all Windows programs or DirectX 12 games.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                if let trials = store.data.compatibilityTrials, !trials.isEmpty {
                    Text("Remaining compatibility tests").font(.headline)
                    ForEach(trials) { trial in
                        HStack {
                            Text(store.environmentName(trial.id))
                            Spacer()
                            Button("Delete Test…") { store.discardCompatibilityTrial(trial) }
                        }
                    }
                }
                let archives = store.data.environments.filter { environment in
                    environment.isArchived && !(store.data.compatibilityTrials ?? []).contains(where: { $0.id == environment.id })
                }
                if !archives.isEmpty {
                    Text("Prepreserved previous environments").font(.headline)
                    ForEach(archives) { environment in
                        HStack {
                            Text(environment.name)
                            Spacer()
                            Button("Move to Trash…") { store.discardArchivedEnvironment(environment) }
                        }
                    }
                }
            }
            .padding(.horizontal, 30).padding(.top, 48).padding(.bottom, 30)
            .frame(maxWidth: 900, alignment: .leading).frame(maxWidth: .infinity)
        }
    }
    private func statusRow(_ icon: String, _ title: String, _ detail: String, good: Bool?) -> some View {
        HStack(spacing: 13) {
            Image(systemName: icon).font(.system(size: 18, weight: .medium))
                .foregroundStyle(blue).frame(width: 38, height: 38)
                .background(blue.opacity(0.11), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            if let good {
                Text(good ? "Available" : "Missing")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(good ? Color.green : Color.orange)
            }
        }
        .padding(16)
    }
}

private struct LogsPage: View {
    @EnvironmentObject private var store: BridgeStore
    @State private var selected: UUID?
    private var record: RunRecord? {
        store.data.runs.first { $0.id == (selected ?? store.selectedRun) } ?? store.data.runs.first
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PageHeading(eyebrow: "HISTORY", title: "Log",
                            subtitle: "The result of the startup and Wine output.")
                if store.data.runs.isEmpty {
                    Label("No launch log yet.", systemImage: "text.alignleft")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 15))
                } else {
                    HStack {
                        Text("Launches").font(.system(size: 16, weight: .semibold))
                        Spacer()
                        Button("Log Folder") { store.openLogs() }
                    }
                    VStack(spacing: 0) {
                        ForEach(store.data.runs.prefix(30)) { run in
                            Button {
                                selected = run.id
                            } label: {
                                HStack {
                                    Image(systemName: "doc.text").foregroundStyle(blue)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(run.name).font(.system(size: 13, weight: .semibold))
                                        Text(run.started.formatted(date: .abbreviated, time: .shortened))
                                            .font(.system(size: 11)).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(run.exitCode.map { "Quit: \($0)" } ?? "No exit code")
                                        .font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                                .padding(12)
                                .background(record?.id == run.id ? blue.opacity(0.11) : .clear)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                    }
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 13))
                    .clipShape(RoundedRectangle(cornerRadius: 13))
                    if let record {
                        let tail = store.logTail(record)
                        Text(record.engine.map { "Log · " + $0.title } ?? "End of Log").font(.system(size: 15, weight: .semibold))
                        if let advice = record.guidance ?? Compatibility.guidance(log: tail, status: record.exitCode ?? 0,
                            installer: store.data.entries.first(where: { $0.id == record.entryID })?.isInstaller == true) {
                            Label(advice, systemImage: "info.circle").font(.callout).textSelection(.enabled)
                        }
                        if tail.contains("in experimental wow64 mode") {
                            Text("The entry of the 32-bit program is shown by the exit code and the behaviour of the program.")
                                .font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                        if record.exitCode == 42 && record.name.lowercased() == "steam" {
                            Text("Steam launcher is out by 42 codes. Steam can run as a separate process.")
                                .font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                        ScrollView([.horizontal, .vertical]) {
                            Text(tail.isEmpty ? "The process did not write a log entry." : tail)
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                                .padding(12)
                        }
                        .frame(height: 190)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .padding(.horizontal, 30).padding(.top, 48).padding(.bottom, 30)
            .frame(maxWidth: 900, alignment: .leading).frame(maxWidth: .infinity)
        }
        .onAppear { selected = store.selectedRun }
    }
}

private struct EntryEditor: View {
    @EnvironmentObject private var store: BridgeStore
    @Environment(\.dismiss) private var dismiss
    let request: EditorRequest
    @State private var name: String
    @State private var environment: String
    @State private var environmentName: String
    @State private var arguments: String
    @State private var frameLimit: FrameLimit
    @State private var muteAudio: Bool
    @State private var kind: BridgeEntryKind
    @State private var advanced: Bool
    @State private var preferredEngine: BridgeEngine?
    @State private var useFolder = false
    private let minecraft: Bool

    init(request: EditorRequest) {
        self.request = request
        minecraft = request.entry == nil && LocalFiles.installerFormat(request.file) == .minecraftStore
        let suggested = minecraft ? "Minecraft" : request.file.deletingPathExtension().lastPathComponent
        _name = State(initialValue: request.entry?.name ?? suggested)
        _environment = State(initialValue: request.environmentID?.uuidString ?? "new")
        _environmentName = State(initialValue: suggested)
        _arguments = State(initialValue: request.entry?.arguments ?? "")
        _frameLimit = State(initialValue: request.entry?.frameLimit ?? .fps60)
        _muteAudio = State(initialValue: request.entry?.muteAudio ?? false)
        _kind = State(initialValue: request.entry.map { $0.isInstaller ? .installer : .application }
            ?? (LocalFiles.looksLikeInstaller(request.file) ? .installer : .application))
        _advanced = State(initialValue: request.entry != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                BridgeMark(size: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(request.entry == nil ? "Add Program" : "Program Settings")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                    Text(request.file.lastPathComponent).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                field("Name") { TextField("App name", text: $name) }
                if minecraft {
                    Text("In the Library you can use WinBridge Bedrock with your Windows license, Java Edition with the official Maces starter. WinBridge Bedrock is an unofficial experimental application.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else {
                field("Type") {
                    Picker("", selection: $kind) {
                        ForEach(BridgeEntryKind.allCases) { item in Text(item.title).tag(item) }
                    }
                    .labelsHidden()
                    .disabled(request.file.pathExtension.lowercased() == "msi")
                }
                if request.entry == nil {
                    if let folder = request.programFolder {
                        Label("I’ll copy the entire folder and preserve the apple pits.", systemImage: "folder")
                            .font(.callout).help(folder.path)
                    } else if LocalFiles.canImportFolder(request.file.deletingLastPathComponent(), root: store.root) {
                        Toggle("Copy full folder with accompanying files", isOn: $useFolder)
                            .toggleStyle(.checkbox)
                        Text(request.file.deletingLastPathComponent().path)
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                    }
                    if kind == .installer && request.programFolder == nil && !useFolder {
                        Text("I’ll also copy the .bin and .cab parts of the same name. Add the entire installation folder for different filenames.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Text(environment == "new" ? "The program receives its own Windows environment." : "Use the selected Windows environment.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                DisclosureGroup("Additional Settings", isExpanded: $advanced) {
                ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                field("Windows environment") {
                    Picker("", selection: $environment) {
                        Text("New environment").tag("new")
                        ForEach(store.data.environments.filter { !$0.isArchived }) { env in Text(env.name).tag(env.id.uuidString) }
                    }
                    .labelsHidden()
                    .disabled(request.entry != nil)
                }
                if environment == "new" {
                    field("Name of environment") { TextField("Name of environment", text: $environmentName) }
                    if store.steamEngineAvailable && !["steamsetup.exe", "steam.exe"].contains(request.file.lastPathComponent.lowercased()) {
                        field("Engine") {
                            Picker("Engine", selection: $preferredEngine) {
                                Text("Automatic").tag(nil as BridgeEngine?)
                                Text("Wine · DXMT").tag(BridgeEngine.standard as BridgeEngine?)
                                Text("WineCX").tag(BridgeEngine.crossover as BridgeEngine?)
                            }.labelsHidden()
                        }
                    }
                }
                field("Frame rate limit") {
                    Picker("", selection: $frameLimit) {
                        ForEach(FrameLimit.allCases) { limit in
                            Text(limit.title + " · " + limit.detail).tag(limit)
                        }
                    }
                    .labelsHidden()
                }
                field("Launch arguments") {
                    TextEditor(text: $arguments)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(height: 48)
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.secondary.opacity(0.25)))
                }
                field("Audio") {
                    Toggle("Start without sound", isOn: $muteAudio)
                }
                Text("The sound output and microphone shall not be used when starting without audio.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                Text("Enter arguments by line. The frame limit refers to DXMT graphics.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                if request.file.lastPathComponent.lowercased() == "factorio.exe" {
                    Text("WinBridge checks the Factorio Shader files when starting and after saving, improves known Wine translation error.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                if request.entry == nil && LocalFiles.needsLocalCopy(request.file) {
                    Text("The selected file will be placed in WinBridge’s own folder.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                }
                .padding(.top, 10)
                .padding(.horizontal, 4)
                }
                .frame(height: 285)
                }
                }
            }
            Divider()
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(minecraft ? "Add" : (request.entry == nil ? "Add and Launch" : "Save")) {
                    var selection = request
                    if useFolder { selection.programFolder = request.file.deletingLastPathComponent() }
                    store.upsert(selection, name: name, environmentID: UUID(uuidString: environment),
                                 newEnvironmentName: environmentName, arguments: arguments, frameLimit: frameLimit,
                                 muteAudio: muteAudio, kind: kind, preferredEngine: preferredEngine)
                    dismiss()
                }
                .buttonStyle(.borderedProminent).tint(blue)
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 470)
    }
    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title).font(.system(size: 12, weight: .medium))
                .frame(width: 139, alignment: .trailing).padding(.top, 5)
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
