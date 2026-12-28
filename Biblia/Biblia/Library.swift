import Foundation
import SQLite3

private let englishBookNames: [String: String] = [
    "Gen": "Genesis",
    "Exod": "Exodus",
    "Lev": "Leviticus",
    "Num": "Numbers",
    "Deut": "Deuteronomy",
    "Josh": "Joshua",
    "Judg": "Judges",
    "Ruth": "Ruth",
    "1Sam": "1 Samuel",
    "2Sam": "2 Samuel",
    "1Kgs": "1 Kings",
    "2Kgs": "2 Kings",
    "1Chr": "1 Chronicles",
    "2Chr": "2 Chronicles",
    "Ezra": "Ezra",
    "Neh": "Nehemiah",
    "Esth": "Esther",
    "Job": "Job",
    "Ps": "Psalms",
    "Prov": "Proverbs",
    "Eccl": "Ecclesiastes",
    "Song": "Song of Solomon",
    "Isa": "Isaiah",
    "Jer": "Jeremiah",
    "Lam": "Lamentations",
    "Ezek": "Ezekiel",
    "Dan": "Daniel",
    "Hos": "Hosea",
    "Joel": "Joel",
    "Amos": "Amos",
    "Obad": "Obadiah",
    "Jonah": "Jonah",
    "Mic": "Micah",
    "Nah": "Nahum",
    "Hab": "Habakkuk",
    "Zeph": "Zephaniah",
    "Hag": "Haggai",
    "Zech": "Zechariah",
    "Mal": "Malachi",
    "Matt": "Matthew",
    "Mark": "Mark",
    "Luke": "Luke",
    "John": "John",
    "Acts": "Acts",
    "Rom": "Romans",
    "1Cor": "1 Corinthians",
    "2Cor": "2 Corinthians",
    "Gal": "Galatians",
    "Eph": "Ephesians",
    "Phil": "Philippians",
    "Col": "Colossians",
    "1Thess": "1 Thessalonians",
    "2Thess": "2 Thessalonians",
    "1Tim": "1 Timothy",
    "2Tim": "2 Timothy",
    "Titus": "Titus",
    "Phlm": "Philemon",
    "Heb": "Hebrews",
    "Jas": "James",
    "1Pet": "1 Peter",
    "2Pet": "2 Peter",
    "1John": "1 John",
    "2John": "2 John",
    "3John": "3 John",
    "Jude": "Jude",
    "Rev": "Revelation",
]

struct Passage: Identifiable, Hashable {
    let book: String
    let name: String
    let chapter: Int
    let sourceName: String

    init(book: String, sourceName: String, chapter: Int, edition: String) {
        self.book = book
        self.sourceName = sourceName
        self.chapter = chapter
        switch edition.uppercased() {
        case "KJV", "AKJV", "ASV":
            self.name = englishBookNames[book] ?? sourceName
        default:
            self.name = sourceName
        }
    }

    var id: Self { self }
    var title: String { "\(name) · \(chapter)" }
}

struct Failure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

final class Database {
    let url: URL
    private var handle: OpaquePointer?

    init(url: URL, create: Bool = false) throws {
        self.url = url
        guard sqlite3_open_v2(url.path, &handle, create ? SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE : SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(handle)
            handle = nil
            throw Failure(message: "Database not open.")
        }
    }

    deinit { sqlite3_close(handle) }

    func rows(_ sql: String, _ values: [String] = []) throws -> [[String]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
            throw Failure(message: "The format of the release database cannot be read.")
        }
        defer { sqlite3_finalize(statement) }
        for (i, value) in values.enumerated() {
            guard sqlite3_bind_text(statement, Int32(i + 1), value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK else {
                throw Failure(message: "Malfunction search parameter.")
            }
        }
        var result: [[String]] = []
        var step = sqlite3_step(statement)
        while step == SQLITE_ROW {
            result.append((0..<sqlite3_column_count(statement)).map { column in
                sqlite3_column_text(statement, column).map { String(cString: $0) } ?? ""
            })
            step = sqlite3_step(statement)
        }
        guard step == SQLITE_DONE else { throw Failure(message: "The text is lost.") }
        return result
    }

    func passages(_ edition: String) throws -> [Passage] {
        try rows("""
        SELECT book_id,book_name,chapter FROM verses WHERE translation_id=?
        GROUP BY book_id,book_name,chapter ORDER BY MIN(position)
        """, [edition]).map {
            guard let number = Int($0[2]) else { throw Failure(message: "Wrong chapter number.") }
            return Passage(book: $0[0], sourceName: $0[1], chapter: number, edition: edition)
        }
    }

    func verses(_ edition: String, _ passage: Passage) throws -> [[String]] {
        try rows("SELECT verse,text FROM verses WHERE translation_id=? AND book_id=? AND chapter=? ORDER BY position",
                 [edition, passage.book, String(passage.chapter)])
    }
}
