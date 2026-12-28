import SwiftUI

struct WordPanelContext {
    let passage: Passage
    let verse: String
    let edition: String
    let reader: Database
    let study: Database
    let sourceAddress: [String]?
    let jump: (String, Int, String) -> Void
    let open: (Passage, String) -> Void
    let close: () -> Void

    var references: some View {
        NavigationLink {
            CrossReferences(passage: passage, verse: verse, edition: edition, reader: reader, open: open)
        } label: {
            Label("Cross-references", systemImage: "link")
        }
    }
}

struct WordPanel: View {
    let context: WordPanelContext
    let word: String
    var card: IgeCard?
    var entry: Entry?
    var token: SourceToken?
    @State private var adjacent: Entry?
    @State private var copied = false
    @AppStorage("source.morph") private var showMorphology = true

    private var shownCard: IgeCard? { adjacent == nil ? card : nil }
    private var shownEntry: Entry? { adjacent ?? entry }
    private var code: String { shownCard?.codes ?? shownEntry?.id ?? token?.code ?? "" }
    private var original: String { shownCard?.original ?? shownEntry?.lemma ?? token?.surface ?? "" }
    private var roman: String { shownCard?.roman ?? shownEntry?.roman ?? token?.roman ?? "" }
    private var greek: Bool {
        if let card = shownCard { return card.language == "G" }
        return code.hasPrefix("G") || original.unicodeScalars.contains { (0x370...0x3ff).contains($0.value) || (0x1f00...0x1fff).contains($0.value) }
    }
    private var label: String { adjacent?.lemma ?? word }
    private struct Definition: Identifiable {
        let original, roman: String
        let meanings: [String]
        let etymology: String?
        let source: String
        var id: String { source }
    }

    private var definitions: [Definition] {
        if let card = shownCard {
            return [Definition(original: card.original, roman: card.roman, meanings: [card.meaning],
                               etymology: nil, source: "Word dictionary")]
        }
        if let entry = shownEntry {
            if let note = WordSenseNote.byCode[entry.id] {
                return [Definition(original: entry.lemma, roman: entry.roman, meanings: note.meanings,
                                   etymology: nil, source: "Dictionary · Based on STEPBible")]
            }
            let forms = (try? context.study.rows("SELECT forms FROM details WHERE code=?", [entry.id]))?.first?.first ?? ""
            return [Definition(original: entry.lemma, roman: entry.roman,
                               meanings: forms.isEmpty ? [entry.title] : forms.components(separatedBy: "; "),
                               etymology: nil, source: entry.automatic ? "STEPBible · machine translation" : "STEPBible")]
        }
        return [Definition(original: original, roman: roman, meanings: [token?.localizedGloss ?? token?.gloss ?? ""],
                           etymology: nil, source: "STEPBible")]
    }

    // For a card with a single Strong number, use the padded STEP base for browsing.
    private var cursor: String? {
        if let entry = shownEntry { return entry.id }
        guard let first = code.first, "GH".contains(first), let n = Int(code.dropFirst()) else { return nil }
        return String(first) + String(format: "%04d", n)
    }
    private func neighbor(forward: Bool) -> Entry? {
        guard let cursor else { return nil }
        let order = forward ? "> ? ORDER BY code ASC" : "< ? ORDER BY code DESC"
        let row = try? context.study.rows("SELECT code,lemma,roman,gloss,hu,definition,automatic FROM entries WHERE code LIKE ? AND code " + order + " LIMIT 1", [String(cursor.prefix(1)) + "%", cursor]).first
        return row.map(Entry.init)
    }
    private func arrow(_ forward: Bool) -> some View {
        let next = neighbor(forward: forward)
        return Button {
            adjacent = next
            copied = false
        } label: {
            Image(systemName: forward ? "chevron.right" : "chevron.left").frame(minWidth: 36, minHeight: 44)
        }.disabled(next == nil).accessibilityLabel(forward ? "Next article" : "Previous article")
    }

    private func copy(_ articles: [Definition]) {
        var lines = [label, code]
        for article in articles {
            lines.append(contentsOf: [article.original, article.roman])
            lines.append(contentsOf: article.meanings)
            if let etymology = article.etymology { lines.append("Etimology: " + etymology) }
            if let card = shownCard { lines.append(contentsOf: [card.note, card.parallel, card.parallelRoman, card.parallelCodes]) }
            lines.append(article.source)
        }
        if shownCard == nil, let entry = shownEntry, let note = WordSenseNote.byCode[entry.id] { lines.append(note.note) }
        UIPasteboard.general.string = lines.filter { !$0.isEmpty }.joined(separator: "\n")
        copied = true
    }

    var body: some View {
        let articles = definitions
        List {
            Section {
                HStack {
                    Text(label).font(.title3.bold())
                    Spacer()
                    if !code.isEmpty {
                        arrow(false)
                        Text(code).font(.subheadline.monospacedDigit())
                        arrow(true)
                    }
                }.buttonStyle(.borderless)
            }
            ForEach(articles) { article in
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(article.original).font(.system(.title, design: .serif))
                        if !article.roman.isEmpty { Text(article.roman).foregroundStyle(.secondary) }
                    }
                    ForEach(article.meanings.indices, id: \.self) { i in
                        Text((article.meanings.count > 1 ? "\(i + 1). " : "") + article.meanings[i])
                    }
                    if shownCard == nil, let entry = shownEntry, let note = WordSenseNote.byCode[entry.id] {
                        Text(note.note)
                    }
                    if let etymology = article.etymology { LabeledContent("Etimology", value: etymology) }
                    if let card = shownCard {
                        if !card.note.isEmpty { Text(card.note) }
                        if !card.parallel.isEmpty {
                            LabeledContent(greek ? "Hebrew appropriate" : "Greek compliant",
                                value: [card.parallel, card.parallelRoman, card.parallelCodes].filter { !$0.isEmpty }.joined(separator: " · "))
                        }
                    }
                    if let token, adjacent == nil {
                        LabeledContent("Alak a versben", value: token.surface)
                        if !token.roman.isEmpty { LabeledContent("Transcription of shape", value: token.roman) }
                        if showMorphology && !token.morph.isEmpty {
                            Text(token.grammar)
                            if token.grammar != token.morph { Text(token.morph).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                } footer: { Text(article.source) }
            }
            if let card = shownCard {
                NameMeaning(id: "card/" + card.id)
            } else if let entry = shownEntry {
                NameMeaning(id: "code/" + entry.id)
            }
            TranslationExamples(code: code)
            if let entry = shownEntry {
                let articles = IgeCard.related(to: entry.id).filter { $0.id != shownCard?.id && $0.codes.split(whereSeparator: { $0 == "·" }).count == 1 }
                IgeCardLinks(cards: articles)
                if !entry.definition.isEmpty {
                    DisclosureGroup("Detailed definition · STEPBible (angol)") { Text(entry.definition).textSelection(.enabled) }
                }
                NavigationLink("Detailed Strong Word and Events") {
                    EntryView(entry: entry, db: context.study, jump: context.jump)
                }
            }
            Section { context.references } footer: { Text(context.passage.title + "," + context.verse) }
        }
        .id(adjacent?.id)
        .navigationTitle(greek ? "Old Greek" : "Hebrew / Aramaic")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { copy(articles) } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc") }
                    .accessibilityLabel("Copying article")
                Button("Close", action: context.close)
            }
        }
    }
}
