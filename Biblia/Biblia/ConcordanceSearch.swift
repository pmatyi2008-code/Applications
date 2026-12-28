import Foundation

struct SearchForm: Equatable {
  var query = ""
  var mode = "All words"
  var distance = 0
  var accents = false
  var allEditions = false
  var scope = ""
  static let oldBooks = "Gen Exod Lev Num Deut Josh Judg Ruth 1Sam 2Sam 1Kgs 2Kgs 1Chr 2Chr Ezra Neh Esth Job Ps Prov Eccl Song Isa Jer Lam Ezek Dan Hos Joel Amos Obad Jonah Mic Nah Hab Zeph Hag Zech Mal".components(separatedBy:" ")
  static let newBooks = "Matt Mark Luke John Acts Rom 1Cor 2Cor Gal Eph Phil Col 1Thess 2Thess 1Tim 2Tim Titus Phlm Heb Jas 1Pet 2Pet 1John 2John 3John Jude Rev".components(separatedBy:" ")
  var scopeBooks: [String] {
    switch scope {
    case "": return []
    case "OT": return Self.oldBooks
    case "NT": return Self.newBooks
    default: return [scope]
    }
  }
}
struct ConcordanceHit: Identifiable {
  let place: VersePlace
  let text: String
  let count: Int
  var id: String { place.id }
}

enum Concordance {
  static func terms(_ text: String, accents: Bool) -> [String] {
    let normalized =
      accents
      ? text.lowercased()
      : text.folding(
        options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "hu"))
    return normalized.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
  }
  static func search(_ form: SearchForm, urls: [String: URL], study: URL, addresses: URL?) throws
    -> [ConcordanceHit]
  {
    let wanted = terms(form.query, accents: form.accents)
    guard !wanted.isEmpty else { return [] }
    var result: [ConcordanceHit] = []
    var units = Set<String>()
    let strong = form.mode == "Strong’s number"
    let addressDB = try addresses.map { try Database(url: $0) }
    if strong {
      let code = form.query.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
      guard let match = code.wholeMatch(of: /^([GH])0*(\d{1,5})([A-Z]?)$/),
        let number = Int(match.2)
      else { throw Failure(message: "Example: G3056 or H7225G") }
      let base = String(match.1) + String(format: "%04d", number)
      let studyDB = try Database(url: study)
      for r in try studyDB.rows(
        "SELECT DISTINCT book,chapter,verse FROM words WHERE code IN (SELECT code FROM entries WHERE "
          + (match.3.isEmpty ? "base=?" : "code=?") + ")", [base + String(match.3)])
      { units.insert(r.joined(separator: "/")) }
    }
    let requested = Set(wanted)
    for edition in urls.keys.sorted() {
      try Task.checkCancellation()
      guard let url = urls[edition] else { continue }
      let books = form.scopeBooks
      let restriction = books.isEmpty ? "" : " AND book_id IN (" + books.map { _ in "?" }.joined(separator:",") + ")"
      let rows = try Database(url: url).rows(
        "SELECT book_id,chapter,verse,text FROM verses WHERE translation_id=?" + restriction + " ORDER BY position",
        [edition] + books)
      var mapped = units
      if strong && edition != "AKJV" {
        mapped = []
        for r in try addressDB?.rows(
          "SELECT a.book,a.chapter,a.verse,b.book,b.chapter,b.verse FROM address a JOIN address b USING(unit) WHERE a.edition='AKJV' AND b.edition=?",
          [edition]) ?? [] where units.contains(r.prefix(3).joined(separator: "/"))
        { mapped.insert(r.suffix(3).joined(separator: "/")) }
      }
      var recent: [(Int, Set<String>)] = []
      var previousBook = ""
      for (index, r) in rows.enumerated() {
        if index.isMultiple(of: 256) { try Task.checkCancellation() }
        let key = r[0] + "/" + r[1]
        if r[0] != previousBook {
          recent.removeAll()
          previousBook = r[0]
        }
        var count = 0
        if strong {
          count = mapped.contains(key + "/" + r[2]) ? 1 : 0
        } else {
          let words = terms(r[3], accents: form.accents)
          if form.mode == "Exact phrase" {
            for i in words.indices where words[i] == wanted[0] && words[i...].starts(with: wanted) {
              count += 1
            }
          } else {
            let matches = words.filter(requested.contains)
            let here = Set(matches)
            recent.removeAll { index - $0.0 > form.distance }
            if !here.isEmpty {
              let covered = recent.reduce(here) { $0.union($1.1) }
              if form.mode == "Any word" || requested.isSubset(of: covered) {
                count = matches.count
              }
              recent.append((index, here))
            }
          }
        }
        if count > 0 {
          result.append(
            ConcordanceHit(
              place: VersePlace(edition: edition, book: r[0], chapter: Int(r[1]) ?? 1, verse: r[2]),
              text: r[3], count: count))
        }
      }
    }
    guard urls.count > 1 else { return result }
    let bookOrder = Dictionary(uniqueKeysWithValues:
      (SearchForm.oldBooks + SearchForm.newBooks).enumerated().map { ($0.element, $0.offset) })
    return result.sorted { lhs, rhs in
      let a = lhs.place, b = rhs.place
      if a.book != b.book {
        return (bookOrder[a.book] ?? Int.max, a.book) < (bookOrder[b.book] ?? Int.max, b.book)
      }
      if a.chapter != b.chapter { return a.chapter < b.chapter }
      let verseOrder = a.verse.compare(b.verse, options: .numeric)
      if verseOrder != .orderedSame { return verseOrder == .orderedAscending }
      return a.edition < b.edition
    }
  }
}
