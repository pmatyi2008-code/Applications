import SwiftUI

private enum NamesDatabase {
    static let shared = Bundle.main.url(forResource: "nameMeanings", withExtension: "db")
        .flatMap { try? Database(url: $0) }
}

/// Use source identifiers so a place and a person with the same name stay distinct.
struct NameMeaning: View {
    let id: String
    @State private var readings: [[String]] = []
    @State private var headwords: [[String]] = []
    @State private var loadedID: String?

    var body: some View {
        Group {
            if loadedID == id && !readings.isEmpty {
                let values = readings.filter { !$0[0].isEmpty }
                Section("Name reporting") {
                    if !id.hasPrefix("code/") && !id.hasPrefix("card/") {
                        ForEach(headwords, id: \.self) { headword in
                            VStack(alignment: .leading) {
                                Text(headword[0]).font(.title3)
                                Text(headword[1]).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if values.isEmpty {
                        Text("Based on the sources processed, the name report is not known.")
                    } else {
                        ForEach(values, id: \.self) { row in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(row[1].isEmpty ? row[2] : row[1])
                                if !row[2].isEmpty && !row[1].isEmpty {
                                    Text(row[2]).font(.caption).foregroundStyle(.secondary)
                                }
                                Text(sourceLabel(row)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }.task(id: id) {
            readings = (try? NamesDatabase.shared?.rows("""
                SELECT DISTINCT coalesce(r.source,''),coalesce(r.hu,''),coalesce(r.original,'')
                FROM names n LEFT JOIN readings r ON r.target=n.target WHERE n.id=?
                ORDER BY 1, 2, 3
                """, [id])) ?? []
            headwords = (try? NamesDatabase.shared?.rows("""
                SELECT DISTINCT h.lemma,h.roman FROM names n JOIN headwords h ON h.target=n.target
                WHERE n.id=? ORDER BY h.lemma,h.roman
                """, [id])) ?? []
            loadedID = id
        }
    }

    private func sourceLabel(_ row: [String]) -> String {
        switch row[0] {
        case "Hitchcock · Explanatory Notes": return "Hitchcock’s Name Dictionary · historical, uncertain interpretation"
        case "STEPBible · Explanatory Notes": return "STEPBible · dictionary interpretation"
        case "Hitchcock": return "Hitchcock’s Name Dictionary · historical, uncertain interpretation" + (row[1].isEmpty ? "" : " · machine translation")
        case "STEPBible": return "STEPBible · possible name interpretation" + (row[1].isEmpty ? "" : " · machine translation")
        default: return row[0]
        }
    }
}

func matchingNameCode(_ word: String, candidates: [String]) -> String? {
    let aliases = (try? NamesDatabase.shared?.rows("SELECT code FROM spellings WHERE name=?", [word.lowercased()])) ?? []
    let matches = Set(aliases.compactMap(\.first)).intersection(candidates)
    return matches.count == 1 ? matches.first : nil
}
