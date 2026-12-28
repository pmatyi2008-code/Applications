import SwiftUI

enum LocalProfiles {
    static let selection = "profiles.selected"
    static var current: String { UserDefaults.standard.string(forKey: selection) ?? "" }
    static var names: [String: String] {
        UserDefaults.standard.dictionary(forKey: "profiles.names") as? [String: String] ?? [:]
    }
    static func store(_ id: String) -> UserDefaults {
        id.isEmpty ? .standard : UserDefaults(suiteName: "hu.example.biblia.profile." + id)!
    }
    static func select(_ id: String) {
        UserDefaults.standard.set(id, forKey: selection)
    }
    static var guest: String { UserDefaults.standard.string(forKey:"profiles.guest") ?? "" }
}

extension Notification.Name { static let profilePreferencesRestored = Notification.Name("Biblia.profilePreferencesRestored") }

enum ProfilePreferences {
    private static let strings = ["edition", "interface.language", "reader.appearance", "reader.layout", "reader.compare", "book"]
    private static let flags = ["parallelWords", "reader.reverse", "reader.headings", "reader.notes", "reader.links", "reader.awake", "source.codes", "source.morph", "source.pronunciation", "remind.verse", "remind.plan"]

    static func snapshot(_ store: UserDefaults) -> [String:String] {
        var values: [String:String] = [:]
        for key in strings { values[key] = store.string(forKey:key) }
        for key in flags where store.object(forKey:key) != nil { values[key] = store.bool(forKey:key) ? "1" : "0" }
        if store.object(forKey:"remind.minute") != nil { values["remind.minute"] = String(store.integer(forKey:"remind.minute")) }
        if store.object(forKey:"chapter") != nil { values["chapter"] = String(store.integer(forKey:"chapter")) }
        if let history = store.data(forKey:"lookup.history.v1") { values["lookup.history.v1"] = history.base64EncodedString() }
        return values
    }
    static func restore(_ values:[String:String], into store:UserDefaults) {
        for key in strings + flags + ["remind.minute", "chapter", "lookup.history.v1"] {
            guard let value = values[key] else { store.removeObject(forKey:key); continue }
            if flags.contains(key) { store.set(value == "1", forKey:key) }
            else if key == "remind.minute" { if let minute = Int(value), (0..<1440).contains(minute) { store.set(minute, forKey:key) } }
            else if key == "chapter" { if let n = Int(value), n > 0 { store.set(n,forKey:key) } }
            else if key == "lookup.history.v1" { if let data = Data(base64Encoded:value) { store.set(data,forKey:key) } }
            else { store.set(value, forKey:key) }
        }
        NotificationCenter.default.post(name: .profilePreferencesRestored, object:nil)
    }
}
