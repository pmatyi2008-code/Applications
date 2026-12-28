import Foundation

@main struct ReaderFeaturesSmoke {
  static func main() throws {
    let base = URL(fileURLWithPath: CommandLine.arguments[1])
    let urls = [
      "AKJV": base.appending(path: "bible.sqlite"), "KJV": base.appending(path: "bible.sqlite"),
    ]
    let study = base.appending(path: "study.db")
    let cross = base.appending(path: "crossReferences.db")
    func hits(_ query: String, _ mode: String, accents: Bool = false, distance: Int = 0) throws
      -> [ConcordanceHit]
    {
      try Concordance.search(
        SearchForm(
          query: query, mode: mode, distance: distance, accents: accents, allEditions: true),
        urls: urls, study: study, addresses: cross)
    }
    let phrase = try hits("orok elet", "Exact phrase")
    let strict = try hits("orok elet", "Exact phrase", accents: true)
    precondition(!phrase.isEmpty && strict.isEmpty)
    let all = try hits("Initially Light", "All words")
    let nearby = try hits("Initially Light", "All words", distance: 4)
    precondition(nearby.count > all.count)
    let either = try hits("kezdetben beginning", "Any word")
    precondition(Set(either.map(\.place.edition)).count == 2)
    let codes = try hits("G3056", "Strong’s number")
    precondition(
      Set(
        codes.filter { $0.place.book == "John" && $0.place.chapter == 1 && $0.place.verse == "1" }
          .map(\.place.edition)
      ).count == 2)
    for (scope, allowed) in [("John", ["John"]), ("OT", SearchForm.oldBooks), ("NT", SearchForm.newBooks)] {
      let form = SearchForm(query: "Isten", scope: scope)
      let scoped = try Concordance.search(form, urls: ["KJV": urls["KJV"]!], study: study, addresses: cross)
      precondition(!scoped.isEmpty && scoped.allSatisfy { allowed.contains($0.place.book) })
    }
    let legacy = try Journal.read(Data(#"{"version":1,"history":[],"records":{}}"#.utf8))
    precondition(legacy.planDays == nil)
    var journal = legacy
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Budapest")!
    let date = calendar.date(from: DateComponents(year: 2026, month: 3, day: 30))!
    journal.activeDates = ["2026-03-28", "2026-03-29", "2026-03-30"]
    precondition(journal.streak(at: date, calendar: calendar) == 3)
    journal.activeDates?.remove("2026-03-29")
    precondition(journal.streak(at: date, calendar: calendar) == 1)
    journal.planDays = ["psalms-7": [0, 2], "john-21": []]
    let place = codes[0].place
    journal.history = [place]
    journal.records[place.id] = VerseRecord(
      bookmark: true, comment: "Test",
      marks: [Ink(start: 1, end: 3, color: "Blue", underline: true)])
    let restored = try Journal.read(JSONEncoder().encode(journal))
    precondition(
      restored.history == [place]
        && restored.records[place.id]?.marks == journal.records[place.id]?.marks)
    precondition((try? Journal.read(Data("{}".utf8))) == nil)
    let archive = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: archive) }
    try journal.save(in: archive)
    journal.records[place.id]?.comment = "Version 2"
    try journal.save(in: archive)
    let previous = try Journal.read(
      Data(contentsOf: archive.appending(path: "automatic-backup.json")))
    let current = try Journal.read(Data(contentsOf: archive.appending(path: "journal.json")))
    precondition(current.planDays == journal.planDays && previous.planDays == journal.planDays)
    precondition(previous.records[place.id]?.comment == "Test")
    precondition(current.records[place.id]?.comment == "Version 2")
    for path in CommandLine.arguments.dropFirst(2) {
      let edition = path.contains("asv") ? "ASV" : "KJV"
      let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: folder) }
      try BibleModules.install(
        Data(contentsOf: URL(fileURLWithPath: path)), edition: edition, into: folder)
      let db = try Database(url: folder.appending(path: edition + ".sqlite"))
      let books = try db.passages(edition)
      let first = try db.verses(edition, books[0])
      precondition(books.count == 1189 && first.first?[1].contains("In the beginning") == true)
    }
    print(
      "OK: Search modes, vertical space, views, more translations, Strong matching, backup and module imports."
    )
  }
}
