import SwiftUI

@main
struct BibliaApp: App {
    @AppStorage(LocalProfiles.selection) private var profile = ""
    var body: some Scene {
        WindowGroup {
            ProfileReader().defaultAppStorage(LocalProfiles.store(profile)).id(profile)
        }
    }
}

private struct ProfileReader: View {
    @AppStorage("interface.language") private var language = "en"
    var body: some View { Reader().environment(\.locale, Locale(identifier: language)) }
}

private let editionNames = ["KJV": "King James Version", "AKJV": "American King James Version"]
private let accent = Color(red: 0.19, green: 0.40, blue: 0.62)

struct Reader: View {
    @AppStorage("edition") private var edition = "KJV"
    @AppStorage("book") private var savedBook = "Gen"
    @AppStorage("chapter") private var savedChapter = 1
    @State private var databases: [String: Database] = [:]
    @State private var displayNames: [String: String] = [:]
    @State private var loadedEdition = ""
    @State private var passages: [Passage] = []
    @State private var current: Passage?
    @State private var verses: [[String]] = []
    @State private var sheet: Panel?
    @State private var error: String?
    @State private var study: Database?
    @State private var missingSource = false
    @State private var inspected = ""
    @State private var tapped = ""
    @State private var igeMarks: [String: [IgeCard.Mark]] = [:]
    @State private var tappedCard: IgeCard?
    @State private var linkedEntry: Entry?
    @State private var searchArea = SearchArea.bible
    @AppStorage("parallelWords") private var parallelWords = false
    @State private var unmapped: SourceToken?
    @State private var inspectedToken: SourceToken?
    @State private var sourceNotes: [String:String] = [:]
    @State private var kjvTools: Database?
    @State private var sourceAddresses: [String: [String]] = [:]
    @State private var sourceLines: [String: [SourceToken]] = [:]
    @State private var targetVerse: String?
    @State private var scrollRequest = UUID()
    @State private var largeType = false
    @AppStorage("reader.appearance") private var appearance = "system"
    @State private var journal = Journal()
    @StateObject private var firstSearch = SearchSession()
    @StateObject private var secondSearch = SearchSession()
    @State private var panelIndex = 0
    @State private var searchTerms: [String] = []
    @State private var searchAccents = false
    @State private var compareRows: [String:String] = [:]
    @AppStorage("reader.compare") private var compare = ""
    @AppStorage("reader.layout") private var layout = "Rows"
    @AppStorage("reader.reverse") private var reverse = false
    @AppStorage("reader.headings") private var headings = true
    @AppStorage("reader.notes") private var notes = false
    @AppStorage("reader.links") private var links = false
    @AppStorage("reader.awake") private var awake = false
    @AppStorage("interface.language") private var language = "en"
    @State private var fullscreen = false
    @State private var autoScroll = false
    @State private var message: String?
    @Environment(\.scenePhase) private var phase
    private var preferredScheme: ColorScheme? {
        switch appearance {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }
    enum Panel: String, Identifiable {
        case books, editions, lookup, study, verses, tools, concordance, annotation, references
        var id: Self { self }
    }

    private var navigation: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let current {
                        Text(current.name).font(.system(.largeTitle, design: .serif, weight: .semibold))
                        Button { sheet = .verses } label: {
                            Label("\(current.chapter) · Choose a verse", systemImage: "list.number")
                        }.font(.headline)
                        if parallelWords { Text("Original text").font(.caption).foregroundStyle(.secondary) }
                        Divider()
                        VStack(alignment: .leading, spacing: parallelWords ? 10 : 0) {
                        ForEach(ReadingParagraph.make(verses, target: targetVerse, interlinear: parallelWords || !compare.isEmpty || links || notes, starts: headings ? Set(verses.compactMap { row in ReadingAid.sections["\(current.book).\(current.chapter).\(row[0])"] == nil ? nil : row[0] }) : [])) { paragraph in
                            VStack(alignment: .leading, spacing: 6) {
                                let key = "\(current.book).\(current.chapter).\(paragraph.id)"
                                if headings, let heading = ReadingAid.sections[key] { Text(LocalizedStringKey(heading)).font(.headline).padding(.top, 10) }
                                let primary = ParagraphText(paragraph: paragraph, large: largeType, highlighted: targetVerse, inspect: { verse,word,cardID in

                                    if let word {
                                        let key = "\(current.book).\(current.chapter).\(verse)"
                                        let code = linkedWordCode(edition: edition, verseKey: key, word: word)
                                        inspect(word, verse: verse, code: code, cardID: cardID)
                                    } else {
                                        unmapped = nil
                                        inspectedToken = nil
                                        tappedCard = nil
                                        tapped = ""
                                        linkedEntry = nil
                                        inspected = verse
                                        sheet = .study
                                    }
                                }, igeMarks: igeMarks, marks: Dictionary(uniqueKeysWithValues: paragraph.rows.map { row in (row[0],journal.records[place(current,row[0]).id]?.marks ?? []) }), terms: searchTerms, accents: searchAccents, annotate: { number in inspected = number; sheet = .annotation })
                                if !compare.isEmpty && compare != edition {
                                    let alternate = VStack(alignment:.leading) { Text(compare).font(.caption.bold()); Text(compareRows[paragraph.id] ?? "—").font(.system(.body,design:.serif)) }
                                    let main = VStack(alignment:.leading) { Text(edition).font(.caption.bold()); primary }
                                    let axis: AnyLayout = layout == "Columns" ? AnyLayout(HStackLayout(alignment:.top)) : AnyLayout(VStackLayout(alignment:.leading))
                                    axis { if reverse { alternate.frame(maxWidth:.infinity,alignment:.leading); main.frame(maxWidth:.infinity,alignment:.leading) } else { main.frame(maxWidth:.infinity,alignment:.leading); alternate.frame(maxWidth:.infinity,alignment:.leading) } }
                                } else { primary }
                                if notes, let note = ReadingAid.notes[key] { Text(note).font(.footnote).foregroundStyle(.secondary) }
                                if notes, let note = sourceNotes[paragraph.id] { Text(note).font(.footnote).foregroundStyle(.secondary) }
                                if links { Button { inspected = paragraph.id; sheet = .references } label: { Label("Related verses",systemImage:"link").font(.caption) } }
                                if parallelWords, let tokens = sourceLines[paragraph.id] {
                                    SourceLine(tokens: tokens) { token in
                                        if token.code.isEmpty {
                                            unmapped = token
                                            inspected = paragraph.id
                                            sheet = .study
                                        } else { inspect(token.surface, verse: paragraph.id, code: token.code, token: token) }
                                    }
                                }
                            }.id(paragraph.id)
                        }
                        }
                    } else if let error {
                        ContentUnavailableView("Reading error", systemImage: "book.closed", description: Text(error))
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(22)
                .background(ChapterGestures(playing: autoScroll && phase == .active && sheet == nil && !verses.isEmpty, turn: move) {
                    if current == passages.last { autoScroll = false } else { move(1) }
                })
            }
            .scrollBounceBehavior(.always, axes: .vertical)
            .accessibilityAction(named: "Next chapter") { move(1) }
            .accessibilityAction(named: "Previous chapter") { move(-1) }
            .id(current)
            .task(id: scrollRequest) {
                if let targetVerse {
                    await Task.yield()
                    proxy.scrollTo(targetVerse, anchor: .center)
                }
            }
            }
            .background(Color(.systemBackground))
            .navigationTitle("Bible").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { sheet = .books } label: { Label("Books", systemImage: "book").labelStyle(.titleAndIcon) }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { searchArea = .bible; sheet = .lookup } label: { Label("Search and dictionary", systemImage: "magnifyingglass") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Appearance", selection: $appearance) {
                            Label("System", systemImage: "circle.lefthalf.filled").tag("system")
                            Label("Light", systemImage: "sun.max").tag("light")
                            Label("Dark", systemImage: "moon").tag("dark")
                        }
                        Button("Reader tools") { sheet = .tools }
                        Button("Advanced search") { sheet = .concordance }
                        Toggle("Full screen",isOn:$fullscreen)
                        Toggle("Auto-scroll",isOn:$autoScroll)
                        Toggle("Larger text", isOn: $largeType)
                    } label: { Label("Reading settings", systemImage: "textformat.size") }
                }
            }
            .toolbarBackground(Color(red: 0.12, green: 0.23, blue: 0.36), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                if !fullscreen { HStack {
                    Button { sheet = .editions } label: { Label(edition, systemImage: "books.vertical") }
                    Spacer()
                    Button { parallelWords.toggle() } label: {
                        Label("Original", systemImage: parallelWords ? "checkmark.square.fill" : "square.split.2x1")
                    }.accessibilityValue(parallelWords ? "On" : "Off")
                    Spacer()
                    Button { searchArea = .greek; sheet = .lookup } label: { Label("Dictionary", systemImage: "character.book.closed") }
                }.font(.subheadline.weight(.semibold)).padding(.horizontal).frame(minHeight: 44)
                .background(Color(.secondarySystemBackground)).overlay(alignment: .bottom) { Divider() } }
            }
            .toolbar(fullscreen ? .hidden : .visible, for:.navigationBar)
            .overlay(alignment:.bottomTrailing) {
                if fullscreen { Button { fullscreen = false } label: { Image(systemName:"arrow.down.right.and.arrow.up.left").padding(12) }.background(.regularMaterial,in:Circle()).padding().accessibilityLabel("Exit") }
            }
            .safeAreaInset(edge:.bottom) {
                if !fullscreen { HStack {
                    Button { move(-1) } label: { Label("Previous",systemImage:"chevron.left") }.disabled(current == passages.first)
                    Spacer()
                    Button { sheet = .tools } label: { Label("Tools",systemImage:"slider.horizontal.3") }
                    Spacer()
                    Button { move(1) } label: { Label("Next",systemImage:"chevron.right") }.disabled(current == passages.last)
                }.padding(.horizontal).frame(minHeight:44).background(.bar) }
            }
        }
    }

    var body: some View {
        navigation.tint(accent).statusBarHidden(fullscreen)
        .onReceive(NotificationCenter.default.publisher(for:.archiveApplied)) { _ in
            do {
                journal = try Journal.read(Data(contentsOf:Journal.file))
                if databases[edition] != nil, loadedEdition != edition || current?.book != savedBook || current?.chapter != savedChapter {
                    select(edition)
                }
            } catch { message = error.localizedDescription }
        }
        .task(id:phase) {
            guard LocalProfiles.store(LocalProfiles.current).string(forKey:"account.email") != nil else {return}
            repeat {
                await ReadingReplica.shared.refresh()
                guard phase == .active else {return}
                do { try await Task.sleep(for:.seconds(8)) } catch {return}
            } while !Task.isCancelled
        }
        .onChange(of: awake, initial:true) { _,value in UIApplication.shared.isIdleTimerDisabled = value && phase == .active }
         .onChange(of: phase) { _,value in
            UIApplication.shared.isIdleTimerDisabled = awake && value == .active
            if value == .active { recordActivity() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            if phase == .active { recordActivity() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .profilePreferencesRestored)) { _ in
            Task { try? await ReadingReminders.schedule(activePlan:hasActivePlan) }
        }
        .task(id: hasActivePlan) { try? await ReadingReminders.schedule(activePlan: hasActivePlan) }
        .task(id: journal.planDays) {
            guard !databases.isEmpty else { return }
            let host = Community.host
            let token = Community.token(host)
            guard !token.isEmpty else { return }
            for plan in ReadingPlan.catalog {
                guard !Task.isCancelled else { return }
                let count = (journal.planDays?[plan.id] ?? []).intersection(plan.days.indices).count
                _ = try? await Community.call("sync", host:host, token:token, body:["plan":plan.id,"done":count])
            }
        }
        .onChange(of: compare) { _,_ in refreshComparison() }
        .alert("Reader",isPresented:Binding(get:{message != nil},set:{ if !$0 { message = nil } })) { Button("OK") {} } message:{ Text(message ?? "") }
        .alert("Verse numbering differs", isPresented: $missingSource) {
            Button("OK", role: .cancel) {}
        } message: { Text("There is no matching verse number in the AKJV.") }
        .onAppear { if databases.isEmpty {
            if FileManager.default.fileExists(atPath:Journal.file.path) {
                do { journal = try Journal.read(Data(contentsOf:Journal.file)) } catch { message = error.localizedDescription }
            }
            loadLibrary()
            recordActivity()
        } }
        .sheet(item: $sheet) { panel in
            NavigationStack {
                if panel == .tools { toolsView }
                else if panel == .concordance, let study {
                    VStack {
                        Picker("Search panel",selection:$panelIndex) { Text("Search I").tag(0); Text("Search II").tag(1) }.pickerStyle(.segmented).padding(.horizontal)
                        ConcordancePanel(session:panelIndex == 0 ? firstSearch : secondSearch,urls:databases.mapValues(\.url),edition:edition,study:study.url) { place,terms,accents in
                            visit(place); searchTerms = terms; searchAccents = accents
                        }.id(panelIndex)

                    }.navigationTitle("Advanced search")
                } else if panel == .references, let current, let db = databases[edition] {
                    CrossReferences(passage:current,verse:inspected,edition:edition,reader:db) { p,v in open(p,verse:v); sheet = nil }
                } else if panel == .annotation, let current, let row = verses.first(where:{$0[0] == inspected}) {
                    let location = place(current,inspected)
                    AnnotationEditor(place:location,text:row[1],record:journal.records[location.id] ?? VerseRecord()) { record in
                        journal.records[location.id] = record; persist()
                    }
                } else if panel == .lookup, let study, let db = databases[edition] {
                    LookupView(area: $searchArea, edition: edition, database: db.url, study: study, books: passages, jump: { hit,query in
                        open(hit.passage, verse: hit.verse)
                        searchTerms = Concordance.terms(query,accents:false); searchAccents = false
                        sheet = nil
                    }, jumpSource: jumpSource)
                } else if panel == .study, let current, let study, let reader = databases[edition] {
                    let context = WordPanelContext(passage: current, verse: inspected, edition: edition, reader: reader,
                                                   study: study, sourceAddress: sourceAddresses[inspected], jump: jumpSource, open: { passage, verse in
                        open(passage, verse: verse)
                        sheet = nil
                    }, close: { sheet = nil })
                    if unmapped != nil || tappedCard != nil || linkedEntry != nil {
                        WordPanel(context: context, word: unmapped?.surface ?? tapped, card: unmapped == nil ? tappedCard : nil,
                                  entry: unmapped == nil ? linkedEntry : nil, token: unmapped ?? inspectedToken)
                    } else {
                        VerseStudy(context: context, selectedWord: tapped)
                    }
                } else if panel == .verses, let current {
                    VersePicker(passage: current, load: { verses }) { verse in
                        open(current, verse: verse)
                        sheet = nil
                    }
                } else if panel == .books {
                    BookPicker(passages: passages) { passage in
                        open(passage)
                        sheet = nil
                    }
                } else {
                    List {
                        Section("Available offline") {
                            ForEach(databases.keys.sorted(), id: \.self) { id in
                                Button { select(id); sheet = nil } label: {
                                    HStack { Text(editionNames[id] ?? id); Spacer(); if id == edition { Image(systemName: "checkmark") } }
                                }
                            }
                        }
                    }.navigationTitle("Translations")
                }
            }.environment(\.bibleBookNames, displayNames).preferredColorScheme(preferredScheme).tint(accent).presentationDetents(panel == .study ? [.fraction(0.84), .large] : [.large]).presentationDragIndicator(.visible)
        }
        .preferredColorScheme(preferredScheme)
    }

    private func inspect(_ word: String, verse: String, code: String?, cardID: String? = nil, token: SourceToken? = nil) {
        inspectedToken = token
        tappedCard = cardID.flatMap(IgeCard.card)
        unmapped = nil
        inspected = verse
        tapped = word
        linkedEntry = nil
        do {
            var resolvedCode = code
            if resolvedCode == nil, edition == "KJV", let current, let kjvTools, let study {
                let args = [current.book,String(current.chapter),verse]
                let bases = try kjvTools.rows("SELECT base FROM alignment WHERE book=? AND chapter=? AND verse=? AND word=?",args+[word.lowercased()])
                if bases.count == 1 {
                    let codes = try study.rows("SELECT DISTINCT w.code FROM words w JOIN entries e ON e.code=w.code WHERE book=? AND chapter=? AND verse=? AND e.base=?",args+[bases[0][0]])
                    if codes.count == 1 { resolvedCode = codes[0][0] }
                }
            }
            if resolvedCode == nil, ["KJV"].contains(edition), let address = sourceAddresses[verse], let study {
                let names = try study.rows("""
                    SELECT DISTINCT d.code,d.forms FROM words w JOIN details d ON d.code=w.code
                    WHERE w.book=? AND w.chapter=? AND w.verse=? AND d.kind<>''
                    """, address)
                let matching = names.filter { $0[1].components(separatedBy: "; ").contains { $0.caseInsensitiveCompare(word) == .orderedSame } }
                if matching.count == 1 {
                    resolvedCode = matching[0][0]
                } else if matching.isEmpty {
                    resolvedCode = matchingNameCode(word, candidates: names.map { $0[0] })
                }
            }
            if let resolvedCode, let row = try study?.rows("SELECT code,lemma,roman,gloss,hu,definition,automatic FROM entries WHERE code=?", [resolvedCode]).first {
                linkedEntry = Entry(row)
            }
            sheet = .study
        } catch { self.error = error.localizedDescription }
    }

    private func loadLibrary() {
        do {
            study = try Bundle.main.url(forResource: "study", withExtension: "db").map { try Database(url: $0) }
            kjvTools = try Bundle.main.url(forResource:"kjvStudy",withExtension:"db").map { try Database(url:$0) }
            var found: [String: Database] = [:]
            for url in (Bundle.main.urls(forResourcesWithExtension: "sqlite", subdirectory: nil) ?? []) + BibleModules.installed {
                let db = try Database(url: url)
                for row in try db.rows("SELECT id FROM translations") {
                    guard found[row[0]] == nil else { throw Failure(message: "Duplicate Bible edition identifier.") }
                    found[row[0]] = db
                }
            }
            guard let first = found.keys.sorted().first else { throw Failure(message: "Missing text database.") }
            databases = found
            select(found[edition] == nil ? first : edition)
        } catch { self.error = error.localizedDescription }
    }

    private func select(_ id: String) {
        do {
            guard let db = databases[id] else { return }
            let list = try db.passages(id)
            guard let first = list.first else { throw Failure(message: "Empty edition.") }
            if compare == id { compare = (edition == id ? "" : edition) }
            edition = id
            loadedEdition = id
            displayNames = Dictionary(list.map { ($0.book, $0.name) }, uniquingKeysWith: { first, _ in first })
            passages = list
            let destination = list.first { $0.book == savedBook && $0.chapter == savedChapter } ?? first
            let last = journal.history.first
            let number = last?.edition == id && last?.book == destination.book && last?.chapter == destination.chapter ? last?.verse : nil
            open(destination,verse:number)
        } catch { current = nil; self.error = error.localizedDescription }
    }

    private func jumpSource(_ book: String, _ chapter: Int, _ verse: String) {
        sheet = nil
        do {
            guard let db = databases["AKJV"],
                  let row = try db.rows("SELECT book_name FROM verses WHERE translation_id='AKJV' AND book_id=? AND chapter=? AND verse=?", [book,String(chapter),verse]).first else {
                missingSource = true
                return
            }
            if edition != "AKJV" { select("AKJV") }
            open(Passage(book: book, sourceName: row[0], chapter: chapter, edition: "AKJV"), verse: verse)
        } catch { self.error = error.localizedDescription }

    }

    private func open(_ passage: Passage, verse: String? = nil) {
        do {
            verses = try databases[edition]?.verses(edition, passage) ?? []
            igeMarks = edition == "KJV" ? IgeCard.marks(in: passage, verses: verses) : [:]
            sourceLines = [:]
            sourceAddresses = [:]
            if edition == "AKJV" {
                for row in verses { sourceAddresses[row[0]] = [passage.book, String(passage.chapter), row[0]] }
            } else if let url = Bundle.main.url(forResource: "crossReferences", withExtension: "db") {
                let address = try Database(url: url)
                for row in try address.rows("""
                    SELECT a.verse,b.book,b.chapter,b.verse FROM address a JOIN address b USING(unit)
                    WHERE a.edition=? AND a.book=? AND a.chapter=? AND b.edition='AKJV'
                    """, [edition, passage.book, String(passage.chapter)]) {
                    sourceAddresses[row[0]] = Array(row.dropFirst())
                }
            }
            for (verse, address) in sourceAddresses {
                let rows = try study?.rows("SELECT w.surface,coalesce(e.code,''),w.roman,w.gloss,w.morph FROM words w LEFT JOIN entries e ON w.code=e.code WHERE w.book=? AND w.chapter=? AND w.verse=? ORDER BY w.rowid", address) ?? []
                sourceLines[verse] = rows.map { SourceToken(surface: $0[0].replacingOccurrences(of: "\\", with: ""), code: $0[1], roman: $0[2], gloss: $0[3], morph: $0[4]) }
            }
            sourceNotes = [:]
            if let url = Bundle.main.url(forResource:"crossReferences",withExtension:"db"), let kjvTools {
                let address = try Database(url:url)
                let pairs = try address.rows("SELECT a.verse,b.book,b.chapter,b.verse FROM address a JOIN address b USING(unit) WHERE a.edition=? AND b.edition='KJV' AND a.book=? AND a.chapter=?",[edition,passage.book,String(passage.chapter)])
                for pair in pairs {
                    let text = try kjvTools.rows("SELECT note FROM notes WHERE book=? AND chapter=? AND verse=?",Array(pair.dropFirst())).map { $0[0] }.joined(separator:" · ")
                    if !text.isEmpty { sourceNotes[pair[0]] = text }
                }
            }
            current = passage
            targetVerse = verse
            searchTerms = []
            refreshComparison()
            if let number = verse ?? verses.first?.first {
                let location = place(passage,number)
                if journal.history.first != location {
                    journal.history.removeAll { $0 == location }
                    journal.history.insert(location,at:0)
                    journal.history = Array(journal.history.prefix(150))
                    persist()
                }
            }
            scrollRequest = UUID()
            savedBook = passage.book
            savedChapter = passage.chapter
            error = nil
        } catch { current = nil; self.error = error.localizedDescription }
    }

    private func move(_ offset: Int) {
        guard let current, let i = passages.firstIndex(of: current), passages.indices.contains(i + offset) else { return }
        open(passages[i + offset])
    }
}

