import MapKit
import SwiftUI
import UniformTypeIdentifiers

extension Ink {
  var tint: Color? {
    ["Yellow": Color.yellow, "Green": .green, "Blue": .cyan, "Pink": .pink][color]
  }
}

struct JournalDocument: FileDocument {
  static var readableContentTypes: [UTType] { [.json] }
  let data: Data
  init(data: Data) { self.data = data }
  init(_ journal: Journal) throws { data = try JSONEncoder().encode(journal) }
  init(configuration: ReadConfiguration) throws {
    data = configuration.file.regularFileContents ?? Data()
  }
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: data)
  }
}

struct AnnotationEditor: View {
  let place: VersePlace
  let text: String
  @State var record: VerseRecord
  let save: (VerseRecord) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var start = 0
  @State private var end = 0
  @State private var color = "Yellow"
  @State private var underline = false
  private var words: [Substring] { text.split(whereSeparator: { $0.isWhitespace }) }
  var body: some View {
    Form {
      Text(text)
      Toggle("Bookmark", isOn: $record.bookmark)
      Section("Personal commentary") { TextEditor(text: $record.comment).frame(minHeight: 76) }
      if !words.isEmpty {
        Section("Markup") {
          Picker("First word", selection: $start) { wordOptions(0) }
          Picker("Last word", selection: $end) { wordOptions(start) }
          Button("Select whole verse") {
            start = 0
            end = words.count - 1
          }
          Picker("Background", selection: $color) {
            ForEach(["None", "Yellow", "Green", "Blue", "Pink"], id: \.self) {
              Text(LocalizedStringKey($0)).tag($0)
            }
          }
          Toggle("Underline", isOn: $underline)
          Button("Add markup") {
            record.marks.append(Ink(start: start, end: end, color: color, underline: underline))
          }.disabled(color == "None" && !underline)
        }
        ForEach(record.marks.indices, id: \.self) { i in
          let mark = record.marks[i]
          HStack {
            Text(
              words.dropFirst(mark.start).prefix(
                max(0, min(mark.end, words.count - 1) - mark.start + 1)
              ).joined(separator: " ")
            ).underline(mark.underline).background(mark.tint?.opacity(0.35))
            Spacer()
            Button(role: .destructive) {
              record.marks.remove(at: i)
            } label: {
              Image(systemName: "trash")
            }
          }
        }
      }
    }.navigationTitle(place.title).toolbar {
      Button("Save") {
        save(record)
        dismiss()
      }
    }
    .onChange(of: start) { _, v in end = max(end, v) }
  }
  private func wordOptions(_ lower: Int) -> some View {
    ForEach(lower..<words.count, id: \.self) { i in Text("\(i+1). \(words[i])").tag(i) }
  }
}

