import Foundation

struct VerseHit: Identifiable {
    let passage: Passage
    let verse: String
    let text: String
    var id: String { "\(passage.book).\(passage.chapter).\(verse)" }
}

struct WordSenseNote: Decodable {
    let meanings: [String]
    let note: String
    static let byCode: [String: Self] = {
        guard let url = Bundle.main.url(forResource: "wordSenseNotes", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: Self].self, from: data)) ?? [:]
    }()
}

struct Entry: Hashable, Identifiable {
    let id, lemma, roman, gloss, hu, definition: String
    let automatic: Bool
    init(_ row: [String]) {
        automatic = row.count > 6 && row[6] == "1" && WordSenseNote.byCode[row[0]] == nil
        (id, lemma, roman, gloss, hu, definition) = (row[0], row[1], row[2], row[3], row[4], row[5])
    }
    var title: String { WordSenseNote.byCode[id]?.meanings.first ?? (hu.isEmpty ? "No short definition" : hu) }
}

struct Matches {
    var verses: [VerseHit] = []
    var entries: [Entry] = []
    var suggestions: [String] = []
}

private let aliases: [String: String] = {
    let codes = "Gen Exod Lev Num Deut Josh Judg Ruth 1Sam 2Sam 1Kgs 2Kgs 1Chr 2Chr Ezra Neh Esth Job Ps Prov Eccl Song Isa Jer Lam Ezek Dan Hos Joel Amos Obad Jonah Mic Nah Hab Zeph Hag Zech Mal Matt Mark Luke John Acts Rom 1Cor 2Cor Gal Eph Phil Col 1Thess 2Thess 1Tim 2Tim Titus Phlm Heb Jas 1Pet 2Pet 1John 2John 3John Jude Rev".split(separator: " ")
    let shorts = "1moz 2moz 3moz 4moz 5moz jozs bir ruth 1sam 2sam 1kir 2kir 1kron 2kron ezsd neh eszt job zsolt peld pred en eszs jer jersir ezek dan hos joel am obd jon mik nah hab zof hag zak mal mt mk lk jn apcsel rom 1kor 2kor gal ef fil kol 1thessz 2thessz 1tim 2tim tit filem zsid jak 1pt 2pt 1jn 2jn 3jn jud jel".split(separator: " ")
    var result = Dictionary(uniqueKeysWithValues: zip(shorts, codes).map { (String($0), String($1)) })
    for code in codes { result[code.lowercased()] = String(code) }
    result.merge(["janos":"John","mate":"Matt","mark":"Mark","lukacs":"Luke","zsoltar":"Ps","zsoltarok":"Ps","ezs":"Isa","ter":"Gen","1mozes":"Gen","2mozes":"Exod","3mozes":"Lev","4mozes":"Num","5mozes":"Deut"]) { _, new in new }
    return result
}()

private func folded(_ s: String) -> String {
    let decomposed = s.lowercased().decomposedStringWithCanonicalMapping
    return String(decomposed.unicodeScalars.filter { !CharacterSet.nonBaseCharacters.contains($0) })
}

private func queryExpression(_ query: String) -> String {
    let tokens = folded(query).components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    if query.hasPrefix("\""), query.hasSuffix("\""), !tokens.isEmpty {
        return "\"" + tokens.joined(separator: " ") + "\""
    }
    return tokens.map { "\"" + $0 + "\"*" }.joined(separator: " AND ")
}

// One insertion, deletion, substitution or adjacent transposition.
private func near(_ a: String, _ b: String) -> Bool {
    let x = Array(a), y = Array(b)
    guard abs(x.count-y.count) <= 1 else { return false }
    if x.count == y.count {
        let diff = x.indices.filter { x[$0] != y[$0] }
        if diff.count == 1 { return true }
        return diff.count == 2 && diff[1] == diff[0]+1 && x[diff[0]] == y[diff[1]] && x[diff[1]] == y[diff[0]]
    }
    let (short, long) = x.count < y.count ? (x,y) : (y,x)
    var i = 0
    while i < short.count && short[i] == long[i] { i += 1 }
    return short[i...] == long[(i+1)...]
}

