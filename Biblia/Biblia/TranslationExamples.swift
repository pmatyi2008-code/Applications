import SwiftUI

/// Examples are grouped by base Strong number, including its STEP subsenses.
struct TranslationExamples: View {
    let code: String
    @State private var examples: [Example] = []
    private static let index = Bundle.main.url(forResource: "translationExamples", withExtension: "db")
        .flatMap { try? Database(url: $0) }
    private static let bible = Bundle.main.url(forResource: "bible", withExtension: "sqlite")
        .flatMap { try? Database(url: $0) }

    private struct Example: Identifiable {
        let form, reference, verseText, explanation: String
        var id: String { form }
    }

    private func load() -> [Example] {
        guard let language = code.first, "GH".contains(language) else { return [] }
        let suffix = code.dropFirst()
        let digits = suffix.prefix(while: { $0.isNumber })
        guard suffix.dropFirst(digits.count).allSatisfy({ $0.isLetter }),
              let number = Int(digits), number > 0 else { return [] }
        let base = String(language) + String(format: "%04d", number)
        let rows = try? Self.index?.rows("SELECT form,book,chapter,verse,explanation FROM examples WHERE base=? ORDER BY rank", [base])
        return (rows ?? []).compactMap { row in
            guard let chapter = Int(row[2]),
                  let verse = try? Self.bible?.rows("SELECT trim(text) FROM verses WHERE translation_id='KJV' AND book_id=? AND chapter=? AND verse=?", [row[1],row[2],row[3]]).first?.first else { return nil }
            let passage = Passage(book: row[1], sourceName: row[1], chapter: chapter, edition: "KJV")
            return Example(form: row[0], reference: "\(passage.name) \(chapter),\(row[3])", verseText: verse, explanation: row[4])
        }
    }

    private func row(_ example: Example) -> some View {
        DisclosureGroup {
            Text(example.verseText).font(.system(.body, design: .serif)).textSelection(.enabled)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(example.form).font(.headline)
                if !example.explanation.isEmpty { Text(example.explanation).foregroundStyle(.primary) }
                Text(example.reference).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    var body: some View {
        Group {
            if !examples.isEmpty {
                NavigationLink {
                    List(examples) { example in row(example) }
                        .navigationTitle("Translation examples")
                        .navigationBarTitleDisplayMode(.inline)
                } label: {
                    Label("Translation examples", systemImage: "book.pages")
                }
            }
            if let language = code.first, language == "G" || language == "H" {
                let url = language == "G"
                    ? "https://bibliatanulmanyozas.bibliatarsulat.hu/ujszovetsegiszomutato_index.html"
                    : "https://bibliatanulmanyozas.bibliatarsulat.hu/oszovetsegiszomutato_index.html"
                if let destination = URL(string: url) {
                    Link(destination: destination) {
                        Label("Biblical Association · online word pointer", systemImage: "safari")
                    }
                }
            }
        }.task(id: code) { examples = load() }
    }
}