enum ReadingAid {
  // Editorial aids are separate from the text of each translation.
  static let sections = [
    "Gen.1.1": "Creation of the world", "Gen.1.26": "The Creation of Man", "Gen.2.1": "A hetedik nap",
    "Gen.3.1": "The crime", "Matt.1.1": "Table of the genus Jesus", "Matt.1.18": "Birth of Jesus",
    "Matt.5.1": "The speech on the mountain", "Matt.5.3": "Happiness Stories", "John.1.1": "Az Ige",
    "John.1.19": "John the Baptist’s testimony", "Phil.4.4": "Joy and peace",
    "Phil.4.10": "Thanks to Paul",
    "Gen.4.1": "Cain and Abel", "Gen.12.1": "Abram Invitation", "Gen.22.1": "The Trial of Abraham",
    "Exod.3.1": "Moses and the burning bush", "Exod.20.1": "The Ten Commandments",
    "Lev.1.1": "The burn victim", "Num.6.22": "The priest’s blessing", "Deut.6.4": "Hear it, Israel!",
    "Josh.1.1": "Mission of Joshua", "Judg.6.11": "Call Gedeon", "Ruth.1.1": "Naomi’s family",
    "1Sam.3.1": "The Lord speaks to Samuel", "2Sam.5.1": "David king of Israel",
    "1Kgs.3.5": "Solomon asks for wisdom", "2Kgs.5.1": "Naaman’s healing",
    "1Chr.1.1": "Generations from Adam", "2Chr.6.12": "Solomon’s Church Prayer",
    "Ezra.1.1": "Regulation of the Cyrus", "Neh.1.4": "Nehemic’s prayer", "Esth.4.1": "Mordokai’s grief",
    "Job.1.1": "Job and family", "Prov.1.1": "Purpose of proverbs",
    "Eccl.3.1": "Mindennek rendelt ideje van",
    "Song.2.8": "The arrival of the kind", "Isa.6.1": "Invitation of Isaiah", "Jer.1.4": "Invitation of Jeremiah",
    "Lam.1.1": "Crying of Jerusalem", "Ezek.37.1": "The vision of dry bones",
    "Dan.2.1": "The dream of Nebuchadnezzar",
    "Hos.1.1": "The prophetic service of Hosea", "Joel.1.2": "The locust walk",
    "Amos.7.1": "The visions of her heart",
    "Obad.1.1": "Judgment over Edom", "Jonah.1.1": "Call and flee Jonah",
    "Mic.4.1": "The mountain of the Lord",
    "Nah.1.1": "Renewal from Nineveh", "Hab.3.1": "The Prayer of Habakuk", "Zeph.1.7": "The day of the Lord",
    "Hag.1.1": "Invitation to build the church", "Zech.9.9": "The King’s arrival",
    "Mal.1.6": "Wave to Priests",
    "Matt.6.9": "Our Father", "Matt.26.17": "Preparing for Passover", "Matt.28.1": "The empty grave",
    "Mark.1.9": "Baptism of Jesus", "Mark.4.1": "Proverbs of seed sower",
    "Luke.2.1": "The Birth of Jesus in Bethlehem", "Luke.10.25": "The merciful samaritan",
    "Luke.15.11": "The prodigal son",
    "John.2.1": "The wedding in Cana", "John.3.1": "Jesus and Nicodemus",
    "John.4.1": "Jesus in Samaria",
    "John.11.1": "Fever disease", "John.13.1": "Jesus washes his disciples’ feet",
    "Acts.2.1": "Pentecost", "Acts.9.1": "Saul on Damascus Road", "Rom.12.1": "The dedicated life",
    "1Cor.13.1": "A szeretet", "2Cor.9.6": "Donation", "Gal.5.22": "Fruit of the Spirit",
    "Eph.6.10": "Isten fegyverzete", "Col.3.1": "The New Life", "1Thess.4.13": "The coming of the Lord",
    "2Thess.3.1": "Ask for prayer", "1Tim.3.1": "Congregating leaders",
    "2Tim.4.1": "Timoteus’ mandate",
    "Titus.2.1": "Healthy teaching", "Phlm.1.8": "Paul’s request for Onesimos",
    "Heb.11.1": "Examples of faith",
    "Jas.3.1": "A nyelv hatalma", "1Pet.5.1": "Injections to elders", "2Pet.1.3": "Growth in faith",
    "1John.4.7": "Isten szeretete", "2John.1.4": "Truth and love",
    "3John.1.5": "Acceptance of brothers",
    "Jude.1.3": "Encouraging faith protection", "Rev.21.1": "New sky and new earth",
    "Ps.23.1": "The Lord is my shepherd",
  ]
  static let notes = [
    "Gen.1.1": "The Hebrew word engraved means: initially.",
    "John.1.1": "The Greek equivalent of the Word is Logos.",
    "Matt.1.23": "Explanation of the name Immanuel in the same verse.",
  ]
  static let topics = [
    "Peace": ["John/14/27", "Phil/4/7", "Rom/5/1"],
    "Love": ["John/3/16", "1Cor/13/4", "1John/4/8"],
    "Faith": ["Heb/11/1", "Rom/10/17", "Eph/2/8"],
    "Prayer": ["Matt/6/9", "Phil/4/6", "1Thess/5/17"],
  ]
}

