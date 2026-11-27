import Foundation
import SwiftUI
import AVFoundation

struct VocabEntry: Identifiable, Codable, Equatable {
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

    enum CodingKeys: String, CodingKey {
        case id, english, meaning, example, isPhrase, mastered
        case easeFactor, intervalDays, repetitions, nextReviewDate
    }

    init(
        id: UUID = UUID(),
        english: String,
        meaning: String,
        example: String,
        isPhrase: Bool,
        mastered: Bool = false,
        easeFactor: Double = 2.5,
        intervalDays: Int = 0,
        repetitions: Int = 0,
        nextReviewDate: Date = Date()
    ) {
        self.id = id
        self.english = english
        self.meaning = meaning
        self.example = example.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? AdvancedAISentenceEngine.offlineFallbackExample(for: english, meaning: meaning, isPhrase: isPhrase)
            : example
        self.isPhrase = isPhrase
        self.mastered = mastered
        self.easeFactor = easeFactor
        self.intervalDays = intervalDays
        self.repetitions = repetitions
        self.nextReviewDate = nextReviewDate
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        english = try container.decode(String.self, forKey: .english)
        meaning = try container.decode(String.self, forKey: .meaning)
        let decodedExample = try container.decodeIfPresent(String.self, forKey: .example) ?? ""
        isPhrase = try container.decodeIfPresent(Bool.self, forKey: .isPhrase) ?? false
        example = decodedExample.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? AdvancedAISentenceEngine.offlineFallbackExample(for: english, meaning: meaning, isPhrase: isPhrase)
            : decodedExample
        mastered = try container.decodeIfPresent(Bool.self, forKey: .mastered) ?? false
        easeFactor = try container.decodeIfPresent(Double.self, forKey: .easeFactor) ?? 2.5
        intervalDays = try container.decodeIfPresent(Int.self, forKey: .intervalDays) ?? 0
        repetitions = try container.decodeIfPresent(Int.self, forKey: .repetitions) ?? 0
        nextReviewDate = try container.decodeIfPresent(Date.self, forKey: .nextReviewDate) ?? Date()
    }

    var asSharedEntry: SharedVocabEntry {
        SharedVocabEntry(
            id: id,
            english: english,
            meaning: meaning,
            example: example,
            isPhrase: isPhrase,
            mastered: mastered,
            easeFactor: easeFactor,
            intervalDays: intervalDays,
            repetitions: repetitions,
            nextReviewDate: nextReviewDate
        )
    }

    init(shared: SharedVocabEntry) {
        self.id = shared.id
        self.english = shared.english
        self.meaning = shared.meaning
        self.example = shared.example
        self.isPhrase = shared.isPhrase
        self.mastered = shared.mastered
        self.easeFactor = shared.easeFactor
        self.intervalDays = shared.intervalDays
        self.repetitions = shared.repetitions
        self.nextReviewDate = shared.nextReviewDate
    }

    var isDueForReview: Bool {
        nextReviewDate <= Date()
    }

    var aiPriorityScore: Double {
        let now = Date()
        var score: Double = 0

        if nextReviewDate <= now {
            score += 45
            let overdueHours = max(0, now.timeIntervalSince(nextReviewDate) / 3600)
            score += min(25, overdueHours * 0.8)
        }

        if easeFactor < 2.5 {
            score += (2.5 - easeFactor) * 28
        }

        if repetitions == 0 {
            score += 20
        } else if repetitions < 3 {
            score += 10
        }

        if !mastered {
            score += 12
        }

        return score
    }

    var isWeakEntry: Bool {
        easeFactor < 2.45 || repetitions == 0 || (!mastered && nextReviewDate <= Date())
    }

    var aiStatusLabel: String {
        if easeFactor < 2.15 {
            return "Needs Rescue"
        } else if repetitions == 0 {
            return "Fresh"
        } else if isDueForReview {
            return "Due Now"
        } else if mastered {
            return "Strong"
        } else {
            return "Building"
        }
    }

