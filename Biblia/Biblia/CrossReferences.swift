import SwiftUI

struct CrossReferences: View {
    let passage: Passage
    let verse: String
    let edition: String
    let reader: Database
    let open: (Passage, String) -> Void

    private struct Match: Identifiable {
        let passage: Passage
        let verse: String
        let title: String
        let preview: String
        var id: String { title }
    }

    @State private var matches: [Match] = []
    @State private var message: String?

    @Environment(\.colorScheme) private var scheme
    @State private var sourceText = ""

    private var referenceColor: Color {
        scheme == .dark ? Color(red: 0.55, green: 0.85, blue: 0.54) : Color(red: 0.08, green: 0.4, blue: 0.12)
    }

    var body: some View {
        List {
            Section {
                Text(sourceText).font(.system(.body, design: .serif))
            } header: {
                Text(passage.title + "," + verse)
            }
            Section("Related verses") {
                if let message { Text(message) }
                else if matches.isEmpty { ProgressView() }
                ForEach(matches) { item in
                    Button { open(item.passage, item.verse) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.title).font(.headline).foregroundStyle(referenceColor)
                            Text(item.preview).font(.system(.body, design: .serif))
                                .foregroundStyle(.primary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle()).padding(.vertical, 4)
                    }
                }
            }
        }.listStyle(.plain)
        .background(Color(.systemBackground))
        .buttonStyle(.plain)
        .navigationTitle("Cross-references")
        .navigationBarTitleDisplayMode(.inline)
        .task { load() }
    }

    private func load() {
        do {
            guard let url = Bundle.main.url(forResource: "crossReferences", withExtension: "db") else {
                throw Failure(message: "The database of cross-references is missing.")
            }
            sourceText = try reader.rows("SELECT text FROM verses WHERE translation_id=? AND book_id=? AND chapter=? AND verse=?",
                                         [edition, passage.book, String(passage.chapter), verse]).first?.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let index = try Database(url: url)
            guard let source = try index.rows("""
                SELECT unit FROM address WHERE edition=? AND book=? AND chapter=? AND verse=?
                """, [edition, passage.book, String(passage.chapter), verse]).first else {
                message = "There is no numbering matching this verse in this edition."
                return
            }
            let rows = try index.rows("""
                SELECT a.book,a.chapter,a.verse,b.book,b.chapter,b.verse
                FROM link l JOIN address a ON a.edition=? AND a.unit=l.start
                JOIN address b ON b.edition=a.edition AND b.unit=l.finish AND b.run=a.run
                WHERE l.source=? ORDER BY l.votes DESC,l.start,l.finish
                """, [edition, source[0]])
            matches = try rows.compactMap { row in
                guard let chapter = Int(row[1]), let first = try reader.rows("""
                    SELECT book_name,text FROM verses WHERE translation_id=? AND book_id=? AND chapter=? AND verse=?
                    """, [edition, row[0], row[1], row[2]]).first else { return nil }
                let target = Passage(book: row[0], sourceName: first[0], chapter: chapter, edition: edition)
                var title = "\(target.name) \(chapter),\(row[2])"
                if row[0] != row[3] {
                    let name = try reader.rows("SELECT book_name FROM verses WHERE translation_id=? AND book_id=? LIMIT 1", [edition, row[3]]).first
                    guard let name, let endChapter = Int(row[4]) else { return nil }
                    let end = Passage(book: row[3], sourceName: name[0], chapter: endChapter, edition: edition)
                    title += " – \(end.name) \(endChapter),\(row[5])"
                } else if row[1] != row[4] {
                    title += "–\(row[4]),\(row[5])"
                } else if row[2] != row[5] {
                    title += "–\(row[5])"
                }
                return Match(passage: target, verse: row[2], title: title, preview: first[1].trimmingCharacters(in: .whitespacesAndNewlines))
            }
            
            message = matches.isEmpty ? "There is no cross-reference to this verse in this edition." : nil
        } catch { message = error.localizedDescription }
    }
}
