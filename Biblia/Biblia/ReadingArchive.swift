import SwiftUI
import UniformTypeIdentifiers

struct ReadingArchive: Codable {
    let journal: Journal
    let preferences: [String:String]

    static func current(_ id: String) throws -> Self {
        let file = Journal.directory(for:id).appending(path:"journal.json")
        let journal = FileManager.default.fileExists(atPath:file.path) ? try Journal.read(Data(contentsOf:file)) : Journal()
        return Self(journal:journal,preferences:ProfilePreferences.snapshot(LocalProfiles.store(id)))
    }

    func object() throws -> [String:Any] {
        guard var archive = try JSONSerialization.jsonObject(with:JSONEncoder().encode(self)) as? [String:Any],
              var entries = archive["journal"] as? [String:Any] else { throw Failure(message:"Defective Save.") }
        for key in ["savedPlans","pausedPlans","activeDates"] {
            if let list = entries[key] as? [String] { entries[key] = list.sorted() }
        }
        if let plans = entries["planDays"] as? [String:[Int]] { entries["planDays"] = plans.mapValues { $0.sorted() } }
        archive["journal"] = entries
        return archive
    }

    func apply(to id:String) throws {
        let validated = try Journal.read(JSONEncoder().encode(journal))
        try validated.save(in:Journal.directory(for:id))
        let store = LocalProfiles.store(id)
        if ProfilePreferences.snapshot(store) != preferences { ProfilePreferences.restore(preferences,into:store) }
        if LocalProfiles.current == id { NotificationCenter.default.post(name:.archiveApplied,object:nil) }
    }
}
extension Notification.Name { static let archiveApplied = Notification.Name("Biblia.archiveApplied") }

struct ReadingTransfer: View {
    @State private var exporting = false
    @State private var importing = false
    @State private var document: JournalDocument?
    @State private var pending: ReadingArchive?
    @State private var status = ""
    var body: some View {
        Form {
            Text("Save contains your notes, markings, bookmarks, history, reading plans and settings.")
            Button("Export to File") {
                do { document = JournalDocument(data:try JSONEncoder().encode(ReadingArchive.current(LocalProfiles.current))); exporting = true }
                catch { status = error.localizedDescription }
            }
            Button("Import from file") { importing = true }
            let legacy = LocalProfiles.names.filter { $0.key != LocalProfiles.current && LocalProfiles.store($0.key).string(forKey:"account.email") == nil }
            if !legacy.isEmpty {
                Section("Importing a previous local profile") {
                    ForEach(legacy.keys.sorted(),id:\.self) { id in
                        Button(legacy[id] ?? id) {
                            do { pending = try ReadingArchive.current(id) } catch { status = error.localizedDescription }
                        }
                    }
                }
            }
            if !status.isEmpty { Text(status) }
        }.navigationTitle("Data collection")
        .fileExporter(isPresented:$exporting,document:document,contentType:.json,defaultFilename:"Biblia-mentes") { result in
            if case .failure(let error) = result { status = error.localizedDescription }
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf:url)
                if let archive = try? JSONDecoder().decode(ReadingArchive.self,from:data) { pending = archive }
                else { pending = ReadingArchive(journal:try Journal.read(data),preferences:ProfilePreferences.snapshot(LocalProfiles.store(LocalProfiles.current))) }
            } catch {status = error.localizedDescription}
        }
        .alert("Are you changing current reading data?",isPresented:Binding(get:{pending != nil},set:{if !$0 {pending=nil}})) {
            Button("Cancel",role:.cancel) {}
            Button("Import",role:.destructive) {
                guard let pending else {return}
                do { try pending.apply(to:LocalProfiles.current); status="Save Loaded." } catch {status=error.localizedDescription}
            }
        }
    }
}
