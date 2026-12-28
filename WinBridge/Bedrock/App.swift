import AppKit
import SwiftUI

private let pine = Color(red: 0.045, green: 0.24, blue: 0.21)
private let leaf = Color(red: 0.04, green: 0.40, blue: 0.30)

/// Original stepped mountain silhouettes, drawn independently of any game artwork.
struct Valley: View {
    var body: some View {
        Canvas { g, size in
            let w = size.width, h = size.height
            let area = CGRect(origin: .zero, size: size)
            g.fill(Path(area), with: .linearGradient(Gradient(colors: [
                Color(red: 0.055, green: 0.30, blue: 0.32), Color(red: 0.53, green: 0.77, blue: 0.66)
            ]), startPoint: .zero, endPoint: CGPoint(x: w, y: h)))
            let sun = CGRect(x: w - 155, y: 29, width: 70, height: 70)
            g.fill(Path(ellipseIn: sun.insetBy(dx: -10, dy: -10)), with: .color(.white.opacity(0.13)))
            g.fill(Path(ellipseIn: sun), with: .color(Color(red: 1, green: 0.88, blue: 0.61)))
            for (layer, color) in [Color(red: 0.28, green: 0.57, blue: 0.51), leaf, pine].enumerated() {
                let step: CGFloat = 9
                for i in 0...Int(w / step) {
                    let x = CGFloat(i) * step
                    let a = sin(x / 53 + CGFloat(layer) * 2.7) * 22 + cos(x / 28) * 11
                    let y = floor((h * 0.48 + CGFloat(layer) * 37 + a) / step) * step
                    g.fill(Path(CGRect(x: x, y: y, width: step + 1, height: max(0, h-y))), with: .color(color))
                    if layer == 2 && i % 4 == 1 && x > w * 0.52 {
                        let top = y - CGFloat(3 + (i*3 % 5)) * 7
                        for row in 0..<4 {
                            let spread = CGFloat(row) * 4
                            g.fill(Path(CGRect(x: x-spread, y: top + CGFloat(row)*8, width: 8+spread*2, height: 9)), with: .color(color))
                        }
                        g.fill(Path(CGRect(x: x, y: top + 8, width: 8, height: y-top)), with: .color(color))
                    }
                }
            }
            g.fill(Path(area), with: .linearGradient(Gradient(colors: [pine, pine.opacity(0.86), .clear]),
                startPoint: .zero, endPoint: CGPoint(x: w * 0.77, y: 0)))
        }.accessibilityHidden(true)
    }
}

@MainActor
private struct LauncherView: View {
    @ObservedObject var session: BedrockSession
    @AppStorage("storeRegion") var region = "HU"
    @State private var confirmLogout = false
    private var dataExists: Bool { FileManager.default.fileExists(atPath: BedrockSession.home.path) }
    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .leading) {
                Valley()
                VStack(alignment: .leading, spacing: 9) {
                    Label("WINBRIDGE", systemImage: "square.stack.3d.up.fill")
                        .font(.system(size: 12, weight: .bold)).tracking(1.7)
                        .foregroundStyle(Color(red: 0.73, green: 0.96, blue: 0.81))
                    Text("Bedrock").font(.system(size: 46, weight: .bold, design: .rounded))
                    Text("Minecraft for Windows  ·  macOS").font(.system(size: 14, weight: .medium))
                }.foregroundStyle(.white).padding(.leading, 32).padding(.top, 12)
            }.frame(height: 197)
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(session.status.heading).font(.system(size: 20, weight: .semibold, design: .rounded))
                    Spacer()
                    Menu {
                        Button("Update Game") { session.start(.update, country: region) }
                            .disabled(session.active || !dataExists)
                        Button("Sign Out…") { confirmLogout = true }.disabled(session.active || !dataExists)
                        Divider()
                        Button("Open Data Folder") { NSWorkspace.shared.open(BedrockSession.home) }.disabled(!dataExists)
                        Button("Open Log Folder") { NSWorkspace.shared.open(BedrockSession.logs) }
                            .disabled(!FileManager.default.fileExists(atPath: BedrockSession.logs.path))
                        Button("Third-Party Components") {
                            if let file = Bundle.main.url(forResource: "ThirdParty", withExtension: "txt") { NSWorkspace.shared.open(file) }
                        }
                    } label: { Image(systemName: "ellipsis.circle").font(.title2) }
                        .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Additional options")
                }
                Text(session.status.explanation).font(.system(size: 14)).foregroundStyle(.secondary)
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true).frame(minHeight: 42, alignment: .top)
                if session.active {
                    if session.status.state != "playing" {
                        ProgressView(value: session.status.progress).progressViewStyle(.linear).tint(leaf)
                            .accessibilityLabel(session.status.heading)
                    }
                    if session.canStop {
                        Button("Cancel") { session.stop() }.controlSize(.large)
                    } else { Spacer().frame(height: 34) }
                } else {
                    HStack {
                        Text("Microsoft Store region").font(.callout)
                        Spacer()
                        Picker("Region", selection: $region) {
                            ForEach(Self.countries, id: \.code) { item in
                                Text(item.name + " (" + item.code + ")").tag(item.code)
                            }
                        }.frame(width: 230).labelsHidden().disabled(session.active)
                    }
                    Button {
                        session.start(session.status.state == "error" && session.action == .update ? .update : .play,
                                      country: region)
                    } label: {
                        Label(session.mainTitle, systemImage: session.status.state == "new" ? "person.crop.circle" : "play.fill")
                            .font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }.buttonStyle(.borderedProminent).tint(leaf).controlSize(.large)
                }
                Text("Unofficial experimental launcher  ·  Apple Silicon and Rosetta")
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }.padding(.horizontal, 32).padding(.vertical, 24)
        }
        .frame(width: 590)
        .onAppear {
            if !Self.countries.contains(where: { $0.code == region }) { region = "HU" }
            session.start(.check, country: region)
        }
        .alert("Sign out of your Microsoft account?", isPresented: $confirmLogout) {
            Button("Sign Out") { session.start(.signOut, country: region) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("You will need to sign in again the next time you play.") }
    }

    private static let countries: [(code: String, name: String)] = Locale.Region.isoRegions
        .map(\.identifier).filter { BedrockSession.validMarket($0) }
        .map { ($0, Locale(identifier: "en_US").localizedString(forRegionCode: $0) ?? $0) }
        .sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
}

@MainActor
final class BedrockDelegate: NSObject, NSApplicationDelegate {
    let session = BedrockSession()
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard session.active && session.action != .check else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Launcher is busy"
        alert.informativeText = session.canStop ? "Select Cancel and wait for the current operation to stop before quitting." :
            "Close the game or wait for the end of the process."
        alert.runModal()
        sender.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
        return .terminateCancel
    }
}

@main
struct BedrockApp: App {
    @NSApplicationDelegateAdaptor(BedrockDelegate.self) var delegate
    var body: some Scene {
        Window("WinBridge Bedrock", id: "bedrock") {
            LauncherView(session: delegate.session)
                .interactiveDismissDisabled(delegate.session.active)
        }.windowStyle(.hiddenTitleBar).windowResizability(.contentSize)
    }
}
