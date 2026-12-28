import SwiftUI

private struct TimelinePerson: Decodable, Identifiable {
    let id: Int
    let name, original, ref: String
    let born, end, mention: Int?

    var start: Int? { born ?? end ?? mention }
    var last: Int? { end ?? start }
    var hasSpan: Bool { born != nil && end != nil }

    var dateLabel: String {
        if let born, let end { return timelineYear(born) + " – " + timelineYear(end) }
        if let born { return "Birth · " + timelineYear(born) }
        if let end { return "End of Life · " + timelineYear(end) }
        if let mention { return "Igehely kora · " + timelineYear(mention) }
        return "Unknown date"
    }

    var reference: VersePlace? {
        let parts = ref.split(separator: ".").map(String.init)
        guard parts.count == 3, let chapter = Int(parts[1]) else { return nil }
        return VersePlace(edition: "KJV", book: parts[0], chapter: chapter, verse: parts[2])
    }
}

private func timelineYear(_ year: Int) -> String {
    (year < 0 ? "Kr. e. " : "Kr. u. ") + String(abs(year))
}

private struct TimelineWindow {
    let name: String
    let years: ClosedRange<Int>?
    static let options = [
        Self(name: "Total time line", years: -4100...100),
        Self(name: "Ancient history", years: -4100 ... -2100),
        Self(name: "Fathers", years: -2100 ... -1600),
        Self(name: "From Moses to the judges", years: -1600 ... -1050),
        Self(name: "Kings", years: -1050 ... -586),
        Self(name: "Detention and return", years: -586 ... -5),
        Self(name: "New Testament", years: -5...100),
        Self(name: "Unknown date", years: nil)
    ]
}

struct PeopleTimeline: View {
    let visit: (VersePlace) -> Void
    @State private var people: [TimelinePerson] = []
    @State private var query = ""
    @State private var windowIndex = 0
    @State private var error: String?
    @State private var info = false
    @State private var spansOnly = false

    private var window: TimelineWindow { TimelineWindow.options[windowIndex] }
    private var filtered: [TimelinePerson] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return people.filter { person in
            if spansOnly && !person.hasSpan { return false }
            guard term.isEmpty || person.name.localizedStandardContains(term) ||
                    person.original.localizedStandardContains(term) else { return false }
            if windowIndex == 0 { return true }
            guard let years = window.years, let start = person.start, let last = person.last else {
                return window.years == nil && person.start == nil
            }
            return start <= years.upperBound && last >= years.lowerBound
        }
    }

    var body: some View {
        let matches = filtered
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Picker("Period", selection: $windowIndex) {
                        ForEach(TimelineWindow.options.indices, id: \.self) { i in
                            Text(TimelineWindow.options[i].name).tag(i)
                        }
                    }.pickerStyle(.menu)
                    Spacer()
                    Button {
                        spansOnly.toggle()
                    } label: {
                        Image(systemName: spansOnly ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel("Total life bands only")
                    .accessibilityValue(spansOnly ? "On" : "Off")
                    Text("\(matches.count) character").font(.caption).foregroundStyle(.secondary)
                }
                if spansOnly {
                    Button("Whole life bands · Delete filter") { spansOnly = false }.font(.caption)
                }
                if let years = window.years {
                    HStack {
                        Text(timelineYear(years.lowerBound))
                        Spacer()
                        Text(timelineYear(years.upperBound))
                    }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    HStack(spacing: 14) {
                        Label("Lifestyle", systemImage: "minus")
                        Label("Life-year data", systemImage: "circle.fill")
                        Label("Igehely kora", systemImage: "diamond")
                    }.font(.caption2)
                }
            }.padding(.horizontal).padding(.bottom, 8)
            Divider()
            if let error {
                ContentUnavailableView("Time line not available", systemImage: "calendar", description: Text(error))
            } else if matches.isEmpty && !people.isEmpty {
                ContentUnavailableView("No matches", systemImage: "magnifyingglass", description: Text("Try another name or period."))
            } else {
                List(matches) { p in
                    NavigationLink {
                        List {
                            NameMeaning(id: "person/" + String(p.id))
                            Section("Time data") {
                                Text(p.dateLabel)
                                if !p.hasSpan && p.born == nil && p.end == nil && p.mention != nil {
                                    Text("The mark shows the estimated time of the mentioned biblical phase.")
                                }
                            }
                            if let reference = p.reference {
                                Section("Livers and roes") {
                                    Button(reference.title) { visit(reference) }
                                }
                            }
                            Section("Name in source") { Text(p.original) }
                        }.navigationTitle(p.name)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(p.name).font(.system(.headline, design: .serif))
                            Text([p.dateLabel, p.reference?.title].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                            if let years = window.years, let start = p.start {
                                TimelineTrack(person: p, start: start, years: years)
                            }
                        }.padding(.vertical, 4)
                    }
                }.listStyle(.plain)
            }
        }
        .navigationTitle("Time line of actors")
        .searchable(text: $query, prompt: "Name of actor")
        .toolbar {
            Button { info = true } label: { Label("Source of time line", systemImage: "info.circle") }
        }
        .sheet(isPresented: $info) {
            NavigationStack {
                List {
                    Text("The years are estimates of the Biblical Chronology of Theographic. By choosing the period, you can expand the corresponding years.")
                    Text("The band represents the time between the two known endpoints. The circle is a known year of birth or closure, the diamond is a year assigned to a biblical mention. You will find undated characters at the end of the list.")
                    Section("Source") {
                        Link("Robert Rouse · Theographic Bible Metadata", destination: URL(string: "https://github.com/robertrouse/theographic-bible-metadata")!)
                        Text("Adapted from the people dataset and selected verse references.")
                        Link("CC BY-SA 4.0 license", destination: URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")!)
                    }
                }.navigationTitle("From the timeline")
                    .toolbar { Button("Close") { info = false } }
            }.presentationDetents([.medium, .large])
        }
        .task {
            guard people.isEmpty else { return }
            do {
                guard let url = Bundle.main.url(forResource: "peopleTimeline", withExtension: "json") else {
                    throw Failure(message: "Missing list of actors.")
                }
                people = try JSONDecoder().decode([TimelinePerson].self, from: Data(contentsOf: url))
                    .sorted { ($0.start ?? .max, $0.name, $0.id) < ($1.start ?? .max, $1.name, $1.id) }
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct TimelineTrack: View {
    let person: TimelinePerson
    let start: Int
    let years: ClosedRange<Int>

    var body: some View {
        GeometryReader { proxy in
            let width = max(0, proxy.size.width - 8)
            let x = position(start) * width
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary).frame(height: 2)
                if person.hasSpan, let end = person.end {
                    Capsule().fill(Color.accentColor)
                        .frame(width: max(4, (position(end) - position(start)) * width), height: 6)
                        .offset(x: x)
                } else {
                    Image(systemName: person.born != nil || person.end != nil ? "circle.fill" : "diamond")
                        .font(.system(size: 8, weight: .bold)).foregroundStyle(Color.accentColor)
                        .offset(x: x)
                }
            }.frame(height: 12)
        }.frame(height: 12).accessibilityHidden(true)
    }

    private func position(_ year: Int) -> CGFloat {
        CGFloat(min(years.upperBound, max(years.lowerBound, year)) - years.lowerBound) /
            CGFloat(years.upperBound - years.lowerBound)
    }
}