private struct BookPicker: View {
    let passages: [Passage]
    let select: (Passage) -> Void
    @State private var query = ""
    private let newTestament = Set("Matt Mark Luke John Acts Rom 1Cor 2Cor Gal Eph Phil Col 1Thess 2Thess 1Tim 2Tim Titus Phlm Heb Jas 1Pet 2Pet 1John 2John 3John Jude Rev".split(separator: " ").map(String.init))
    private let oldTestament = Set("Gen Exod Lev Num Deut Josh Judg Ruth 1Sam 2Sam 1Kgs 2Kgs 1Chr 2Chr Ezra Neh Esth Job Ps Prov Eccl Song Isa Jer Lam Ezek Dan Hos Joel Amos Obad Jonah Mic Nah Hab Zeph Hag Zech Mal".split(separator: " ").map(String.init))
    private var books: [Passage] {
        var seen = Set<String>()
        return passages.filter { seen.insert($0.book).inserted }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                bookSection("Old Testament", books.filter { oldTestament.contains($0.book) }, color: .teal)
                bookSection("New Testament", books.filter { newTestament.contains($0.book) }, color: .indigo)
                bookSection("Other books", books.filter { !newTestament.contains($0.book) && !oldTestament.contains($0.book) }, color: .blue)
            }.padding()
        }.searchable(text: $query, prompt: "Find book").navigationTitle("Books")
    }

    @ViewBuilder private func bookSection(_ title: String, _ entries: [Passage], color: Color) -> some View {
        let filtered = entries.filter { query.isEmpty || $0.name.localizedStandardContains(query) || $0.sourceName.localizedStandardContains(query) || $0.book.localizedStandardContains(query) }
        if !filtered.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(LocalizedStringKey(title)).font(.headline).foregroundStyle(color)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 5)], spacing: 5) {
                    ForEach(filtered, id: \.book) { book in
                        NavigationLink {
                            ScrollView {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 48))]) {
                                    ForEach(passages.filter { $0.book == book.book }) { passage in
                                        Button { select(passage) } label: {
                                            Text(String(passage.chapter)).monospacedDigit().frame(maxWidth: .infinity, minHeight: 44)
                                                .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 5))
                                        }.accessibilityLabel("\(passage.chapter). fejezet")
                                    }
                                }.padding()
                            }.navigationTitle(book.name).navigationBarTitleDisplayMode(.inline)
                        } label: {
                            Text(book.name).font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
                                .padding(4).frame(maxWidth: .infinity, minHeight: 48)
                                .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 5))
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

