import Foundation

struct VersePlace: Codable, Hashable, Identifiable {
  var edition: String
  var book: String
  var chapter: Int
  var verse: String
  var id: String { [edition, book, String(chapter), verse].joined(separator: "/") }
  var title: String {
    "\(edition) · \(Passage(book: book, sourceName: book, chapter: chapter, edition: edition).title),\(verse)"
  }
}

struct Ink: Codable, Hashable {
  var start: Int
  var end: Int
  var color: String
  var underline: Bool
}

struct VerseRecord: Codable {
  var bookmark = false
  var comment = ""
  var marks: [Ink] = []
}

struct Journal: Codable {
  var version = 1
  var planDays: [String: Set<Int>]?
  var savedPlans: Set<String>?
  var pausedPlans: Set<String>?
  var planStartDates: [String: Date]?
  var activeDates: Set<String>?
  static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
    let parts = calendar.dateComponents([.year,.month,.day], from:date)
    return String(format:"%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
  }
  func streak(at date: Date = Date(), calendar: Calendar = .current) -> Int {
    let dates = activeDates ?? []
    var day = calendar.startOfDay(for:date)
    if !dates.contains(Self.dayKey(day,calendar:calendar)) {
      guard let yesterday = calendar.date(byAdding:.day,value:-1,to:day) else { return 0 }
      day = yesterday
    }
    var count = 0
    while dates.contains(Self.dayKey(day,calendar:calendar)) {
      count += 1
      guard let previous = calendar.date(byAdding:.day,value:-1,to:day) else { break }
      day = previous
    }
    return count
  }
  var history: [VersePlace] = []
  var records: [String: VerseRecord] = [:]
  static var directory: URL {
    directory(for:UserDefaults.standard.string(forKey:"profiles.selected") ?? "")
  }
  static func directory(for id:String) -> URL {
    let root = URL.applicationSupportDirectory.appending(path: "Reader", directoryHint: .isDirectory)
    guard UUID(uuidString: id) != nil else { return root }
    return root.appending(path: "Profiles").appending(path: id, directoryHint: .isDirectory)
  }
  static var file: URL { directory.appending(path: "journal.json") }
  static var previous: URL { directory.appending(path: "automatic-backup.json") }
  static func read(_ data: Data) throws -> Journal {
    let value = try JSONDecoder().decode(Self.self, from: data)
    guard value.version == 1,
      value.records.values.allSatisfy({
        $0.marks.allSatisfy { $0.start >= 0 && $0.end >= $0.start }
      })
    else { throw Failure(message: "Invalid Save.") }
    return value
  }
  func save(in directory: URL = Self.directory) throws {
    let file = directory.appending(path: "journal.json")
    let previous = directory.appending(path: "automatic-backup.json")
    let fm = FileManager.default
    try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    if fm.fileExists(atPath: file.path) {
      let old = try Data(contentsOf: file)
      if (try? Self.read(old)) != nil { try old.write(to: previous, options: .atomic) }
    }
    try JSONEncoder().encode(self).write(to: file, options: .atomic)
  }
}
