import Foundation

enum BibleModules {
  static let catalog = ["KJV": "King James Version", "ASV": "American Standard Version"]
  static var directory: URL {
    Journal.directory.appending(path: "Modules", directoryHint: .isDirectory)
  }
  static var installed: [URL] {
    ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil))
      ?? []).filter { $0.pathExtension == "sqlite" }
  }
  struct Source: Decodable {
    struct Book: Decodable {
      struct Chapter: Decodable {
        struct Verse: Decodable {
          let verse: Int
          let text: String
        }
        let chapter: Int
        let verses: [Verse]
      }
      let nr: Int
      let name: String
      let chapters: [Chapter]
    }
    let abbreviation: String
    let books: [Book]
  }
  static func install(_ data: Data, edition: String = "KJV", into directory: URL = directory) throws
  {
    let source = try JSONDecoder().decode(Source.self, from: data)
    let codes =
      "Gen Exod Lev Num Deut Josh Judg Ruth 1Sam 2Sam 1Kgs 2Kgs 1Chr 2Chr Ezra Neh Esth Job Ps Prov Eccl Song Isa Jer Lam Ezek Dan Hos Joel Amos Obad Jonah Mic Nah Hab Zeph Hag Zech Mal Matt Mark Luke John Acts Rom 1Cor 2Cor Gal Eph Phil Col 1Thess 2Thess 1Tim 2Tim Titus Phlm Heb Jas 1Pet 2Pet 1John 2John 3John Jude Rev"
      .components(separatedBy: " ")
    guard catalog[edition] != nil, source.abbreviation.uppercased() == edition,
      source.books.map(\.nr) == Array(1...66)
    else { throw Failure(message: "Ismeretlen modul.") }
    let fm = FileManager.default
    try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    let file = directory.appending(path: UUID().uuidString)
    defer { try? fm.removeItem(at: file) }
    let db = try Database(url: file, create: true)
    _ = try db.rows("CREATE TABLE translations(id TEXT PRIMARY KEY)")
    _ = try db.rows(
      "CREATE TABLE verses(id INTEGER PRIMARY KEY, translation_id TEXT,book_id TEXT,book_name TEXT,chapter INTEGER,verse TEXT,text TEXT,position INTEGER,UNIQUE(translation_id,book_id,chapter,verse))"
    )
    _ = try db.rows("BEGIN")
    _ = try db.rows("INSERT INTO translations VALUES (?)", [edition])
    var count = 0
    for book in source.books {
      for chapter in book.chapters {
        for verse in chapter.verses {
          count += 1
          _ = try db.rows(
            "INSERT INTO verses VALUES(NULL,?,?,?,?,?,?,?)",
            [
              edition, codes[book.nr - 1], book.name, String(chapter.chapter), String(verse.verse),
              verse.text, String(count),
            ])
        }
      }
    }
    guard count == (edition == "KJV" ? 31102 : 31086) else {
      throw Failure(message: "Missing translation module.")
    }
    _ = try db.rows("COMMIT")
    let dest = directory.appending(path: edition + ".sqlite")
    if !fm.fileExists(atPath: dest.path) { try fm.moveItem(at: file, to: dest) }
  }
}
