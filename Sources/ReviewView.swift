import SwiftUI

struct ReviewView: View {
    @Binding var entries: [VocabEntry]
    @AppStorage("reviewed_entry_ids_v1") private var storedReviewedIDs = "[]"
    @AppStorage("ai_streak_days_v1") private var streakDays = 1
    @AppStorage("ai_last_active_day_v1") private var lastActiveDay = ""
    @ObservedObject private var speech = SpeechManager.shared

    @State private var currentPos = 0
    @State private var showMeaning = false
    @State private var mode: ReviewMode = .flashcard
    @State private var selectedChoice: String?
    @State private var activeFillBlankChoices: [String] = []
    @State private var fillBlankChoiceKey: String = ""
    @State private var isGeneratingOnlineExample = false

    @State private var selectedExamLength = 6
    @State private var examQuestions: [AIExamQuestion] = []
    @State private var examIndex = 0
    @State private var examPickedOption: String?
    @State private var examCorrectCount = 0
    @State private var missedEntriesInExam: [VocabEntry] = []
    @State private var examFinished = false
    @State private var examGeneratedExample = ""
    @State private var isGeneratingExamExample = false

    enum ReviewMode: String, CaseIterable {
        case flashcard = "Flashcard"
        case fillBlank = "Fill Blank"
        case aiExam = "AI Exam"
    }

    private var reviewedIDs: Set<UUID> {
        get {
            guard let data = storedReviewedIDs.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode([UUID].self, from: data) else {
                return []
            }
            return Set(decoded)
        }
        set {
            let validIDs = Set(entries.map(\.id))
            let cleaned = Array(newValue.intersection(validIDs))
            if let data = try? JSONEncoder().encode(cleaned),
               let raw = String(data: data, encoding: .utf8) {
                storedReviewedIDs = raw
            }
        }
    }

    private var activeReviewedCount: Int {
        let validIDs = Set(entries.map(\.id))
        return reviewedIDs.intersection(validIDs).count
    }

    private var orderedEntries: [VocabEntry] {
        SmartExamCoach.rankByWeakness(entries)
    }

    private var weakestEntries: [VocabEntry] {
        let weak = orderedEntries.filter(\.isWeakEntry)
        return weak.isEmpty ? Array(orderedEntries.prefix(3)) : weak
    }

    private var currentItem: VocabEntry? {
        guard !orderedEntries.isEmpty else { return nil }
        let safeIdx = min(max(currentPos, 0), orderedEntries.count - 1)
        return orderedEntries[safeIdx]
    }

    private var activeExamQuestion: AIExamQuestion? {
        guard mode == .aiExam, !examFinished, !examQuestions.isEmpty else { return nil }
        return examQuestions[min(examIndex, examQuestions.count - 1)]
    }

    private func buildChoices(for target: VocabEntry) -> [String] {
        let distractors = entries
            .filter { $0.id != target.id }
            .map(\.english)
            .shuffled()
            .prefix(2)
        return ([target.english] + distractors).shuffled()
    }