actor StudySearch {
    static let shared = StudySearch()
    private var connections: [URL: Database] = [:]
    private var prepared: Set<URL> = []

    func connection(_ url: URL) throws -> Database {
        if let db = connections[url] { return db }
        let db = try Database(url: url)
        connections[url] = db
        return db
    }

    func search(_ input: String, edition: String, url: URL, study: URL, books: [Passage], limit: Int, area: SearchArea? = nil) throws -> Matches {
        let query = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let expression = queryExpression(query)
        guard !expression.isEmpty else { return Matches() }
        let db = try connection(url), dictionary = try connection(study)
        // The STEP word corpus is stored in biblical reading order.
        let firstOccurrence = "(SELECT min(w.rowid) FROM words w WHERE w.code=e.code) ASC NULLS LAST,e.code"
        let fields = "code,lemma,roman,gloss,hu,definition,automatic"
        var result = Matches()
        let normalized = folded(query)
        if let match = normalized.wholeMatch(of: /^([gh])\s*0*([0-9]{1,5})([a-z]?)$/), let n = Int(match.2) {
            let base = match.1.uppercased() + String(format: "%04d", n)
            let suffix = match.3.uppercased()
            let rows = try dictionary.rows("SELECT \(fields) FROM entries e WHERE " + (suffix.isEmpty ? "base=?" : "code=?") + " ORDER BY " + firstOccurrence, [base+suffix])
            let entries = rows.map(Entry.init)
            if let area {
                result.entries = area == .bible ? [] : entries.filter { $0.id.hasPrefix(area.prefix) }
            } else {
                result.entries = entries
            }
            return result
        }
        if let area, area != .bible {
            result.entries = try dictionary.rows("SELECT \(fields) FROM lex JOIN entries e ON e.rowid=lex.rowid WHERE lex MATCH ? AND e.code LIKE ? ORDER BY \(firstOccurrence) LIMIT ?", [expression,area.prefix + "%",String(limit)]).map(Entry.init)
            return result
        }
        let columns = "book_id,book_name,chapter,verse,text"
        func hits(_ rows: [[String]]) -> [VerseHit] {
            rows.map { VerseHit(passage: Passage(book: $0[0], sourceName: $0[1], chapter: Int($0[2]) ?? 0, edition: edition), verse: $0[3], text: $0[4]) }
        }
        if let m = normalized.wholeMatch(of: /^(.+?)\s*(\d+)\s*(?:[:,.]\s*(\d+[a-z]?))?$/) {
            let name = String(m.1).trimmingCharacters(in: .whitespacesAndNewlines)
            if let book = aliases[name.replacingOccurrences(of: " ", with: "")] ?? books.first(where: { folded($0.name) == name || folded($0.sourceName) == name })?.book {
                var params = [edition, book, String(m.2)]
                if let v = m.3 { params.append(String(v)) }
                let filter = m.3 == nil ? "" : " AND verse=?"
                result.verses = hits(try db.rows("SELECT \(columns) FROM verses WHERE translation_id=? AND book_id=? AND chapter=?\(filter) ORDER BY position LIMIT ?", params + [String(limit)]))
                return result
            }
        }
        if !prepared.contains(url) {
            if try db.rows("SELECT 1 FROM sqlite_master WHERE name='verse_search'").isEmpty {
                _ = try db.rows("CREATE VIRTUAL TABLE temp.verse_search USING fts5(text,tokenize='unicode61 remove_diacritics 2')")
                _ = try db.rows("INSERT INTO temp.verse_search(rowid,text) SELECT id,text FROM verses")
                _ = try db.rows("CREATE VIRTUAL TABLE temp.vocabulary USING fts5vocab(temp,verse_search,'row')")
            }
            prepared.insert(url)
        }
        result.verses = hits(try db.rows("SELECT book_id,book_name,chapter,verse,v.text FROM verse_search JOIN verses v ON v.id=verse_search.rowid WHERE verse_search MATCH ? AND translation_id=? ORDER BY v.position LIMIT ?", [expression,edition,String(limit)]))
        if area == nil {
            result.entries = try dictionary.rows("SELECT \(fields) FROM lex JOIN entries e ON e.rowid=lex.rowid WHERE lex MATCH ? ORDER BY \(firstOccurrence) LIMIT ?", [expression,String(limit)]).map(Entry.init)
        }
        if result.verses.isEmpty && result.entries.isEmpty && normalized.count >= 4 && normalized.count < 32 && !normalized.contains(" ") {
            let candidates = try db.rows("SELECT term FROM vocabulary WHERE length(term) BETWEEN CAST(? AS INTEGER) AND CAST(? AS INTEGER) ORDER BY doc DESC", [String(normalized.count-1),String(normalized.count+1)])
            result.suggestions = Array(candidates.lazy.map { $0[0] }.filter { near(normalized,$0) }.prefix(5))
        }
        return result
    }
}

enum SearchArea: String, CaseIterable, Identifiable {
    case bible = "Bible", greek = "Greek", hebrew = "Hebrew"
    var id: Self { self }
    var prefix: String { self == .greek ? "G" : "H" }
}