    var maskedExample: String? {
        let sourceExample = example.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? AdvancedAISentenceEngine.offlineFallbackExample(for: english, meaning: meaning, isPhrase: isPhrase)
            : example.trimmingCharacters(in: .whitespacesAndNewlines)

        let trimmedWord = english.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sourceExample.isEmpty, !trimmedWord.isEmpty else { return nil }

        let blank = String(repeating: "_", count: max(5, min(trimmedWord.count, 10)))
        if let range = sourceExample.range(of: trimmedWord, options: [.caseInsensitive, .diacriticInsensitive]) {
            return sourceExample.replacingCharacters(in: range, with: blank)
        }

        let tokens = trimmedWord
            .split(whereSeparator: { !$0.isLetter })
            .map(String.init)
            .filter { $0.count >= 4 }
            .sorted { $0.count > $1.count }

        for token in tokens {
            if let range = sourceExample.range(of: token, options: [.caseInsensitive, .diacriticInsensitive]) {
                return sourceExample.replacingCharacters(in: range, with: blank)
            }
        }
        return nil
    }

    enum ReviewRating: String, CaseIterable {
        case hard = "Hard"
        case good = "Good"
        case easy = "Easy"

        var subtitle: String {
            switch self {
            case .hard: return "Soon"
            case .good: return "Smarter"
            case .easy: return "Later"
            }
        }

        var color: Color {
            switch self {
            case .hard: return .orange
            case .good: return .blue
            case .easy: return .green
            }
        }
    }

    mutating func applyReview(rating: ReviewRating) {
        let now = Date()
        let day: TimeInterval = 86_400

        switch rating {
        case .hard:
            repetitions = 0
            intervalDays = 0
            easeFactor = max(1.3, easeFactor - 0.15)
            mastered = false
            nextReviewDate = now.addingTimeInterval(15 * 60)

        case .good:
            repetitions += 1
            if repetitions == 1 {
                intervalDays = 1
            } else if repetitions == 2 {
                intervalDays = 3
            } else {
                intervalDays = max(1, Int((Double(intervalDays) * easeFactor).rounded()))
            }
            mastered = intervalDays >= 7
            nextReviewDate = now.addingTimeInterval(TimeInterval(intervalDays) * day)

        case .easy:
            repetitions += 1
            easeFactor = min(3.2, easeFactor + 0.15)
            if repetitions == 1 {
                intervalDays = 4
            } else {
                intervalDays = max(4, Int((Double(intervalDays) * easeFactor * 1.3).rounded()))
            }
            mastered = true
            nextReviewDate = now.addingTimeInterval(TimeInterval(intervalDays) * day)
        }
    }
}

enum AdvancedAISentenceEngine {
    static let apiKeyDefaultsKey = "gemini_api_key_v1"

    static var hasConfiguredAPIKey: Bool {
        !resolvedAPIKey.isEmpty
    }

    static var resolvedAPIKey: String {
        if let saved = UserDefaults.standard.string(forKey: apiKeyDefaultsKey)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !saved.isEmpty {
            return saved
        }
        return ""
    }

