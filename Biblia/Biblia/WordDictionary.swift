import SwiftUI

struct IgeCard: Identifiable {
    let id, kind, title, original, roman, codes, meaning: String
    let parallel, parallelRoman, parallelCodes, note, books, language: String

    init(_ row: [String]) {
        (id, kind, title, original, roman, codes, meaning) = (row[0], row[1], row[2], row[3], row[4], row[5], row[6])
        (parallel, parallelRoman, parallelCodes, note, books, language) = (row[7], row[8], row[9], row[10], row[11], row[12])
    }

    private static let database = Bundle.main.url(forResource: "igeszotar", withExtension: "db")
        .flatMap { try? Database(url: $0) }

    private static func rows(_ sql: String, _ args: [String]) -> [[String]] {
        (try? database?.rows(sql, args)) ?? []
    }

    struct Mark {
        let range: NSRange
        let cardID: String
    }

    static func marks(in passage: Passage, verses: [[String]]) -> [String: [Mark]] {
        let texts = Dictionary(uniqueKeysWithValues: verses.map {
            ($0[0], $0[1].trimmingCharacters(in: .whitespacesAndNewlines) as NSString)
        })
        var result: [String: [Mark]] = [:]
        for row in rows("SELECT verse,start,word,card FROM marks WHERE book=? AND chapter=? ORDER BY rowid",
                        [passage.book, String(passage.chapter)]) {
            guard let text = texts[row[0]], let start = Int(row[1]), start >= 0 else { continue }
            var range = NSRange(location: start, length: row[2].utf16.count)
            if NSMaxRange(range) > text.length || text.substring(with: range) != row[2] {
                range = text.range(of: row[2])
                guard range.location != NSNotFound, range == text.range(of: row[2], options: .backwards) else { continue }
            }
            result[row[0], default: []].append(Mark(range: range, cardID: row[3]))
        }
        return result
    }

    static func card(_ id: String) -> Self? {
        rows("SELECT * FROM cards WHERE id=?", [id]).first.map(Self.init)
    }

    static func at(_ passage: Passage, verse: String) -> [Self] {
        rows("""
            SELECT c.* FROM cards c JOIN marks m ON c.id=m.card
            WHERE book=? AND chapter=? AND verse=? GROUP BY c.id ORDER BY min(m.rowid)
            """, [passage.book, String(passage.chapter), verse]).map(Self.init)
    }

    // Marks follow the source Bible from Genesis to Revelation.
    private static let firstOccurrence = "(SELECT min(m.rowid) FROM marks m WHERE m.card=c.id) ASC NULLS LAST,c.id"

    static func related(to code: String) -> [Self] {
        guard let lang = code.first, let n = Int(code.dropFirst().prefix(while: { $0.isNumber })) else { return [] }
        return rows("SELECT c.* FROM strong s JOIN cards c ON c.id=s.card WHERE s.code=? ORDER BY \(firstOccurrence)",
                    [String(lang) + String(n)]).map(Self.init)
    }

    static func search(_ query: String, area: SearchArea, limit: Int) -> [Self] {
        guard area != .bible else { return [] }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if term.uppercased().first.map(String.init) == area.prefix,
           let number = Int(term.dropFirst().trimmingCharacters(in: .whitespaces)) {
            return related(to: area.prefix + String(number)).filter { $0.language == area.prefix }
        }
        let tokens = term.split { !$0.isLetter && !$0.isNumber }
        guard !tokens.isEmpty else { return [] }
        let expression = tokens.map { "\"" + $0 + "\"*" }.joined(separator: " AND ")
        return rows("""
            SELECT c.* FROM terms JOIN cards c ON c.rowid=terms.rowid
            WHERE terms MATCH ? AND c.lang=? ORDER BY \(firstOccurrence) LIMIT ?
            """, [expression, area.prefix, String(limit)]).map(Self.init)
    }
}

struct IgeCardLinks: View {
    let cards: [IgeCard]
    var context: WordPanelContext?
    var body: some View {
        if !cards.isEmpty {
            Section("In the beginning, Igory") {
                ForEach(cards) { card in
                    NavigationLink {
                        if let context { WordPanel(context: context, word: card.title, card: card) }
                        else { List { IgeCardSections(card: card) }.navigationTitle(card.title) }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(card.title + " · " + card.original).font(.headline)
                            Text(card.meaning).foregroundStyle(.primary)
                            Text(card.books + " · " + card.codes).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

struct IgeCardSections: View {
    let card: IgeCard
    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text(card.title).font(.headline)
                Text(card.original).font(.system(.largeTitle, design: .serif))
                Text(card.roman).italic()
                Text([card.kind, card.codes].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
        } header: { Text(card.language == "G" ? "Greek" : "Hebrew / Aramaic") }
        if !["Personal name", "geographical name"].contains(card.kind) {
            Section("Report") { Text(card.meaning) }
        }
        NameMeaning(id: "card/" + card.id)
        TranslationExamples(code: card.codes)
        if !card.parallel.isEmpty {
            Section(card.language == "G" ? "Hebrew appropriate" : "Greek compliant") {
                Text(card.parallel).font(.title2)
                Text([card.parallelRoman, card.parallelCodes].filter { !$0.isEmpty }.joined(separator: " · "))
            }
        }
        Section("Explanation") {
            Text(card.note)
            Text("In the beginning, Igory · " + card.books).font(.caption).foregroundStyle(.secondary)
        }
    }
}
