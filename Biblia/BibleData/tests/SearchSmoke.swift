// Compile with Library.swift and Search.swift. Pass the Biblia resource directory.
import Foundation

@main struct SearchSmoke {
    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let url = root.appendingPathComponent("bible.sqlite"), study = root.appendingPathComponent("study.db")
        let db = try Database(url: url)
        let books = try db.passages("KJV")
        func find(_ q: String) async throws -> Matches {
            try await StudySearch.shared.search(q, edition: "KJV", url: url, study: study, books: books, limit: 30)
        }
        for q in ["Jn 3,16","John 3: 16","1 Mose 1: 1","Jn3:16"] {
            let results = try await find(q)
            precondition(results.verses.count == 1, q)
        }
        for q in ["G3056","g 0026","H7225G","agape","ἀγάπη","shalom","שָׁלוֹם"] {
            let results = try await find(q)
            precondition(!results.entries.isEmpty, q)
        }
        for q in ["orok elet","\"eternal life\"","szeretet"] {
            let results = try await find(q)
            precondition(!results.verses.isEmpty, q)
        }
        let typo = try await find("szerettetx")
        let simpleTypo = try await find("szertetet")
        precondition(!simpleTypo.verses.isEmpty || !simpleTypo.suggestions.isEmpty)
        precondition(typo.verses.isEmpty)
        let dict = try Database(url: study)
        for (book, code) in [("Gen","H1254A"),("John","G3056")] {
            let rows = try dict.rows("SELECT e.definition FROM words w JOIN entries e ON w.code=e.code WHERE book=? AND chapter=1 AND verse='1' AND e.code=?", [book,code])
            precondition(!rows.isEmpty && !rows[0][0].isEmpty)
        }
        print("Isel, ejaculation, precise expression, Strong code, syllables, transcription and typing checked.")
    }
}