struct PlaceMap: View {
  struct Place: Decodable, Identifiable {
    let name: String
    let lat, lon: Double
    let reference: String
    var id: String { name + reference }
    var label: String { PlaceMap.localizedGloss[name] ?? name }
    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
  }
  private static let localizedGloss = [
    "Jerusalem": "Jerusalem", "Bethlehem": "Betlehem", "Nazareth": "Nazareth",
    "Capernaum": "Kapernaum", "Jericho": "Jericho", "Athens": "Athens", "Corinth": "Korinthus",
    "Ephesus": "Ephesians", "Rome": "Rome", "Egypt": "Egyiptom", "Sea of Galilee": "Galileai-tenger",
    "Damascus": "Damaszkusz", "Babylon": "Babilon",
  ]
  private static let places: [Place] = {
    guard let url = Bundle.main.url(forResource: "places", withExtension: "json"),
      let data = try? Data(contentsOf: url)
    else { return [] }
    return (try? JSONDecoder().decode([Place].self, from: data)) ?? []
  }()
  @State private var query = ""
  @State private var selected: Place?
  @State private var camera: MapCameraPosition = .region(
    .init(
      center: .init(latitude: 31.78, longitude: 35.23), latitudinalMeters: 280000,
      longitudinalMeters: 280000))
  private var matches: [Place] {
    Self.places.filter {
      query.isEmpty || $0.label.localizedStandardContains(query)
        || $0.name.localizedStandardContains(query)
    }
  }
  var body: some View {
    VStack {
      Map(position: $camera) {
        ForEach(
          query.isEmpty
            ? Self.places.filter { Self.localizedGloss[$0.name] != nil && $0.id != selected?.id }
            : Array(matches.prefix(60)).filter { $0.id != selected?.id }
        ) { p in Marker(p.label, coordinate: p.coordinate) }
        if let selected { Marker(selected.label, coordinate: selected.coordinate).tint(.orange) }
      }
      List {
        if let selected { NameMeaning(id: "place/" + selected.name) }
        ForEach(matches) { p in
        Button {
          selected = p
          camera = .region(
            .init(center: p.coordinate, latitudinalMeters: 45000, longitudinalMeters: 45000))
        } label: {
          HStack {
            Text(p.label)
            Spacer()
            Text(p.reference).font(.caption).foregroundStyle(.secondary)
          }
        }
        }
      }
    }.navigationTitle("Biblical places").searchable(text: $query, prompt: "Find a place")
  }
}

struct DefinitionView: UIViewControllerRepresentable {
  let term: String
  func makeUIViewController(context: Context) -> UIReferenceLibraryViewController {
    .init(term: term)
  }
  func updateUIViewController(_ vc: UIReferenceLibraryViewController, context: Context) {}
}
struct DefinitionSearch: View {
  @State private var term = ""
  @State private var show = false
  var body: some View {
    Form {
      TextField("Enter a word", text: $term)
      Section("Biblical terms") {
        ForEach(
          biblicalDefinitions.keys.sorted().filter {
            term.isEmpty || $0.localizedStandardContains(term)
          }, id: \.self
        ) { key in
          DisclosureGroup(key.capitalized) { Text(biblicalDefinitions[key] ?? "") }
        }
      }
      Button("Open definition") { show = true }.disabled(
        term.trimmingCharacters(in: .whitespaces).isEmpty)
      Text("The results depend on the dictionaries installed on iOS.").font(.footnote)
    }.navigationTitle("Dictionary lookup").sheet(isPresented: $show) { DefinitionView(term: term) }
  }
}

