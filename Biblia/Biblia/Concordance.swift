import SwiftUI

final class SearchSession: ObservableObject {
  @Published var form = SearchForm()
  @Published var hits: [ConcordanceHit] = []
  @Published var message = ""
}
struct ConcordancePanel: View {
  @ObservedObject var session: SearchSession
  private var form: SearchForm { session.form }
  let urls: [String: URL]
  let edition: String
  let study: URL
  let jump: (VersePlace, [String], Bool) -> Void
  private var hits: [ConcordanceHit] { session.hits }
  @State private var request: Task<Void, Never>?
  @State private var busy = false
  private var message: String { session.message }
  @State private var limit = 50
  @State private var sort = false
  var body: some View {
    List {
      TextField("Word, phrase or Strong’s number", text: $session.form.query).onSubmit { run() }
      Picker("Search Range", selection:$session.form.scope) {
        Text("Entire Bible").tag("")
        Text("Old Testament").tag("OT")
        Text("New Testament").tag("NT")
        ForEach(SearchForm.oldBooks + SearchForm.newBooks, id: \.self) { book in
          Text(Passage(book:book,sourceName:book,chapter:1,edition:"KJV").name).tag(book)
        }
      }
      Picker("Match", selection: $session.form.mode) {
        ForEach(["All words", "Any word", "Exact phrase", "Strong’s number"], id: \.self) {
          Text(LocalizedStringKey($0)).tag($0)
        }
      }
      if form.mode == "All words" {
        Stepper("Vertical distance: \(form.distance)", value: $session.form.distance, in: 0...20)
      }
      Toggle("Match accents", isOn: $session.form.accents)
      Toggle("All offline translations", isOn: $session.form.allEditions)
      Button("Search") { run() }.disabled(busy || form.query.isEmpty)
      if busy { ProgressView() }
      if !message.isEmpty { Text(message) }
      if !hits.isEmpty {
        Toggle("Most matches first", isOn: $sort)
        ForEach((sort ? hits.sorted { $0.count > $1.count } : hits).prefix(limit)) { hit in
          Button {
            jump(hit.place, Concordance.terms(form.query, accents: form.accents), form.accents)
          } label: {
            VStack(alignment: .leading) {
              Text(hit.place.title).bold()
              Text(hit.text).lineLimit(3)
            }
          }
        }
        if limit < hits.count { Button("More results") { limit += 50 } }
      }
    }.onChange(of: form) { _, _ in clear() }.onDisappear { request?.cancel() }
  }
  private func clear() {
    request?.cancel()
    busy = false
    session.hits = []
    session.message = ""
    limit = 50
  }
  private func run() {
    clear()
    busy = true
    let snapshot = form
    let sources = form.allEditions ? urls : urls.filter { $0.key == edition }
    let studyURL = study
    let address = Bundle.main.url(forResource: "crossReferences", withExtension: "db")
    request = Task {
      let worker = Task.detached(priority: .userInitiated) {
        try Concordance.search(snapshot, urls: sources, study: studyURL, addresses: address)
      }
      do {
        let found = try await withTaskCancellationHandler {
          try await worker.value
        } onCancel: {
          worker.cancel()
        }
        try Task.checkCancellation()
        session.hits = found
        session.message =
          snapshot.mode == "Strong’s number"
          ? "\(found.count) igehely"
          : "\(found.count) igehely · \(found.reduce(0){$0+$1.count}) text matching"
      } catch {
        if Task.isCancelled { return }
        session.message = error.localizedDescription
      }
      busy = false
    }
  }
}
