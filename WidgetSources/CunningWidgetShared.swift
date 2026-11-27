import Foundation
import SwiftUI
import WidgetKit

struct CunningWidgetEntry: TimelineEntry {
    let date: Date
    let entry: SharedVocabEntry
}

struct CunningWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> CunningWidgetEntry {
        CunningWidgetEntry(date: Date(), entry: SharedVocabStore.defaultEntries.first!)
    }

    func getSnapshot(in context: Context, completion: @escaping (CunningWidgetEntry) -> Void) {
        let items = SharedVocabStore.loadEntries()
        completion(CunningWidgetEntry(date: Date(), entry: items.first ?? SharedVocabStore.defaultEntries.first!))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CunningWidgetEntry>) -> Void) {
        let items = SharedVocabStore.loadEntries()
        let pool = items.isEmpty ? SharedVocabStore.defaultEntries : items
        let now = Date()
        var entries: [CunningWidgetEntry] = []

        for offset in 0..<4 {
            let entryDate = Calendar.current.date(byAdding: .hour, value: offset * 2, to: now) ?? now
            let picked = pool[offset % pool.count]
            entries.append(CunningWidgetEntry(date: entryDate, entry: picked))
        }

        let nextUpdate = Calendar.current.date(byAdding: .hour, value: 8, to: now) ?? now.addingTimeInterval(28_800)
        completion(Timeline(entries: entries, policy: .after(nextUpdate)))
    }
}

struct CunningWidgetEntryView: View {
    var entry: CunningWidgetProvider.Entry

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("THE CUNNING")
                    .font(.caption2.bold())
                    .foregroundStyle(.indigo)
                Spacer()
                Text(entry.entry.isPhrase ? "Phrase" : "Word")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Text(entry.entry.english)
                .font(.headline.bold())
                .lineLimit(2)

            Text(entry.entry.meaning)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            if !entry.entry.example.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("“\(entry.entry.example)”")
                    .font(.caption2)
                    .foregroundStyle(.primary.opacity(0.8))
                    .lineLimit(2)
            }
        }
        .padding()
    }

    var body: some View {
        if #available(iOS 17.0, *) {
            cardContent
                .containerBackground(for: .widget) {
                    Color(.systemBackground)
                }
        } else {
            cardContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemBackground))
        }
    }
}

@main
struct CunningWidget: Widget {
    let kind: String = "CunningWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CunningWidgetProvider()) { entry in
            CunningWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("The Cunning Word")
        .description("Review a word or phrase from your dictionary right on your Home Screen.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}