    static func saveAPIKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(trimmed, forKey: apiKeyDefaultsKey)
    }

    static func testGeminiConnection(apiKey: String) async -> (Bool, String) {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (false, "Enter a valid Gemini API key first.")
        }

        let endpointString = "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key=\(trimmed)"
        guard let url = URL(string: endpointString) else {
            return (false, "Invalid Gemini endpoint URL.")
        }

        let payload = GeminiRequest(
            contents: [GeminiContent(parts: [GeminiPart(text: "Reply with OK only.")])],
            generationConfig: GeminiGenerationConfig(temperature: 0.2, maxOutputTokens: 16)
        )

        guard let bodyData = try? JSONEncoder().encode(payload) else {
            return (false, "Failed to encode request.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 8.0
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = bodyData

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return (false, "No HTTP response received.")
            }
            guard (200...299).contains(http.statusCode) else {
                return (false, "Gemini returned HTTP \(http.statusCode). Check your API key.")
            }
            if let decoded = try? JSONDecoder().decode(GeminiResponse.self, from: data),
               let text = decoded.candidates?.first?.content?.parts?.first?.text,
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return (true, "Connected to Gemini 2.5 Flash!")
            }
            return (false, "Connected, but received an empty reply.")
        } catch {
            return (false, "Network error: \(error.localizedDescription)")
        }
    }

    static func generateOnlineExample(for english: String, meaning: String, isPhrase: Bool, salt: Int = Int.random(in: 1...999_999)) async -> String {
        let clean = english.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return "" }

        let fallback = offlineFallbackExample(for: clean, meaning: meaning, isPhrase: isPhrase, salt: salt)
        let apiKey = resolvedAPIKey
        guard !apiKey.isEmpty else {
            return fallback
        }

        let scenarios = [
            "workplace & career",
            "daily casual chat",
            "travel & adventure",
            "study & learning",
            "problem solving & decisions",
            "technology & modern life"
        ]
        let pickedScenario = scenarios[abs(salt) % scenarios.count]
        let kindLabel = isPhrase ? "English phrase or idiom" : "English word"

        let prompt = """
        Create ONE brand-new, natural English example sentence using the \(kindLabel) "\(clean)" (meaning: "\(meaning)").
        Context theme: \(pickedScenario).
        Requirements:
        - Must include "\(clean)" naturally and grammatically correctly in context.
        - Avoid generic textbook clichés; make it sound like real spoken or written English.
        - Variation ID: \(salt)-\(UUID().uuidString.prefix(6)).
        - Return ONLY the sentence text with no quotes or extra notes.
        """

        let endpointString = "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key=\(apiKey)"
        guard let url = URL(string: endpointString) else {
            return fallback
        }

        let payload = GeminiRequest(
            contents: [GeminiContent(parts: [GeminiPart(text: prompt)])],
            generationConfig: GeminiGenerationConfig(temperature: 1.0, maxOutputTokens: 90)
        )

        guard let bodyData = try? JSONEncoder().encode(payload) else {
            return fallback
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 8.0
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = bodyData

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let decoded = try? JSONDecoder().decode(GeminiResponse.self, from: data),
                  let rawText = decoded.candidates?.first?.content?.parts?.first?.text?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"“”'")),
                  !rawText.isEmpty,
                  rawText.localizedCaseInsensitiveContains(clean) else {
                return fallback
            }
            return rawText
        } catch {
            return fallback
        }
    }

    private struct GeminiRequest: Encodable {
        let contents: [GeminiContent]
        let generationConfig: GeminiGenerationConfig
    }

    private struct GeminiContent: Encodable {
        let parts: [GeminiPart]
    }

    private struct GeminiPart: Encodable {
        let text: String
    }

    private struct GeminiGenerationConfig: Encodable {
        let temperature: Double
        let maxOutputTokens: Int
    }

    private struct GeminiResponse: Decodable {
        struct Candidate: Decodable {
            struct Content: Decodable {
                struct Part: Decodable {
                    let text: String?
                }
                let parts: [Part]?
            }
            let content: Content?
        }
        let candidates: [Candidate]?
    }

    static func offlineFallbackExample(for english: String, meaning: String, isPhrase: Bool, salt: Int = 0) -> String {
        let clean = english.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return "" }

        let lower = clean.lowercased()
        let baseHash = abs(lower.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) })
        let combinedSeed = abs(baseHash &+ (salt &* 7919) &+ Int.random(in: 1...9999))
        let wordCount = clean.split(separator: " ").count

        let curatedBank: [String: [String]] = [
            "pay off": [
                "All those hours of daily practice will finally pay off when you speak fluently.",
                "Starting small and staying consistent always seems to pay off in the end.",
                "Her patience and hard work began to pay off after just a few months.",
                "Investing extra time in preparation will pay off during the final presentation."
            ],
            "make up your mind": [
                "Take a few minutes to compare both offers before you make up your mind.",
                "Once you make up your mind, stick to the plan and move forward.",
                "It is hard to make up your mind when every option has clear advantages.",
                "You need to make up your mind before the registration deadline closes."
            ],
            "accurate": [
                "Please double-check the figures so our report stays completely accurate.",
                "Her summary of the meeting was short, clear, and remarkably accurate.",
                "Using reliable sources helps keep your translation accurate and natural.",
                "An accurate estimate saves the whole team from unexpected delays later."
            ]
        ]

        if let curatedList = curatedBank[lower], !curatedList.isEmpty {
            return curatedList[combinedSeed % curatedList.count]
        }

        let subjects = ["Liam", "Maya", "Noah", "Sara", "Daniel", "Nadia", "Ethan", "Layla"]
        let settings = [
            "during the team meeting",
            "while reviewing the notes",
            "in yesterday's conversation",
            "before the project deadline",
            "during our study session",
            "in a real-world discussion"
        ]
        let subject = subjects[combinedSeed % subjects.count]
        let setting = settings[(combinedSeed / 7) % settings.count]

        let places = ["japan", "brazil", "mexico", "chile", "egypt", "canada", "spain", "france", "germany", "italy", "korea", "china", "england", "london", "cairo", "tokyo"]
        if places.contains(lower) {
            let placeTemplates = [
                "\(subject) shared stories \(setting) about how memorable \(clean) felt last spring.",
                "If \(subject) visits \(clean) again, exploring the local culture will be the top priority.",
                "Many travelers say \(clean) surprises visitors with its history and energy.",
                "While planning the trip, \(subject) highlighted two useful phrases for \(clean)."
            ]
            return placeTemplates[combinedSeed % placeTemplates.count]
        }

        if isPhrase || wordCount >= 2 {
            let phraseTemplates = [
                "\(subject) used the expression “\(clean)” \(setting) to make the point clear.",
                "Hearing “\(clean)” \(setting) showed how naturally native speakers use it.",
                "\(subject) wrote down “\(clean)” \(setting) to practice it in everyday conversation.",
                "Knowing when to say “\(clean)” can make your English sound much more natural."
            ]
            return phraseTemplates[combinedSeed % phraseTemplates.count]
        }

        let wordTemplates = [
            "\(subject) used the word “\(clean)” \(setting) to explain the idea clearly.",
            "Seeing “\(clean)” in context \(setting) made its exact meaning easy to remember.",
            "\(subject) chose the word “\(clean)” \(setting) because it fit the situation best.",
            "Practicing “\(clean)” in a clear sentence helps lock it into active memory."
        ]
        return wordTemplates[combinedSeed % wordTemplates.count]
    }
}

