import SwiftUI

struct PlanReading {
    let book: String
    let chapter: Int
    let title: String

    init(_ book: String, _ chapter: Int, _ title: String) {
        self.book = book
        self.chapter = chapter
        self.title = title
    }
}

struct ReadingPlan: Identifiable {
    let id: String
    let title: String
    let days: [PlanReading]

    static let catalog = [
        ReadingPlan(id: "prayer-5", title: "Five days of prayer", days: [
            PlanReading("Matt", 6, "Prayer in silence"),
            PlanReading("Luke", 11, "Teach us to pray"),
            PlanReading("Phil", 4, "Request and Thanksgiving"),
            PlanReading("Dan", 6, "Keep in prayer"),
            PlanReading("John", 17, "The Prayer of Jesus")
        ]),
        ReadingPlan(id: "psalms-7", title: "A week with the psalms", days:
            zip([1, 23, 46, 51, 103, 121, 139],
                ["The two roads", "The Lord is my shepherd", "Sanctuary", "Repentance",
                 "Thanksgiving", "Where’s my help coming from?", "Isten ismer engem"]).map { PlanReading("Ps", $0, $1) }),
        ReadingPlan(id: "john-21", title: "John’s Gospel in 21 days", days:
            (1...21).map { PlanReading("John", $0, "John \($0)") }),
        ReadingPlan(id: "proverbs-31", title: "31 days with Proverbs", days:
            (1...31).map { PlanReading("Prov", $0, "Proverbs \($0)") })
    ]
}

struct ReadingPlans: View {
    @Binding var journal: Journal
    let edition: String
    let library: [String: Database]
    @State private var error: String?

    private func completed(_ plan: ReadingPlan) -> Set<Int> {
        (journal.planDays?[plan.id] ?? []).intersection(plan.days.indices)
    }

    private func change(_ edit: (inout Journal) -> Void) {
        var copy = journal
        edit(&copy)
        do { try copy.save(); journal = copy }
        catch { self.error = error.localizedDescription }
    }

    private func store(_ days: Set<Int>, for plan: ReadingPlan) {
        change { copy in
            var starts = copy.planStartDates ?? [:]
            if starts[plan.id] == nil { starts[plan.id] = startDate(for:plan) }
            copy.planStartDates = starts
            var progress = copy.planDays ?? [:]
            progress[plan.id] = days
            copy.planDays = progress
        }
    }

    private func startDate(for plan: ReadingPlan) -> Date {
        journal.planStartDates?[plan.id] ?? alignedDate(for:plan)
    }

    private func alignedDate(for plan: ReadingPlan) -> Date {
        let next = plan.days.indices.first { !completed(plan).contains($0) } ?? 0
        return Calendar.current.date(byAdding:.day,value:-next,to:Calendar.current.startOfDay(for:Date())) ?? Date()
    }

