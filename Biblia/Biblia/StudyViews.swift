import SwiftUI
import Translation

struct LookupView: View {
    @Binding var area: SearchArea
    let edition: String
    let database: URL
    let study: Database
    let books: [Passage]
    let jump: (VerseHit,String) -> Void
    let jumpSource: (String,Int,String) -> Void
    @State private var query = ""
    @State private var limit = 25
    @State private var result = Matches()
    @State private var busy = false
    @State private var error: String?
    @AppStorage("lookup.history.v1") private var historyData = Data()
    @State private var drafts: [SearchArea: String] = [:]
    private struct Request: Hashable { let query: String; let limit: Int; let area: SearchArea }
    private var recent: [String: [String]] {
        (try? JSONDecoder().decode([String:[String]].self, from: historyData)) ?? [:]
    }
    private func remember(_ text: String, in scope: SearchArea) {
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        var history = recent
        let prior = history[scope.rawValue, default: []].filter { $0.caseInsensitiveCompare(term) != .orderedSame }
        history[scope.rawValue] = Array(([term] + prior).prefix(40))
        if let data = try? JSONEncoder().encode(history) { historyData = data }
    }

    var body: some View {
        List {
            if query.isEmpty {
                if let terms = recent[area.rawValue], !terms.isEmpty {
                    Section("Recent searches") {
                        ForEach(terms, id: \.self) { term in
                            Button { query = term } label: { Label(term, systemImage: "clock.arrow.circlepath") }
                        }.onDelete { indices in
                            var saved = recent
                            var updated = terms
                            updated.remove(atOffsets: indices)
                            saved[area.rawValue] = updated
                            if let data = try? JSONEncoder().encode(saved) { historyData = data }
                        }
                    }
                }
                Section("Try a search") {
                    ForEach(area == .bible ? ["Jn 3,16", "szeretet", "\"eternal life\""] : (area == .greek ? ["G3056","agape","szeretet"] : ["H7225","shalom","Peace"]), id: \.self) { sample in
                        Button(sample) { query = sample }
                    }
                }
            } else if let error {
                Text(error)
            } else if busy {
                ProgressView("Search…")
            } else {
                let cards = IgeCard.search(query, area: area, limit: limit)
                IgeCardLinks(cards: cards)
                if !result.verses.isEmpty {
                    Section("Verses · " + edition) {
                        ForEach(result.verses) { hit in
                            Button { remember(query, in: area); jump(hit,query) } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("\(hit.passage.title),\(hit.verse)").font(.headline)
                                    Text(hit.text).foregroundStyle(.primary).lineLimit(3)
                                }
                            }
                        }
                    }
                }
                if !result.entries.isEmpty {
                    Section(area == .greek ? "Greek dictionary" : "Hebrew dictionary") {
                        ForEach(result.entries) { entry in
                            NavigationLink { EntryView(entry: entry, db: study, jump: jumpSource) } label: {
                                VStack(alignment: .leading) {
                                    Text(entry.lemma + " · " + entry.title)
                                    Text(entry.id + " · " + entry.roman + (entry.automatic ? " · Machine translation" : "")).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                if cards.count == limit || result.entries.count == limit || result.verses.count == limit {
                    Button("More results") { limit += 50 }
                }
                if cards.isEmpty && result.entries.isEmpty && result.verses.isEmpty {
                    ContentUnavailableView("No matches", systemImage: "magnifyingglass", description: Text("Try a shorter vocabulary or another term."))
                    if !result.suggestions.isEmpty {
                        Section("Did you mean?") {
                            ForEach(result.suggestions, id: \.self) { word in Button(word) { query = word } }
                        }
                    }
                }
            }
        }.navigationTitle("Search")
        .safeAreaInset(edge: .top) {
            Picker("Search in", selection: $area) {
                ForEach(SearchArea.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
            }.pickerStyle(.segmented).padding(.horizontal).padding(.vertical, 6).background(.bar)
        }
        .onSubmit(of: .search) { remember(query, in: area) }
        .onDisappear { remember(query, in: area) }
        .onChange(of: area) { old, new in
            remember(query, in: old)
            drafts[old] = query
            query = drafts[new] ?? ""
            result = Matches()
            limit = 25
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: area == .bible ? "Passage or phrase" : "Meaning, romanization or Strong’s number")
        .autocorrectionDisabled()
        .onChange(of: query) { _,_ in limit = 25 }
        .task(id: Request(query: query, limit: limit, area: area)) {
            busy = true
            error = nil
            do {
                try await Task.sleep(for: .milliseconds(180))
                let matches: Matches
                if area == .bible, query.trimmingCharacters(in:.whitespaces).uppercased().wholeMatch(of:/^[GH]0*\d{1,5}[A-Z]?$/) != nil {
                    let form = SearchForm(query:query,mode:"Strong’s number")
                    let urls = [edition:database], studyURL = study.url, references = Bundle.main.url(forResource:"crossReferences",withExtension:"db")
                    let worker = Task.detached { try Concordance.search(form,urls:urls,study:studyURL,addresses:references) }
                    let found = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                    let names = Dictionary(books.map { ($0.book,$0.sourceName) },uniquingKeysWith:{a,_ in a})
                    matches = Matches(verses:found.prefix(limit).map { h in VerseHit(passage:Passage(book:h.place.book,sourceName:names[h.place.book] ?? h.place.book,chapter:h.place.chapter,edition:edition),verse:h.place.verse,text:h.text) })
                } else {
                    matches = try await StudySearch.shared.search(query, edition: edition, url: database, study: study.url, books: books, limit: limit, area: area)
                }
                try Task.checkCancellation()
                result = matches
                busy = false
                // Keep completed live searches even if iOS suspends the open sheet.
                try await Task.sleep(for: .seconds(1.5))
                try Task.checkCancellation()
                remember(query, in: area)
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription; busy = false }
            }
        }
    }
}

struct VerseStudy: View {
    @AppStorage("source.codes") private var codes = true
    @AppStorage("source.morph") private var morph = true
    let context: WordPanelContext
    private var passage: Passage { context.passage }
    private var verse: String { context.verse }
    private var edition: String { context.edition }
    private var db: Database { context.study }
    var selectedWord = ""
    @State private var words: [[String]] = []
    @State private var hints: [String] = []
    @State private var dictionaryMatches: [Entry] = []
    @State private var error: String?
    @State private var showSameNumber = false
    private var suggestedWords: [[String]] {
        guard context.sourceAddress != nil else { return [] }
        var seen = Set<String>()
        let term = selectedWord.lowercased()
        let matches = words.filter { row in
            guard !row[5].isEmpty, seen.insert(row[5]).inserted else { return false }
            if edition == "AKJV" {
                return row[2].lowercased().split(whereSeparator: { !$0.isLetter }).contains { String($0) == term }
            }
            if hints.contains(row[5]) { return true }
            return row[9].lowercased().split(whereSeparator: { !$0.isLetter }).contains {
                term == $0 || ($0.count >= 4 && term.hasPrefix(String($0)))
            }
        }
        return matches.sorted { (hints.firstIndex(of: $0[5]) ?? 99) < (hints.firstIndex(of: $1[5]) ?? 99) }
    }

    var body: some View {
        List {
            Section {
                Text("\(passage.title),\(verse)").font(.title3.bold())
                if !selectedWord.isEmpty {
                    Text("„" + selectedWord + "”").font(.headline)
                    Text("There is no controlled word connection to this word. Choose from the words of the verse.").font(.footnote)
                }
                if context.sourceAddress == nil {
                    Text("There are no original verbs agreed for this verse.").font(.footnote)
                    Toggle("View Resource Verses of the same numbering", isOn: $showSameNumber)
                }
            }
            if !selectedWord.isEmpty && ["KJV", "AKJV"].contains(edition) {
                let possible = suggestedWords
                if !possible.isEmpty {
                    Section("Possible word links · automatikus javaslat") {
                        ForEach(possible.indices, id: \.self) { i in
                            let e = Entry(Array(possible[i][5...11]))
                            NavigationLink { WordPanel(context: context, word: selectedWord, entry: e) } label: {
                                Text(e.lemma + " · " + e.title + (e.automatic ? " (machine)" : ""))
                            }
                        }
                    }
                }
            }
            if edition == "KJV" { IgeCardLinks(cards: IgeCard.at(passage, verse: verse), context: context) }
            if !dictionaryMatches.isEmpty && suggestedWords.isEmpty {
                Section("Dictionary results · regardless of the word") {
                    ForEach(dictionaryMatches) { e in
                        NavigationLink { WordPanel(context: context, word: selectedWord, entry: e) } label: {
                            Text(e.lemma + " · " + e.title + (e.automatic ? " (machine)" : ""))
                        }
                    }
                }
            }
            Section(showSameNumber ? "Words of the same number of sources" : "Words in this verse") {
                if let error { Text(error) }
                else if words.isEmpty { Text("You don’t have a word for this verse.") }
                ForEach(words.indices, id: \.self) { i in
                    let r = words[i]
                    let entry = Entry(Array(r[5...11]))
                    let label = VStack(alignment: .leading, spacing: 5) {
                        Text(r[0].replacingOccurrences(of: "\\", with: "")).font(.title3)
                        Text(r[1] + " · " + entry.title + (entry.automatic ? " (machine)" : "")).font(.subheadline)
                        Text([codes ? r[5] : "", !morph || r[3].isEmpty ? "" : "Grammar: " + r[3]].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    }
                    if !r[5].isEmpty {
                        NavigationLink { WordPanel(context: context, word: r[0], entry: entry,
                                      token: SourceToken(surface: r[0], code: r[5], roman: r[1], gloss: r[2], morph: r[3])) } label: { label }
                    } else {
                        let token = SourceToken(surface: r[0].replacingOccurrences(of: "\\", with: ""), code: "", roman: r[1], gloss: r[2], morph: r[3])
                        NavigationLink { WordPanel(context: context, word: token.surface, token: token) } label: {
                            VStack(alignment: .leading) {
                                Text(token.surface).font(.title3)
                                Text(token.localizedGloss ?? token.gloss).font(.subheadline)
                            }
                        }
                    }
                }
            }
            Section { context.references }
        }.navigationTitle("Verse study").navigationBarTitleDisplayMode(.inline)
        .task(id: showSameNumber) {
            do {
                words = []
                if ["KJV"].contains(edition), !selectedWord.isEmpty,
                   let url = Bundle.main.url(forResource: "wordCandidates", withExtension: "db") {
                    hints = try Database(url: url).rows("SELECT code FROM candidates WHERE edition=? AND word=? ORDER BY score DESC", [edition, selectedWord.lowercased()]).map { $0[0] }
                    if edition == "KJV" {
                        hints += try db.rows("SELECT code FROM hints WHERE word=? ORDER BY score DESC", [selectedWord.lowercased()]).map { $0[0] }
                    }
                }
                if let address = context.sourceAddress ?? (showSameNumber ? [passage.book, String(passage.chapter), verse] : nil) {
                    words = try db.rows("""
                    SELECT w.surface,w.roman,w.gloss,w.morph,w.code,e.code,e.lemma,e.roman,e.gloss,e.hu,e.definition,e.automatic
                    FROM words w LEFT JOIN entries e ON e.code=w.code
                    WHERE book=? AND chapter=? AND verse=? ORDER BY w.rowid
                    """, address)
                }
                if !selectedWord.isEmpty && suggestedWords.isEmpty {
                    let term = selectedWord.replacingOccurrences(of: "\"", with: "\"\"")
                    dictionaryMatches = try db.rows("""
                        SELECT code,lemma,roman,gloss,hu,definition,automatic
                        FROM lex JOIN entries ON entries.rowid=lex.rowid
                        WHERE lex MATCH ? ORDER BY rank LIMIT 12
                        """, ["\"" + term + "\""]).map(Entry.init)
                }
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct BibleBookNamesKey: EnvironmentKey {
    static let defaultValue: [String: String] = [:]
}

extension EnvironmentValues {
    var bibleBookNames: [String: String] {
        get { self[BibleBookNamesKey.self] }
        set { self[BibleBookNamesKey.self] = newValue }
    }
}

struct EntryView: View {
    @Environment(\.bibleBookNames) private var bookNames
    let entry: Entry
    let db: Database
    let jump: (String,Int,String) -> Void
    @State private var locations: [[String]] = []
    @State private var limit = 25
    @State private var total = 0
    @State private var error: String?
    @State private var translate = false
    @State private var nameKind = ""
    @State private var forms: [String] = []
    @AppStorage("source.pronunciation") private var pronunciation = false
    @State private var kjvForms:[[String]] = []
    @State private var renderings: [[String]] = []
    @State private var related: [Entry] = []
    var body: some View {
        List {
            Section(entry.id.hasPrefix("G") ? "Greek" : "Hebrew / Aramaic") {
                Text(entry.lemma).font(.largeTitle)
                Text(entry.roman).font(.headline)
                if pronunciation { LabeledContent("Pronunciation guide",value:entry.roman) }
            }
            IgeCardLinks(cards: IgeCard.related(to: entry.id))
            Section(nameKind.isEmpty ? "Glosses" : nameKind + " · Names") {
                ForEach(WordSenseNote.byCode[entry.id]?.meanings ?? (forms.isEmpty ? [entry.title] : forms), id: \.self) { form in Text(form) }
                if let note = WordSenseNote.byCode[entry.id] { Text(note.note) }
                if entry.automatic { Text("Translated gloss").font(.caption).foregroundStyle(.secondary) }
            }
            TranslationExamples(code: entry.id)
            NameMeaning(id: "code/" + entry.id)
            if !related.isEmpty {
                Section("Other senses") {
                    ForEach(related) { sense in
                        NavigationLink { EntryView(entry: sense, db: db, jump: jump) } label: {
                            VStack(alignment: .leading) {
                                Text(sense.title)
                                Text(sense.id + (sense.automatic ? " · Translated gloss" : "")).font(.caption)
                            }
                        }
                    }
                }
            }
            DisclosureGroup("Translation equivalents and frequencies") {
                let verified = kjvLinks.values.flatMap { $0.filter { $0.value == entry.id }.map(\.key) }
                if !verified.isEmpty { Text("KJV · " + Set(verified).sorted().joined(separator:", ")) }
                if !kjvForms.isEmpty { Text("KJV · " + kjvForms.map { $0[0] + " (" + $0[1] + ")" }.joined(separator:", ")) }
                ForEach(renderings,id: \.self) { r in LabeledContent(r[0],value:r[1]) }
            }
            DisclosureGroup("English definition") {
                Text(entry.gloss).font(.headline)
                Text(entry.definition).textSelection(.enabled)
                if #available(iOS 17.4, *) {
                    Button("Translate with iOS") { translate = true }
                        .translationPresentation(isPresented: $translate, text: entry.definition)
                }
            }
            Section("Presence of curls · \(total)") {
                if let error { Text(error) }
                if locations.isEmpty && error == nil { Text("There is no marked occurrence for this report in the selected text.") }
                ForEach(locations.indices, id: \.self) { i in
                    let loc = locations[i]
                    Button { jump(loc[0], Int(loc[1]) ?? 1, loc[2]) } label: {
                        HStack { Text("\(bookNames[loc[0]] ?? loc[0]) \(loc[1]),\(loc[2])"); Spacer(); Text("AKJV").font(.caption) }
                    }
                }
                if total > locations.count { Button("More passages") { limit += 50 } }
            }
        }.navigationTitle(entry.id).navigationBarTitleDisplayMode(.inline)
        .task(id: limit) {
            do {
                if let detail = try db.rows("SELECT kind,forms,note,sense_group FROM details WHERE code=?", [entry.id]).first {
                    nameKind = detail[0]
                    forms = detail[1].components(separatedBy: "; ").filter { !$0.isEmpty }
                    if !detail[3].isEmpty {
                        related = try db.rows("""
                            SELECT e.code,e.lemma,e.roman,e.gloss,e.hu,e.definition,e.automatic
                            FROM details d JOIN entries e USING(code)
                            WHERE d.sense_group=? AND d.code<>? AND d.kind='' ORDER BY e.code
                            """, [detail[3],entry.id]).map(Entry.init)
                    } else { related = [] }
                }
                if let url = Bundle.main.url(forResource:"kjvStudy",withExtension:"db"), let base = try db.rows("SELECT base FROM entries WHERE code=?",[entry.id]).first?.first {
                    kjvForms = try Database(url:url).rows("SELECT word,sum(frequency) AS n FROM alignment WHERE base=? GROUP BY word ORDER BY n DESC,word",[base])
                }
                renderings = try db.rows("SELECT gloss, count(*) FROM words WHERE code=? AND gloss<>'' GROUP BY gloss ORDER BY count(*) DESC,gloss",[entry.id])
                let group = " FROM words WHERE code=? GROUP BY book,chapter,verse"
                total = Int(try db.rows("SELECT count(*) FROM (SELECT 1" + group + ")",[entry.id]).first?.first ?? "") ?? 0
                locations = try db.rows("SELECT book,chapter,verse" + group + " ORDER BY min(rowid) LIMIT ?", [entry.id,String(limit)])
            } catch { self.error = error.localizedDescription }
        }
    }
}