    private func prepareFillBlankChoicesIfNeeded(for item: VocabEntry) {
        let key = "\(item.id.uuidString)-\(item.english)-\(entries.count)"
        if fillBlankChoiceKey != key || activeFillBlankChoices.isEmpty {
            fillBlankChoiceKey = key
            activeFillBlankChoices = buildChoices(for: item)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                LinearGradient(
                    colors: [Color.indigo.opacity(0.08), Color.purple.opacity(0.05), Color(.systemGroupedBackground)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                VStack(spacing: 6) {
                    fixedHeaderSection

                    if let question = activeExamQuestion, examPickedOption != nil {
                        fixedExamNextBar(for: question)
                    }

                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 6) {
                            if mode == .aiExam {
                                aiExamSection
                            } else if let item = currentItem {
                                reviewCard(item)
                            } else {
                                emptyReviewState
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 6)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                    if mode == .flashcard, currentItem != nil {
                        fixedRevealMeaningButton
                            .padding(.bottom, 1)
                    }

                    if mode != .aiExam, let item = currentItem {
                        ratingBar(for: item)
                            .padding(.top, 1)
                            .padding(.bottom, 56)
                    } else {
                        Spacer()
                            .frame(height: 56)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 2)
            }
            .navigationTitle("LexiCunning Review")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                touchDailyStreak()
                normalizePosition()
                if mode == .fillBlank, let item = currentItem {
                    prepareFillBlankChoicesIfNeeded(for: item)
                }
            }
            .onChange(of: entries.count) { _ in
                normalizePosition()
                fillBlankChoiceKey = ""
            }
            .onChange(of: currentPos) { _ in
                selectedChoice = nil
                fillBlankChoiceKey = ""
                if mode == .fillBlank, let item = currentItem {
                    prepareFillBlankChoicesIfNeeded(for: item)
                }
            }
            .onDisappear {
                showMeaning = false
                selectedChoice = nil
            }
        }
    }

    private var fixedRevealMeaningButton: some View {
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                showMeaning.toggle()
            }
        } label: {
            Label(showMeaning ? "Hide Meaning" : "Reveal Meaning", systemImage: showMeaning ? "eye.slash.fill" : "eye.fill")
                .font(.subheadline.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
        }
        .buttonStyle(.borderedProminent)
        .padding(.horizontal)
    }