    @State private var savedOnly = false
    @State private var restart: ReadingPlan?
    var body: some View {
        List {
            Toggle("Only the plans set aside",isOn:$savedOnly)
            ForEach(ReadingPlan.catalog.filter { !savedOnly || journal.savedPlans?.contains($0.id) == true }) { plan in
            NavigationLink {
                let done = completed(plan)
                let started = journal.planDays?[plan.id] != nil
                List {
                    let paused = journal.pausedPlans?.contains(plan.id) == true
                    Button(journal.savedPlans?.contains(plan.id) == true ? "Remove from the plans set aside" : "I’ll save it for later") {
                        change { copy in var saved = copy.savedPlans ?? []; if !saved.insert(plan.id).inserted { saved.remove(plan.id) }; copy.savedPlans = saved }
                    }
                    if paused {
                        Button("Continuing the plan stopped") {
                            change { copy in copy.pausedPlans?.remove(plan.id); var starts = copy.planStartDates ?? [:]; starts[plan.id] = alignedDate(for:plan); copy.planStartDates = starts }
                        }
                    } else if started {
                        ProgressView(value: Double(done.count), total: Double(plan.days.count))
                        if let next = plan.days.indices.first(where: { !done.contains($0) }) {
                            let due = Calendar.current.date(byAdding:.day,value:next,to:startDate(for:plan)) ?? Date()
                            LabeledContent("Next reading",value:due.formatted(date:.abbreviated,time:.omitted))
                            if Calendar.current.startOfDay(for:due) < Calendar.current.startOfDay(for:Date()) {
                                Button("Change for today") { change { copy in var starts = copy.planStartDates ?? [:]; starts[plan.id] = alignedDate(for:plan); copy.planStartDates = starts } }
                            }
                            Button("Stop Plan") { change { copy in var paused = copy.pausedPlans ?? []; paused.insert(plan.id); copy.pausedPlans = paused } }
                            NavigationLink("Continue · \(next + 1). nap") { reading(plan, next) }
                        } else { Label("Completed plan", systemImage: "checkmark.seal.fill"); Button("Restart") { restart = plan } }
                    } else {
                        Button("Start plan") { store([], for: plan) }
                    }
                    NavigationLink("Common reading and visibility") { SharedPlanView(plan:plan, done:completed(plan).count) }
                    ForEach(plan.days.indices, id: \.self) { index in
                        NavigationLink { reading(plan, index) } label: {
                            HStack {
                                Text("\(index + 1). nap").foregroundStyle(.secondary)
                                Text(plan.days[index].title)
                                Spacer()
                                if done.contains(index) { Image(systemName: "checkmark").accessibilityLabel("Read") }
                            }
                        }
                    }
                }.navigationTitle(plan.title)
                .alert("Are you going to start this plan again?", isPresented:Binding(get:{restart?.id == plan.id},set:{if !$0 {restart = nil}})) {
                    Button("Cancel",role:.cancel) {}
                    Button("Restart",role:.destructive) { change { copy in
                        copy.planDays?[plan.id] = []
                        var starts = copy.planStartDates ?? [:]; starts[plan.id] = Calendar.current.startOfDay(for:Date()); copy.planStartDates = starts
                    } }
                } message: { Text("The marking of the days previously checked shall be deleted.") }
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(plan.title)
                    if journal.planDays?[plan.id] != nil {
                        Text("\(completed(plan).count) / \(plan.days.count) days completed").font(.caption)
                    } else { Text("\(plan.days.count) nap").font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        }
        .navigationTitle("Reading plans")
        .onAppear {
            let legacy = ReadingPlan.catalog.filter { journal.planDays?[$0.id] != nil && journal.planStartDates?[$0.id] == nil }
            if !legacy.isEmpty { change { copy in
                var starts = copy.planStartDates ?? [:]
                for plan in legacy { starts[plan.id] = alignedDate(for:plan) }
                copy.planStartDates = starts
            } }
        }
        .alert("Could not save", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") {}
        } message: { Text(error ?? "") }
    }

    private func reading(_ plan: ReadingPlan, _ index: Int) -> some View {
        PlanDayReader(day: plan.days[index], edition: edition, library: library,
                      isRead: completed(plan).contains(index), paused: journal.pausedPlans?.contains(plan.id) == true) {
            var done = completed(plan)
            if !done.insert(index).inserted { done.remove(index) }
            store(done, for: plan)
        }
    }
}

private struct PlanDayReader: View {
    let day: PlanReading
    let edition: String
    let library: [String: Database]
    let isRead: Bool
    let paused: Bool
    let toggle: () -> Void
    @State private var rows: [[String]] = []
    @State private var passageTitle = ""
    @State private var error: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text(passageTitle).font(.headline)
                if let error { Text(error) }
                ForEach(rows, id: \.self) { row in
                    Text(row[0] + "  " + row[1]).font(.system(.body, design: .serif))
                }
                if !rows.isEmpty && !paused {
                    Button(action: toggle) { Label(isRead ? "Read · withdrawal" : "Mark day as read", systemImage: isRead ? "checkmark.circle.fill" : "circle") }
                        .buttonStyle(.borderedProminent)
                }
            }.padding()
        }.navigationTitle(day.title).navigationBarTitleDisplayMode(.inline)
        .task {
            do {
                for id in [edition, "KJV"] {
                    guard let db = library[id],
                          let name = try db.rows("SELECT book_name FROM verses WHERE translation_id=? AND book_id=? AND chapter=? LIMIT 1", [id, day.book, String(day.chapter)]).first?.first else { continue }
                    let passage = Passage(book: day.book, sourceName: name, chapter: day.chapter, edition: id)
                    rows = try db.verses(id, passage)
                    passageTitle = passage.title + " · " + id
                    return
                }
                error = "This chapter cannot be accessed in installed translations."
            } catch { self.error = error.localizedDescription }
        }
    }
}