struct LibraryMaintenance: View {
  let journal: Journal
  let installed: Set<String>
  let restore: (Journal) -> Void
  let reload: () -> Void
  @State private var busy = false
  @State private var importing = false
  @State private var exporting = false
  @State private var document: JournalDocument?
  @State private var pending: Journal?
  @State private var message = ""
  var body: some View {
    Form {
      Section("Translation module") {
        ForEach(BibleModules.catalog.keys.sorted(), id: \.self) { id in
          Button {
            busy = true
            Task {
              defer { busy = false }
              do {
                let (data, response) = try await URLSession.shared.data(
                  from: URL(string: "https://api.getbible.net/v2/" + id.lowercased() + ".json")!)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                  throw Failure(message: "Download module failed.")
                }
                try await Task.detached { try BibleModules.install(data, edition: id) }.value
                reload()
                message = id + " ✓"
              } catch { message = error.localizedDescription }
            }
          } label: {
            Label(
              BibleModules.catalog[id] ?? id,
              systemImage: installed.contains(id) ? "checkmark.circle" : "arrow.down.circle")
          }
          .disabled(busy || installed.contains(id))
        }
        if busy { ProgressView() }
      }
      Section("Personal reading data") {
        Text(
          "Save contains the markings, bookmarks, comments, history of the spell and progress in reading plans. You can also open the file on another device."
        )
        Button("Export backup") {
          do {
            document = try JournalDocument(journal)
            exporting = true
          } catch { message = error.localizedDescription }
        }
        Button("Restore from file") { importing = true }
        Button("Restore previous automatic backup") {
          do { pending = try Journal.read(Data(contentsOf: Journal.previous)) } catch {
            message = error.localizedDescription
          }
        }.disabled(!FileManager.default.fileExists(atPath: Journal.previous.path))
      }
      if !message.isEmpty { Text(message) }
    }.navigationTitle("Modules and backup")
      .fileExporter(
        isPresented: $exporting, document: document, contentType: .json,
        defaultFilename: "Biblia-mentes"
      ) { result in
        if case .failure(let e) = result { message = e.localizedDescription }
      }
      .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
        do {
          let url = try result.get()
          let access = url.startAccessingSecurityScopedResource()
          defer { if access { url.stopAccessingSecurityScopedResource() } }
          pending = try Journal.read(Data(contentsOf: url))
        } catch { message = error.localizedDescription }
      }
      .alert(
        "Replace your personal reading data?",
        isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })
      ) {
        Button("Cancel", role: .cancel) {}
        Button("Restore", role: .destructive) {
          guard let value = pending else { return }
          do {
            try value.save()
            restore(value)
            message = "Reset."
          } catch { message = error.localizedDescription }
        }
      }
  }
}
struct ReaderHelp: View {
  @State private var feedback = ""
  var body: some View {
    Form {
      Section("Reading") {
        Text(
          "From the book list, choose a chapter and verse. Turn to page or use lower arrows. Touch a verse for copying or marking long."
        )
      }
      Section("Study") {
        Text(
          "Tap a word to the dictionary or turn on the Original View. In the complex search you can keep two separate questions open."
        )
      }
      Section("Feedback") {
        TextEditor(text: $feedback).frame(minHeight: 80)
        ShareLink(item: "Bible · " + feedback) {
          Label("Send feedback…", systemImage: "square.and.arrow.up")
        }.disabled(feedback.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
    }.navigationTitle("Help and feedback")
  }
}
struct SourceOptions: View {
  @AppStorage("source.codes") var codes = true
  @AppStorage("source.morph") var morph = true
  @AppStorage("source.pronunciation") var pronunciation = false
  var body: some View {
    Toggle("Strong’s numbers", isOn: $codes)
    Toggle("Morphological tags", isOn: $morph)
    Toggle("Pronunciation guide", isOn: $pronunciation)
  }
}

/// Short editorial definitions for biblical terms; the system dictionary
/// remains available for other words and installed languages.
private let biblicalDefinitions = [
  "blessing":
    "God’s good-giving or protective action.",
  "victim":
    "A gift offered to God. Biblical texts also combine it with thanksgiving, atonement or dedication.",
  "apostol":
    "He sent it. In the New Testament, in particular, the name of witnesses to Christ’s mandate.",
  "Peace":
    "In addition to the end of this conflict, it can also mean a settlement, prosperity and a restored relationship.",
  "evidence": "Witness about something the witness saw, heard or experienced.",
  "wisdom": "Transparency and practical judgment in life situations.",
  "Gospel": "Good news. In the New Testament, first and foremost good news about Jesus Christ.",
  "hit":
    "Trust, reliance. In biblical use it is often linked to God and his promises.",
  "ige": "Word, speech or message. At the beginning of John’s gospel Christ is also named.",
  "truth":
    "Depending on the context of the text, it may indicate reality, correct judgment or true behaviour.",
  "ima": "A call to God. You can ask, Thanksgiving, praise or complaint.",
  "irgalom": "Mercy to the suffering or guilty person, even in action.",
  "kegyelem":
    "Free benevolence or gift. In the biblical language, often God represents the turning of man to man.",
  "kenet":
    "Lubricating with oil which may, inter alia, express designation or authorisation for service.",
  "Return": "Change direction in man’s mind and life, turn to God.",
  "parable":
    "Short story or similarity that illuminates a teaching through a known life situation.",
  "Prophet": "A person who conveys God’s message to his students.",
  "szent": "Person or thing belonging to God, separated from him.",
  "szeretet": "A turn for the benefit of another, which is expressed in action.",
  "Covenant": "Compulsory relationship with which promises and obligations may be linked.",
  "disciple": "A man following someone’s teaching and learning from them.",
  "Psalm": "Poetry used as a prayer or a song.",
]