    private var fixedHeaderSection: some View {
        VStack(spacing: 6) {
            topHeader
            dailyFocusCard

            Picker("Mode", selection: $mode) {
                ForEach(ReviewMode.allCases, id: \.self) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .onChange(of: mode) { newMode in
                showMeaning = false
                selectedChoice = nil
                fillBlankChoiceKey = ""
                examGeneratedExample = ""
                if newMode == .fillBlank, let item = currentItem {
                    prepareFillBlankChoicesIfNeeded(for: item)
                } else if newMode == .aiExam {
                    startSmartExam(customPool: nil, count: selectedExamLength)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func fixedExamNextBar(for question: AIExamQuestion) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(question.entry.english)
                    .font(.caption.bold())
                    .lineLimit(1)
                Text(question.entry.meaning)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Button {
                advanceExam()
            } label: {
                HStack(spacing: 4) {
                    Text(examIndex + 1 < examQuestions.count ? "Next" : "Finish")
                        .font(.caption.bold())
                    Image(systemName: "arrow.right")
                        .font(.caption2.bold())
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(.indigo)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.indigo.opacity(0.22), lineWidth: 1)
        )
        .padding(.horizontal)
    }

    private var counterLabelText: String {
        if mode == .aiExam, !examQuestions.isEmpty, !examFinished {
            return "\(examIndex + 1)/\(examQuestions.count)"
        } else if !orderedEntries.isEmpty {
            let safeIdx = min(max(currentPos, 0), orderedEntries.count - 1)
            return "\(safeIdx + 1)/\(orderedEntries.count)"
        }
        return ""
    }

    private var topHeader: some View {
        HStack(spacing: 5) {
            Label("\(streakDays)d Streak", systemImage: "bolt.fill")
                .font(.caption2.bold().monospacedDigit())
                .foregroundStyle(.indigo)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: true, vertical: false)

            Button("Reset") {
                resetSession()
            }
            .font(.system(size: 10, weight: .bold))
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .fixedSize(horizontal: true, vertical: false)

            Spacer()
                .frame(width: 4)

            Label("Rev: \(activeReviewedCount)", systemImage: "flame.fill")
                .font(.system(size: 10, weight: .bold).monospacedDigit())
                .foregroundStyle(.orange)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 4)

            if !counterLabelText.isEmpty {
                Text(counterLabelText)
                    .font(.caption2.bold().monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(minWidth: 40, alignment: .trailing)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal)
    }

    private var dailyFocusCard: some View {
        let topWeak = Array(weakestEntries.prefix(3))
        let health = SmartExamCoach.masteryHealthPercent(for: entries)

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Daily AI Focus", systemImage: "sparkles")
                    .font(.caption.bold())
                    .foregroundStyle(.indigo)
                Spacer()
                Text("Health \(health)%")
                    .font(.caption2.bold().monospacedDigit())
                    .foregroundStyle(health >= 70 ? .green : .orange)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            if !topWeak.isEmpty {
                HStack(spacing: 6) {
                    ForEach(topWeak) { item in
                        Button {
                            speech.speak(item.english, key: "focus-\(item.id)")
                        } label: {
                            HStack(spacing: 4) {
                                Text(item.english)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                Image(systemName: "speaker.wave.2.fill")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.indigo)
                            }
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.indigo.opacity(0.1))
                            .foregroundStyle(.primary)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                }
            }

            HStack(spacing: 8) {
                Button {
                    mode = .aiExam
                    selectedExamLength = 5
                    startSmartExam(customPool: nil, count: 5)
                } label: {
                    Text("5 Qs")
                        .font(.caption.bold())
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 28)
                }
                .buttonStyle(.borderedProminent)
                .tint(.indigo)

                Button {
                    mode = .aiExam
                    selectedExamLength = 10
                    startSmartExam(customPool: nil, count: 10)
                } label: {
                    Text("10 Qs")
                        .font(.caption.bold())
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 28)
                }
                .buttonStyle(.bordered)

                if entries.count >= 2 {
                    Button {
                        mode = .aiExam
                        let pool = weakestEntries.count >= 2 ? weakestEntries : entries
                        startSmartExam(customPool: pool, count: min(5, pool.count))
                    } label: {
                        Text("Rescue")
                            .font(.caption.bold())
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 28)
                    }
                    .buttonStyle(.bordered)
                    .tint(.orange)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(10)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal)
    }

    // MARK: - AI Smart Exam Section

    @ViewBuilder
    private var aiExamSection: some View {
        if entries.count < 2 {
            VStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 34))
                    .foregroundStyle(.indigo)
                Text("Add More Words First")
                    .font(.subheadline.bold())
                Text("AI Exam needs at least 2 entries.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(20)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal)
        } else if examFinished {
            examSummaryCard
        } else if !examQuestions.isEmpty {
            let question = examQuestions[min(examIndex, examQuestions.count - 1)]

            VStack(spacing: 8) {
                HStack {
                    Button {
                        generateInfiniteOnlineExampleForExam(question: question)
                    } label: {
                        HStack(spacing: 4) {
                            if isGeneratingExamExample {
                                ProgressView()
                                    .scaleEffect(0.7)
                            } else {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 10, weight: .bold))
                            }
                            Text("AI \(question.kind.rawValue)")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.indigo.opacity(0.15))
                        .foregroundStyle(.indigo)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isGeneratingExamExample)

                    Spacer()

                    Text("Score: \(examCorrectCount)")
                        .font(.caption.bold().monospacedDigit())
                        .foregroundStyle(.green)
                }

                Text(question.prompt)
                    .font(.subheadline.weight(.bold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)

                if !examGeneratedExample.isEmpty {
                    Text("“\(examGeneratedExample)”")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.indigo)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity)
                        .background(Color.indigo.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                if question.kind == .listenPick {
                    Button {
                        speech.speak(question.entry.english, key: "exam-\(question.id)")
                    } label: {
                        Label("Listen", systemImage: "speaker.wave.3.fill")
                            .font(.caption.bold())
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.indigo)
                }

                VStack(spacing: 6) {
                    ForEach(question.options, id: \.self) { option in
                        let isPicked = examPickedOption == option
                        let isCorrect = option.caseInsensitiveCompare(question.correctAnswer) == .orderedSame
                        let hasAnswered = examPickedOption != nil

                        Button {
                            guard !hasAnswered else { return }
                            handleExamAnswer(option: option, for: question)
                        } label: {
                            HStack(spacing: 8) {
                                Text(option)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 6)
                                if hasAnswered && isCorrect {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.body)
                                        .foregroundStyle(.green)
                                } else if isPicked && !isCorrect {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.body)
                                        .foregroundStyle(.red)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 37, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(examOptionBackground(hasAnswered: hasAnswered, isPicked: isPicked, isCorrect: isCorrect))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(examOptionBorder(hasAnswered: hasAnswered, isPicked: isPicked, isCorrect: isCorrect), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(13)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: .black.opacity(0.06), radius: 10, x: 0, y: 4)
            .padding(.horizontal)
        }
    }

    private func generateInfiniteOnlineExampleForExam(question: AIExamQuestion) {
        guard !isGeneratingExamExample else { return }
        isGeneratingExamExample = true
        let eng = question.entry.english
        let mean = question.entry.meaning
        let phrase = question.entry.isPhrase
        let randomSalt = Int.random(in: 1...999_999)

        Task {
            let generated = await AdvancedAISentenceEngine.generateOnlineExample(
                for: eng,
                meaning: mean,
                isPhrase: phrase,
                salt: randomSalt
            )
            await MainActor.run {
                if !generated.isEmpty {
                    examGeneratedExample = generated
                    if let idx = entries.firstIndex(where: { $0.id == question.entry.id }) {
                        entries[idx].example = generated
                        VocabStorage.save(entries)
                    }
                }
                isGeneratingExamExample = false
            }
        }
    }

    private func examOptionBackground(hasAnswered: Bool, isPicked: Bool, isCorrect: Bool) -> Color {
        if hasAnswered && isCorrect {
            return Color.green.opacity(0.16)
        }
        if isPicked && !isCorrect {
            return Color.red.opacity(0.16)
        }
        return Color(.tertiarySystemFill).opacity(0.75)
    }

    private func examOptionBorder(hasAnswered: Bool, isPicked: Bool, isCorrect: Bool) -> Color {
        if hasAnswered && isCorrect {
            return Color.green.opacity(0.55)
        }
        if isPicked && !isCorrect {
            return Color.red.opacity(0.55)
        }
        return Color.primary.opacity(0.08)
    }

    private var examSummaryCard: some View {
        let total = max(1, examQuestions.count)
        let accuracy = Int((Double(examCorrectCount) / Double(total)) * 100)

        return VStack(spacing: 10) {
            Image(systemName: accuracy >= 70 ? "rosette" : "flame.fill")
                .font(.system(size: 32))
                .foregroundStyle(accuracy >= 70 ? .green : .orange)

            Text("Exam Complete — \(accuracy)%")
                .font(.headline.bold())

            Text("\(examCorrectCount) / \(examQuestions.count) correct")
                .font(.caption)
                .foregroundStyle(.secondary)

            if !missedEntriesInExam.isEmpty {
                Button {
                    startSmartExam(customPool: missedEntriesInExam, count: min(5, missedEntriesInExam.count))
                } label: {
                    Label("Rescue Weak (\(missedEntriesInExam.count))", systemImage: "arrow.counterclockwise")
                        .font(.caption.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
            }

            Button {
                startSmartExam(customPool: nil, count: selectedExamLength)
            } label: {
                Label("New Exam", systemImage: "sparkles")
                    .font(.caption.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal)
    }

    private func startSmartExam(customPool: [VocabEntry]?, count: Int) {
        let source = customPool ?? entries
        examQuestions = SmartExamCoach.buildExam(from: source, questionCount: count)
        examIndex = 0
        examPickedOption = nil
        examCorrectCount = 0
        missedEntriesInExam = []
        examFinished = false
        examGeneratedExample = ""
        touchDailyStreak()
    }

    private func handleExamAnswer(option: String, for question: AIExamQuestion) {
        examPickedOption = option
        let isCorrect = option.caseInsensitiveCompare(question.correctAnswer) == .orderedSame

        if let idx = entries.firstIndex(where: { $0.id == question.entry.id }) {
            entries[idx].applyReview(rating: isCorrect ? .good : .hard)
            VocabStorage.save(entries)
        }

        var updatedIDs = reviewedIDs
        updatedIDs.insert(question.entry.id)
        storedReviewedIDs = {
            let validIDs = Set(entries.map(\.id))
            let cleaned = Array(updatedIDs.intersection(validIDs))
            guard let data = try? JSONEncoder().encode(cleaned),
                  let raw = String(data: data, encoding: .utf8) else { return "[]" }
            return raw
        }()

        if isCorrect {
            examCorrectCount += 1
        } else if !missedEntriesInExam.contains(where: { $0.id == question.entry.id }) {
            missedEntriesInExam.append(question.entry)
        }
    }

    private func advanceExam() {
        examGeneratedExample = ""
        if examIndex + 1 < examQuestions.count {
            examIndex += 1
            examPickedOption = nil
        } else {
            examFinished = true
        }
    }

    // MARK: - Flashcard & Fill Blank

    private func reviewCard(_ item: VocabEntry) -> some View {
        let isSpeaking = speech.speakingKey == "rev-\(item.id)"

        return VStack(spacing: 8) {
            HStack {
                Text(item.isPhrase ? "PHRASE" : "WORD")
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.indigo.opacity(0.14))
                    .foregroundStyle(.indigo)
                    .clipShape(Capsule())

                Spacer()

                Button {
                    refreshOnlineExample(for: item)
                } label: {
                    if isGeneratingOnlineExample {
                        ProgressView()
                            .scaleEffect(0.75)
                    } else {
                        Label("AI Example", systemImage: "sparkles")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .tint(.indigo)
                .disabled(isGeneratingOnlineExample)

                Button {
                    speech.speak(item.english, key: "rev-\(item.id)")
                } label: {
                    Image(systemName: isSpeaking ? "speaker.wave.3.fill" : "speaker.wave.2.fill")
                        .font(.body)
                        .foregroundStyle(.indigo)
                }
                .buttonStyle(.borderless)
            }

            if mode == .fillBlank, let masked = item.maskedExample {
                Text("“\(masked)”")
                    .font(.caption.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)

                let opts = activeFillBlankChoices.isEmpty ? buildChoices(for: item) : activeFillBlankChoices
                if opts.count >= 2 {
                    VStack(spacing: 6) {
                        ForEach(opts, id: \.self) { option in
                            let isPicked = selectedChoice == option
                            let isCorrect = option.caseInsensitiveCompare(item.english) == .orderedSame

                            Button {
                                selectedChoice = option
                                if isCorrect {
                                    showMeaning = true
                                }
                            } label: {
                                HStack {
                                    Text(option)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                    Spacer()
                                    if isPicked {
                                        Image(systemName: isCorrect ? "checkmark.circle.fill" : "xmark.circle.fill")
                                            .font(.caption)
                                            .foregroundStyle(isCorrect ? .green : .red)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(Color(.tertiarySystemFill).opacity(0.75))
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else {
                Text(item.english)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)

                if !item.example.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("“\(item.example)”")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 0)

            Divider()

            if showMeaning {
                VStack(spacing: 2) {
                    Text(item.meaning)
                        .font(.subheadline.bold())
                        .foregroundStyle(.green)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    if mode == .fillBlank {
                        Text(item.english)
                            .font(.caption2.bold())
                            .foregroundStyle(.indigo)
                    }
                }
            } else {
                Text(mode == .fillBlank ? "Pick an option" : "Tap Reveal Meaning")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: mode == .flashcard ? 195 : nil)
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.06), radius: 10, x: 0, y: 4)
        .padding(.horizontal)
        .onAppear {
            if mode == .fillBlank {
                prepareFillBlankChoicesIfNeeded(for: item)
            }
        }
    }

    private func refreshOnlineExample(for item: VocabEntry) {
        guard !isGeneratingOnlineExample else { return }
        isGeneratingOnlineExample = true
        let targetID = item.id
        let eng = item.english
        let mean = item.meaning
        let phrase = item.isPhrase
        let randomSalt = Int.random(in: 1...999_999)

        Task {
            let newExample = await AdvancedAISentenceEngine.generateOnlineExample(
                for: eng,
                meaning: mean,
                isPhrase: phrase,
                salt: randomSalt
            )
            await MainActor.run {
                if let idx = entries.firstIndex(where: { $0.id == targetID }), !newExample.isEmpty {
                    entries[idx].example = newExample
                    VocabStorage.save(entries)
                }
                isGeneratingOnlineExample = false
            }
        }
    }

    private func ratingBar(for item: VocabEntry) -> some View {
        VStack(spacing: 4) {
            Text("How well did you recall it?")
                .font(.caption2)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                ForEach(VocabEntry.ReviewRating.allCases, id: \.self) { rating in
                    Button {
                        rateCurrentItem(item, rating: rating)
                    } label: {
                        VStack(spacing: 2) {
                            Text(rating.rawValue)
                                .font(.caption.bold())
                            Text(rating.subtitle)
                                .font(.system(size: 10))
                                .opacity(0.85)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(rating.color.opacity(0.15))
                        .foregroundStyle(rating.color)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal)
    }

    private var emptyReviewState: some View {
        VStack(spacing: 10) {
            Image(systemName: "rectangle.stack.badge.plus")
                .font(.system(size: 36))
                .foregroundStyle(.indigo)
            Text("Nothing to Review Yet")
                .font(.subheadline.bold())
            Text("Add words or phrases in Vocabulary.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(24)
    }

    private func touchDailyStreak() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: Date())

        if lastActiveDay.isEmpty {
            streakDays = max(1, streakDays)
            lastActiveDay = today
            return
        }

        if lastActiveDay == today {
            return
        }

        if let lastDate = formatter.date(from: lastActiveDay),
           let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date()) {
            let yesterdayStr = formatter.string(from: yesterday)
            let lastStr = formatter.string(from: lastDate)
            if lastStr == yesterdayStr {
                streakDays += 1
            } else {
                streakDays = 1
            }
        } else {
            streakDays = 1
        }
        lastActiveDay = today
    }

    private func normalizePosition() {
        if orderedEntries.isEmpty {
            currentPos = 0
        } else if currentPos >= orderedEntries.count {
            currentPos = 0
        } else if currentPos < 0 {
            currentPos = 0
        }
    }

    private func rateCurrentItem(_ item: VocabEntry, rating: VocabEntry.ReviewRating) {
        touchDailyStreak()
        guard let idx = entries.firstIndex(where: { $0.id == item.id }) else { return }
        entries[idx].applyReview(rating: rating)
        VocabStorage.save(entries)

        var updatedIDs = reviewedIDs
        updatedIDs.insert(item.id)
        storedReviewedIDs = {
            let validIDs = Set(entries.map(\.id))
            let cleaned = Array(updatedIDs.intersection(validIDs))
            guard let data = try? JSONEncoder().encode(cleaned),
                  let raw = String(data: data, encoding: .utf8) else { return "[]" }
            return raw
        }()

        showMeaning = false
        selectedChoice = nil
        fillBlankChoiceKey = ""
        if !orderedEntries.isEmpty {
            currentPos = (currentPos + 1) % orderedEntries.count
        }
    }

    private func resetSession() {
        showMeaning = false
        selectedChoice = nil
        fillBlankChoiceKey = ""
        examGeneratedExample = ""
        storedReviewedIDs = "[]"
        currentPos = 0
        if mode == .aiExam {
            startSmartExam(customPool: nil, count: selectedExamLength)
        }
    }
}