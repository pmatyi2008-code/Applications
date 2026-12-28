import SwiftUI
import WidgetKit

struct VerseEntry: TimelineEntry {
    let date: Date
    let reference: String
    let verse: String
}

private struct DailyProvider: TimelineProvider {
    func entry(_ date: Date) -> VerseEntry {
        let verse = DailyPassage.on(date)
        return VerseEntry(date: date, reference: verse.0, verse: verse.1)
    }

    func placeholder(in context: Context) -> VerseEntry { entry(Date()) }
    func getSnapshot(in context: Context, completion: @escaping (VerseEntry) -> Void) { completion(entry(Date())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<VerseEntry>) -> Void) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let entries = (0..<8).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }.map(entry)
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

@main
struct DailyVerseWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DailyVerse", provider: DailyProvider()) { entry in
            VStack(alignment: .leading, spacing: 6) {
                Label("Daily verse", systemImage: "book").font(.caption)
                Text(entry.verse).font(.system(.body, design: .serif)).minimumScaleFactor(0.76)
                Text(entry.reference).font(.caption.bold())
            }
            .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Daily verse")
        .description("Every day, a verse from the Caroli translation.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