enum AIQuestionKind: String, CaseIterable {
    case meaning = "Meaning"
    case fillBlank = "Fill Blank"
    case listenPick = "Audio"
}

struct AIExamQuestion: Identifiable {
    let id = UUID()
    let entry: VocabEntry
    let kind: AIQuestionKind
    let prompt: String
    let options: [String]
    let correctAnswer: String
}

enum SmartExamCoach {
    static func rankByWeakness(_ entries: [VocabEntry]) -> [VocabEntry] {
        entries.sorted {
            if $0.aiPriorityScore == $1.aiPriorityScore {
                return $0.nextReviewDate < $1.nextReviewDate
            }
            return $0.aiPriorityScore > $1.aiPriorityScore
        }
    }

    static func masteryHealthPercent(for entries: [VocabEntry]) -> Int {
        guard !entries.isEmpty else { return 0 }
        let totalScore = entries.reduce(0.0) { partial, item in
            let easeRatio = min(1.0, max(0.0, (item.easeFactor - 1.3) / 1.5))
            let repBonus = min(0.35, Double(item.repetitions) * 0.1)
            let masterBonus = item.mastered ? 0.25 : 0.0
            return partial + min(1.0, easeRatio * 0.4 + repBonus + masterBonus)
        }
        return Int(((totalScore / Double(entries.count)) * 100).rounded())
    }

