import SwiftUI

@MainActor
final class ReadingReplica: ObservableObject {
    static let shared = ReadingReplica()
    @Published private(set) var status = "Waiting for synchronization."
    private var syncing = false

    private struct Checkpoint: Codable {
        let revision: Int
        let archive: ReadingArchive
    }
    private func checkpointURL(_ id:String) -> URL {
        Journal.directory(for:id).appending(path:"account-checkpoint.json")
    }
    private func checkpoint(_ id:String) throws -> Checkpoint? {
        let file = checkpointURL(id)
        return FileManager.default.fileExists(atPath:file.path) ? try JSONDecoder().decode(Checkpoint.self,from:Data(contentsOf:file)) : nil
    }
    private func remember(_ archive:ReadingArchive, revision:Int, id:String) throws {
        try JSONEncoder().encode(Checkpoint(revision:revision,archive:archive)).write(to:checkpointURL(id),options:.atomic)
    }

    func enter(register:Bool,email:String,password:String,address:String) async throws {
        let host = try Community.canonical(address)
        let guest = LocalProfiles.current
        var body: [String:Any] = ["email":email,"password":password]
        if register { body["initial"] = try ReadingArchive.current(guest).object() }
        let legacy = register && host == Community.host ? Community.token(host) : ""
        let reply = try await Community.call(register ? "signup" : "signin",host:host,token:legacy,body:body)
        guard let id = reply.account, UUID(uuidString:id) != nil, let token = reply.token,
              let snapshot = reply.snapshot, let rev = reply.revision, let email = reply.email else {
            throw Failure(message:"The server didn’t send the account back.")
        }
        // Preserve offline changes when this device has already used the account.
        if try checkpoint(id) == nil {
            try snapshot.apply(to:id)
            try remember(snapshot,revision:rev,id:id)
        }
        try AccountKey.save(token,host:host,profile:id)
        let store = LocalProfiles.store(id)
        store.set(host,forKey:"community.host")
        store.set(email,forKey:"account.email")
        if !legacy.isEmpty { try AccountKey.save("",host:host,profile:guest) }
        UserDefaults.standard.set(guest,forKey:"profiles.guest")
        status = "Synchronization…"
        LocalProfiles.select(id)
    }

    private func update() async throws {
        let id = LocalProfiles.current
        let store = LocalProfiles.store(id)
        guard store.string(forKey:"account.email") != nil else {return}
        guard let saved = try checkpoint(id) else {throw Failure(message:"I miss the synchronization foundation.")}
        let before = try ReadingArchive.current(id).object()
        let base = try saved.archive.object()
        var body: [String:Any] = ["revision":saved.revision]
        if !NSDictionary(dictionary:before).isEqual(to:base) {
            body["base"] = base
            body["snapshot"] = before
        }
        let host = Community.host
        let reply = try await Community.call("backup",host:host,token:Community.token(host),body:body)
        try Task.checkCancellation()
        guard LocalProfiles.current == id, let rev = reply.revision else {return}
        if let archive = reply.snapshot {
            let latest = try ReadingArchive.current(id).object()
            guard NSDictionary(dictionary:before).isEqual(to:latest) else {
                status = "Waiting for a new change to save."
                return
            }
            if !(try NSDictionary(dictionary:latest).isEqual(to:archive.object())) { try archive.apply(to:id) }
            try remember(archive,revision:rev,id:id)
        }
        status = "Your account is up to date."
    }

    func refresh() async {
        guard !syncing else {return}
        syncing = true
        defer { syncing = false }
        do { try await update() }
        catch is CancellationError {}
        catch { status = "Helyben mentve. \(error.localizedDescription)" }
    }

    func signOut() async throws {
        while syncing { try await Task.sleep(for:.milliseconds(100)) }
        syncing = true
        defer { syncing = false }
        let id = LocalProfiles.current
        try await update()
        let saved = try checkpoint(id)
        guard let saved, try NSDictionary(dictionary:ReadingArchive.current(id).object()).isEqual(to:saved.archive.object()) else {
            throw Failure(message:"There is still a pending modification. Try checking out again.")
        }
        let host = Community.host
        _ = try await Community.call("signout",host:host,token:Community.token(host),body:[:])
        try AccountKey.save("",host:host,profile:id)
        LocalProfiles.select(LocalProfiles.guest)
    }
}