private struct VersePicker: View {
    let passage: Passage
    let load: () throws -> [[String]]
    let select: (String?) -> Void
    @State private var rows: [[String]] = []
    @State private var error: String?

    var body: some View {
        List {
            Button("Read from beginning of chapter") { select(nil) }
            Section("Select verse") {
                if let error { Text(error) }
                ForEach(rows, id: \.self) { row in
                    Button { select(row[0]) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(row[0]).font(.headline.monospacedDigit())
                            Text(row[1]).lineLimit(2).foregroundStyle(.primary)
                        }
                    }
                }
            }
        }
        .navigationTitle(passage.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: passage) {
            do { rows = try load(); error = nil }
            catch { self.error = error.localizedDescription }
        }
    }
}

private extension Reader {
    func place(_ p:Passage,_ number:String) -> VersePlace {
        VersePlace(edition:edition,book:p.book,chapter:p.chapter,verse:number)
    }
    func persist() {
        do { try journal.save() } catch { message = error.localizedDescription }
    }
    func visit(_ location:VersePlace) {
        guard let db = databases[location.edition],
              let row = try? db.rows("SELECT book_name FROM verses WHERE translation_id=? AND book_id=? AND chapter=? AND verse=?",[location.edition,location.book,String(location.chapter),location.verse]).first else {
            message = "This spell is not available in this translation."; return
        }
        if edition != location.edition { select(location.edition) }
        open(Passage(book:location.book,sourceName:row[0],chapter:location.chapter,edition:edition),verse:location.verse)
        sheet = nil
    }
    func refreshComparison() {
        compareRows = [:]
        guard !compare.isEmpty, compare != edition, let current, let db = databases[compare] else { return }
        do {
            // Match by reference unit across versification systems.
            var rows = try db.verses(compare,current)
            if let url = Bundle.main.url(forResource:"crossReferences",withExtension:"db") {
                let index = try Database(url:url)
                let pairs = try index.rows("SELECT a.verse,b.book,b.chapter,b.verse FROM address a JOIN address b ON a.unit=b.unit WHERE a.edition=? AND b.edition=? AND a.book=? AND a.chapter=?",[edition,compare,current.book,String(current.chapter)])
                rows = try pairs.compactMap { r in
                    try db.rows("SELECT text FROM verses WHERE translation_id=? AND book_id=? AND chapter=? AND verse=?",[compare,r[1],r[2],r[3]]).first.map { [r[0],$0[0]] }
                }
            }
            compareRows = Dictionary(rows.map { ($0[0],$0[1]) },uniquingKeysWith:{a,_ in a})
        } catch { message = error.localizedDescription }
    }
    private var hasActivePlan: Bool {
        ReadingPlan.catalog.contains { plan in
            guard let days = journal.planDays?[plan.id], journal.pausedPlans?.contains(plan.id) != true else { return false }
            return days.intersection(plan.days.indices).count < plan.days.count
        }
    }
    private func recordActivity() {
        guard !databases.isEmpty else { return }
        var dates = journal.activeDates ?? []
        if dates.insert(Journal.dayKey(Date())).inserted {
            journal.activeDates = dates
            persist()
        }
    }
    var toolsView: some View {
        List {
            Section("Daily verse") {
                let passage = DailyPassage.on(Date())
                Text(passage.1)
                Text(passage.0).font(.caption)
            }
            Section("Reading") {
                LabeledContent("Active days following each other", value: "\(journal.streak()) nap")
                NavigationLink("Notifications") { ReadingReminders(activePlan: hasActivePlan) }
                NavigationLink("Account") { CommunityProfile() }
                NavigationLink("Reading plans") { ReadingPlans(journal: $journal, edition: edition, library: databases) }
                Button("Advanced search") { sheet = .concordance }
                if let current {
                    Button("Annotate verse") { inspected = targetVerse ?? verses.first?.first ?? "1"; sheet = .annotation }
                    NavigationLink("Passage history") { List(journal.history) { p in Button(p.title) { visit(p) } } }
                    NavigationLink("Bookmarks and commentary") {
                        List(journal.records.keys.sorted(),id: \.self) { key in
                            let parts = key.components(separatedBy:"/")
                            if parts.count == 4, let chapter = Int(parts[2]), let r = journal.records[key], r.bookmark || !r.comment.isEmpty || !r.marks.isEmpty {
                                let p = VersePlace(edition:parts[0],book:parts[1],chapter:chapter,verse:parts[3])
                                Button { visit(p) } label: { VStack(alignment:.leading) { Text(p.title); if !r.comment.isEmpty { Text(r.comment).font(.caption) } } }
                            }
                        }
                    }
                    NavigationLink("Related passages by topic") {
                        List { ForEach(ReadingAid.topics.keys.sorted(),id: \.self) { topic in
                            Section(LocalizedStringKey(topic)) { ForEach(ReadingAid.topics[topic] ?? [],id: \.self) { key in
                                let a = key.components(separatedBy:"/")
                                let p = VersePlace(edition:edition,book:a[0],chapter:Int(a[1]) ?? current.chapter,verse:a[2])
                                Button(p.title) { visit(p) }
                            } }
                        } }
                    }
                }
                NavigationLink("Family tree") { FamilyTreesView() }
                NavigationLink("Time line of Bible characters") { PeopleTimeline(visit: visit) }
                NavigationLink("Biblical places") { PlaceMap() }
                NavigationLink("Dictionary lookup") { DefinitionSearch() }
                Toggle("Auto-scroll",isOn:$autoScroll)
                Toggle("Keep screen awake",isOn:$awake)
                Button("Full screen") { fullscreen = true; sheet = nil }
            }
            Section("Parallel reading") {
                Picker("Second translation",selection:$compare) {
                    Text("Off").tag("")
                    ForEach(databases.keys.sorted().filter { $0 != edition },id: \.self) { Text($0).tag($0) }
                }
                if !compare.isEmpty {
                    Picker("Layout",selection:$layout) { Text("Stacked").tag("Rows"); Text("Side by side").tag("Columns") }
                    Toggle("Swap panels",isOn:$reverse)
                }
            }
            Section("Text and annotations") {
                Toggle("Section headings",isOn:$headings)
                Toggle("Footnotes",isOn:$notes)
                Toggle("References after each verse",isOn:$links)
                SourceOptions()
                Picker("Interface language",selection:$language) { Text("English").tag("en") }
            }
            NavigationLink("Modules and backup") {
                LibraryMaintenance(journal:journal,installed:Set(databases.keys),restore:{ journal = $0 },reload:loadLibrary)
            }
            NavigationLink("Help and feedback") { ReaderHelp() }
        }.navigationTitle("Reader tools")
    }
}
