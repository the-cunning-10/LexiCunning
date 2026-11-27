import SwiftUI

struct ContentView: View {
    @State private var entries: [VocabEntry] = VocabStorage.load()
    @AppStorage("app_appearance_mode_v1") private var appearanceMode = "System"

    private var selectedColorScheme: ColorScheme? {
        switch appearanceMode {
        case "Dark": return .dark
        case "Light": return .light
        default: return nil
        }
    }

    private var dueCount: Int {
        entries.filter(\.isDueForReview).count
    }

    var body: some View {
        TabView {
            VocabListView(entries: $entries)
                .tabItem {
                    Label("Vocabulary", systemImage: "books.vertical.fill")
                }

            ReviewView(entries: $entries)
                .tabItem {
                    Label("Review", systemImage: "sparkles.rectangle.stack.fill")
                }
                .badge(dueCount > 0 ? dueCount : 0)
        }
        .tint(Color.indigo)
        .preferredColorScheme(selectedColorScheme)
        .onChange(of: entries) { updated in
            VocabStorage.save(updated)
        }
    }
}