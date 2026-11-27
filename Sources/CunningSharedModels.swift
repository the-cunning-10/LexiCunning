import Foundation
import WidgetKit

enum CunningSharedConfig {
    static let appGroupID = "group.com.dev.MyFirstApp"
    static let vocabStorageKey = "lexicunning_vocab_entries_v1"

    static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }
}

struct SharedVocabEntry: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var english: String
    var meaning: String
    var example: String
    var isPhrase: Bool
    var mastered: Bool = false
    var easeFactor: Double = 2.5
    var intervalDays: Int = 0
    var repetitions: Int = 0
    var nextReviewDate: Date = Date()
}

enum SharedVocabStore {
    static var defaultEntries: [SharedVocabEntry] {
        [
            SharedVocabEntry(
                english: "Make up your mind",
                meaning: "Decide / make a firm choice",
                example: "I can't make up my mind which course to take.",
                isPhrase: true
            ),
            SharedVocabEntry(
                english: "Accurate",
                meaning: "Correct and exact in all details",
                example: "Give me an accurate estimate before we start.",
                isPhrase: false
            ),
            SharedVocabEntry(
                english: "Pay off",
                meaning: "Succeed or bring good results over time",
                example: "All those late nights will finally pay off.",
                isPhrase: true
            )
        ]
    }

    static func loadEntries() -> [SharedVocabEntry] {
        let defaults = CunningSharedConfig.sharedDefaults
        if let raw = defaults.string(forKey: CunningSharedConfig.vocabStorageKey),
           let data = raw.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([SharedVocabEntry].self, from: data),
           !decoded.isEmpty {
            return decoded
        }

        if let legacyRaw = UserDefaults.standard.string(forKey: CunningSharedConfig.vocabStorageKey),
           let legacyData = legacyRaw.data(using: .utf8),
           let decodedLegacy = try? JSONDecoder().decode([SharedVocabEntry].self, from: legacyData),
           !decodedLegacy.isEmpty {
            defaults.set(legacyRaw, forKey: CunningSharedConfig.vocabStorageKey)
            return decodedLegacy
        }

        return defaultEntries
    }

    static func saveEntries(_ entries: [SharedVocabEntry]) {
        guard let data = try? JSONEncoder().encode(entries),
              let raw = String(data: data, encoding: .utf8) else {
            return
        }
        CunningSharedConfig.sharedDefaults.set(raw, forKey: CunningSharedConfig.vocabStorageKey)
        UserDefaults.standard.set(raw, forKey: CunningSharedConfig.vocabStorageKey)
        WidgetCenter.shared.reloadAllTimelines()
    }
}