    static func coachHeadline(for entries: [VocabEntry]) -> String {
        guard !entries.isEmpty else {
            return "Add your first words to activate your LexiCunning study coach."
        }
        let weakCount = entries.filter(\.isWeakEntry).count
        let health = masteryHealthPercent(for: entries)
        if weakCount >= 3 {
            return "Health \(health)% • \(weakCount) weak items need a rescue drill."
        } else if weakCount > 0 {
            return "Health \(health)% • \(weakCount) item(s) flagged for extra focus."
        } else {
            return "Health \(health)% • Strong recall! Ready for a mixed challenge."
        }
    }

    private static func containsArabic(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x0600...0x06FF).contains(scalar.value) ||
            (0x0750...0x077F).contains(scalar.value) ||
            (0x08A0...0x08FF).contains(scalar.value)
        }
    }

    private static func pickDistractors(
        for target: VocabEntry,
        from allEntries: [VocabEntry],
        keyPath: KeyPath<VocabEntry, String>,
        referenceText: String
    ) -> [String] {
        let targetIsArabic = containsArabic(referenceText)
        let targetValue = referenceText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let others = allEntries.filter {
            $0.id != target.id &&
            $0[keyPath: keyPath].trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != targetValue
        }

        let sameScript = others.filter { containsArabic($0[keyPath: keyPath]) == targetIsArabic }
        let fallbackScript = others.filter { containsArabic($0[keyPath: keyPath]) != targetIsArabic }

        var chosen: [String] = []
        var seen: Set<String> = [targetValue]

        for candidate in (sameScript.shuffled() + fallbackScript.shuffled()) {
            let text = candidate[keyPath: keyPath].trimmingCharacters(in: .whitespacesAndNewlines)
            let key = text.lowercased()
            guard !text.isEmpty, !seen.contains(key) else { continue }
            seen.insert(key)
            chosen.append(text)
            if chosen.count == 2 { break }
        }

        if chosen.count < 2 {
            let englishBackups = [
                "Postpone until tomorrow",
                "Explain in simple terms",
                "Avoid making a decision",
                "Complete ahead of schedule"
            ]
            let arabicBackups = [
                "يؤجل القرار لوقت لاحق",
                "يشرح الفكرة بوضوح",
                "يتجنب المخاطرة",
                "ينجز المهمة بنجاح"
            ]
            let backups = targetIsArabic ? arabicBackups : englishBackups
            for backup in backups.shuffled() {
                let key = backup.lowercased()
                if !seen.contains(key) {
                    seen.insert(key)
                    chosen.append(backup)
                }
                if chosen.count == 2 { break }
            }
        }

        return chosen
    }

    static func buildExam(from allEntries: [VocabEntry], questionCount: Int = 6) -> [AIExamQuestion] {
        guard allEntries.count >= 2 else { return [] }

        let ranked = rankByWeakness(allEntries)
        let pool = Array(ranked.prefix(max(questionCount, min(allEntries.count, questionCount + 3))))
        let selected = Array(pool.shuffled().prefix(min(questionCount, allEntries.count)))

        return selected.enumerated().map { index, target in
            let availableKinds: [AIQuestionKind]
            if target.maskedExample != nil {
                availableKinds = [.meaning, .fillBlank, .listenPick]
            } else {
                availableKinds = [.meaning, .listenPick]
            }

            let chosenKind = availableKinds[index % availableKinds.count]

            switch chosenKind {
            case .meaning:
                let wrongMeanings = pickDistractors(
                    for: target,
                    from: allEntries,
                    keyPath: \.meaning,
                    referenceText: target.meaning
                )
                let options = ([target.meaning] + wrongMeanings).shuffled()
                return AIExamQuestion(
                    entry: target,
                    kind: .meaning,
                    prompt: "Choose the accurate meaning for “\(target.english)”",
                    options: options,
                    correctAnswer: target.meaning
                )

            case .fillBlank:
                if let masked = target.maskedExample {
                    let wrongWords = pickDistractors(
                        for: target,
                        from: allEntries,
                        keyPath: \.english,
                        referenceText: target.english
                    )
                    let options = ([target.english] + wrongWords).shuffled()
                    return AIExamQuestion(
                        entry: target,
                        kind: .fillBlank,
                        prompt: "“\(masked)”",
                        options: options,
                        correctAnswer: target.english
                    )
                } else {
                    let wrongMeanings = pickDistractors(
                        for: target,
                        from: allEntries,
                        keyPath: \.meaning,
                        referenceText: target.meaning
                    )
                    let options = ([target.meaning] + wrongMeanings).shuffled()
                    return AIExamQuestion(
                        entry: target,
                        kind: .meaning,
                        prompt: "Choose the accurate meaning for “\(target.english)”",
                        options: options,
                        correctAnswer: target.meaning
                    )
                }

            case .listenPick:
                let wrongWords = pickDistractors(
                    for: target,
                    from: allEntries,
                    keyPath: \.english,
                    referenceText: target.english
                )
                let options = ([target.english] + wrongWords).shuffled()
                return AIExamQuestion(
                    entry: target,
                    kind: .listenPick,
                    prompt: "Listen carefully and tap what you hear",
                    options: options,
                    correctAnswer: target.english
                )
            }
        }
    }
}

final class SpeechManager: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = SpeechManager()
    @Published var speakingKey: String?

    private let synthesizer = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    private func preferredAmericanMaleVoice() -> AVSpeechSynthesisVoice? {
        let usVoices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en-US") }
        let preferredNames = ["Alex", "Aaron", "Evan", "Nathan", "Tom"]

        for name in preferredNames {
            if let match = usVoices.first(where: { $0.name.localizedCaseInsensitiveContains(name) }) {
                return match
            }
        }

        if let maleVoice = usVoices.first(where: { $0.gender == .male }) {
            return maleVoice
        }

        return AVSpeechSynthesisVoice(language: "en-US")
    }

    func speak(_ text: String, key: String, language: String = "en-US") {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
            if speakingKey == key {
                speakingKey = nil
                return
            }
        }

        let utterance = AVSpeechUtterance(string: trimmed)
        if language.hasPrefix("en-US") {
            utterance.voice = preferredAmericanMaleVoice()
        } else {
            utterance.voice = AVSpeechSynthesisVoice(language: language)
        }
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.94
        speakingKey = key
        synthesizer.speak(utterance)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            self.speakingKey = nil
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            self.speakingKey = nil
        }
    }
}

enum VocabStorage {
    static var defaultEntries: [VocabEntry] {
        SharedVocabStore.defaultEntries.map(VocabEntry.init(shared:))
    }

    static func load() -> [VocabEntry] {
        let items = SharedVocabStore.loadEntries().map(VocabEntry.init(shared:))
        return items.isEmpty ? defaultEntries : items
    }

    static func save(_ entries: [VocabEntry]) {
        SharedVocabStore.saveEntries(entries.map(\.asSharedEntry))
    }

    static func exportJSON(_ entries: [VocabEntry]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(entries),
              let text = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return text
    }

    static func importJSON(_ jsonText: String, into existing: [VocabEntry]) -> Result<([VocabEntry], Int), Error> {
        guard let data = jsonText.data(using: .utf8) else {
            return .failure(NSError(domain: "LexiCunning", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid UTF-8 text."]))
        }
        do {
            let decoded = try JSONDecoder().decode([VocabEntry].self, from: data)
            var merged = existing
            var addedCount = 0
            let existingEnglish = Set(existing.map { $0.english.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })

            for var item in decoded {
                let key = item.english.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard !key.isEmpty, !existingEnglish.contains(key) else { continue }
                if merged.contains(where: { $0.id == item.id }) {
                    item.id = UUID()
                }
                merged.insert(item, at: 0)
                addedCount += 1
            }
            return .success((merged, addedCount))
        } catch {
            return .failure(error)
        }
    }

    static func parseBulkLines(_ rawText: String) -> [VocabEntry] {
        rawText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .compactMap { line in
                let parts = line.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                guard parts.count >= 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
                let eng = parts[0]
                let mean = parts[1]
                let ex = parts.count >= 3 ? parts[2] : ""
                let phraseFlag = eng.split(separator: " ").count >= 2
                return VocabEntry(english: eng, meaning: mean, example: ex, isPhrase: phraseFlag)
            }
    }
}