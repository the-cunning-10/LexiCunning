// VocabListView.swift
import SwiftUI
import UniformTypeIdentifiers

enum VocabFilter: String, CaseIterable {
    case all = "All"
    case due = "Due"
    case mastered = "Mastered"
}

enum AppAppearanceMode: String, CaseIterable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

struct VocabListView: View {
    @Binding var entries: [VocabEntry]
    @AppStorage("lexicunning_appearance_mode_v1") private var storedAppearance = AppAppearanceMode.system.rawValue
    @ObservedObject private var speech = SpeechManager.shared

    @State private var filter: VocabFilter = .all
    @State private var searchText = ""
    @State private var showAddSheet = false
    @State private var editingEntry: VocabEntry?
    @State private var showGeminiSettingsSheet = false
    @State private var apiKeyInput = AdvancedAISentenceEngine.resolvedAPIKey
    @State private var statusBannerText: String?
    @State private var isTestingGemini = false
    @State private var isGeneratingAllExamples = false

    @State private var isSelectionMode = false
    @State private var selectedIDs: Set<UUID> = []
    @State private var showDeleteConfirmation = false
    @State private var showFileImporter = false

    private var currentAppearance: AppAppearanceMode {
        AppAppearanceMode(rawValue: storedAppearance) ?? .system
    }

    private var dueCount: Int {
        entries.filter(\.isDueForReview).count
    }

    private var masteredCount: Int {
        entries.filter(\.mastered).count
    }

    private var filteredEntries: [VocabEntry] {
        entries.filter { item in
            let matchesFilter: Bool
            switch filter {
            case .all:
                matchesFilter = true
            case .due:
                matchesFilter = item.isDueForReview
            case .mastered:
                matchesFilter = item.mastered
            }

            let trimmedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedSearch.isEmpty else { return matchesFilter }

            let matchesQuery =
                item.english.localizedCaseInsensitiveContains(trimmedSearch) ||
                item.meaning.localizedCaseInsensitiveContains(trimmedSearch) ||
                item.example.localizedCaseInsensitiveContains(trimmedSearch)

            return matchesFilter && matchesQuery
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 14) {
                        summaryStatsRow

                        Picker("Filter", selection: $filter) {
                            ForEach(VocabFilter.allCases, id: \.self) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                        .pickerStyle(.segmented)

                        if isSelectionMode {
                            selectionToolbar
                        }

                        if let banner = statusBannerText {
                            HStack(spacing: 8) {
                                Image(systemName: "sparkles")
                                    .foregroundStyle(.indigo)
                                Text(banner)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.primary)
                                Spacer()
                                Button {
                                    statusBannerText = nil
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(10)
                            .background(Color.indigo.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        if filteredEntries.isEmpty {
                            emptyStateView
                        } else {
                            LazyVStack(spacing: 12) {
                                ForEach(filteredEntries) { item in
                                    entryCard(item)
                                }
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.top, 8)
                    .padding(.bottom, 112)
                }
                .searchable(text: $searchText, prompt: "Search words or phrases")
            }
            .navigationTitle("LexiCunning")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if isSelectionMode {
                        Button("Cancel") {
                            exitSelectionMode()
                        }
                        .font(.subheadline.weight(.semibold))
                    } else {
                        Menu {
                            Button {
                                apiKeyInput = AdvancedAISentenceEngine.resolvedAPIKey
                                showGeminiSettingsSheet = true
                            } label: {
                                Label("Gemini API Key", systemImage: "key.fill")
                            }

                            Menu {
                                ForEach(AppAppearanceMode.allCases, id: \.self) { mode in
                                    Button {
                                        storedAppearance = mode.rawValue
                                        statusBannerText = "Appearance set to \(mode.rawValue)."
                                    } label: {
                                        HStack {
                                            Text(mode.rawValue)
                                            if currentAppearance == mode {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            } label: {
                                Label("Appearance (\(currentAppearance.rawValue))", systemImage: "circle.lefthalf.filled")
                            }

                            Button {
                                isSelectionMode = true
                                selectedIDs.removeAll()
                            } label: {
                                Label("Select & Delete", systemImage: "checkmark.circle.badge.xmark")
                            }
                            .disabled(entries.isEmpty)

                            Divider()

                            Button {
                                exportLexiCunning()
                            } label: {
                                Label("Export", systemImage: "square.and.arrow.up")
                            }
                            .disabled(entries.isEmpty)

                            Button {
                                triggerLexiCunningImport()
                            } label: {
                                Label("Import", systemImage: "square.and.arrow.down")
                            }

                            Divider()

                            Button {
                                regenerateExamplesForAll()
                            } label: {
                                Label(
                                    isGeneratingAllExamples ? "Generating Examples..." : "Refresh All AI Examples",
                                    systemImage: "sparkles"
                                )
                            }
                            .disabled(isGeneratingAllExamples || entries.isEmpty)
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.body.weight(.semibold))
                                .frame(width: 34, height: 34)
                                .background(Color.indigo.opacity(0.14))
                                .foregroundStyle(.indigo)
                                .clipShape(Circle())
                        }
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    if isSelectionMode {
                        Button(role: .destructive) {
                            showDeleteConfirmation = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "trash.fill")
                                Text("Delete (\(selectedIDs.count))")
                            }
                            .font(.caption.bold())
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        .disabled(selectedIDs.isEmpty)
                    } else {
                        Button {
                            showAddSheet = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.body.weight(.bold))
                                .frame(width: 34, height: 34)
                                .background(Color.indigo)
                                .foregroundStyle(.white)
                                .clipShape(Circle())
                        }
                    }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.json, .plainText, .data],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let fileURL = urls.first else { return }
                    applyImport(from: fileURL)
                case .failure(let error):
                    statusBannerText = "Import failed: \(error.localizedDescription)"
                }
            }
            .confirmationDialog(
                "Delete \(selectedIDs.count) selected item(s)?",
                isPresented: $showDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete Selected", role: .destructive) {
                    deleteSelectedEntries()
                }
                Button("Cancel", role: .cancel) {}
            }
            .sheet(isPresented: $showAddSheet) {
                EntryEditorSheet(title: "New Entry") { newEntry in
                    entries.insert(newEntry, at: 0)
                    VocabStorage.save(entries)
                }
            }
            .sheet(item: $editingEntry) { item in
                EntryEditorSheet(title: "Edit Entry", existing: item) { updated in
                    if let idx = entries.firstIndex(where: { $0.id == updated.id }) {
                        entries[idx] = updated
                        VocabStorage.save(entries)
                    }
                }
            }
            .sheet(isPresented: $showGeminiSettingsSheet) {
                geminiSettingsSheet
            }
        }
    }

    private func exportLexiCunning() {
        guard !entries.isEmpty,
              let fileURL = VocabFileTransfer.writeLexiCunningFile(entries: entries) else {
            statusBannerText = "Could not prepare \(VocabFileTransfer.fullFileName)."
            return
        }
        statusBannerText = "Prepared \(VocabFileTransfer.fullFileName) (\(entries.count) entries)."
        VocabFileTransfer.presentShareSheet(for: fileURL)
    }

    private func triggerLexiCunningImport() {
        if let localURL = VocabFileTransfer.localLexiCunningURL,
           FileManager.default.fileExists(atPath: localURL.path) {
            applyImport(from: localURL)
            return
        }
        showFileImporter = true
    }

    private func applyImport(from url: URL) {
        switch VocabFileTransfer.importFromFileURL(url, into: entries) {
        case .success(let result):
            entries = result.entries
            VocabStorage.save(entries)
            statusBannerText = "Imported \(result.addedCount) new item(s) from \(VocabFileTransfer.fullFileName)."
        case .failure(let error):
            statusBannerText = "Import error: \(error.localizedDescription)"
        }
    }

    private func toggleMastered(for item: VocabEntry) {
        guard let idx = entries.firstIndex(where: { $0.id == item.id }) else { return }
        let nextMastered = !entries[idx].mastered
        entries[idx].mastered = nextMastered

        if nextMastered {
            entries[idx].repetitions = max(entries[idx].repetitions, 3)
            entries[idx].intervalDays = max(entries[idx].intervalDays, 7)
            entries[idx].nextReviewDate = Date().addingTimeInterval(TimeInterval(entries[idx].intervalDays) * 86_400)
        } else {
            entries[idx].repetitions = 0
            entries[idx].intervalDays = 0
            entries[idx].nextReviewDate = Date()
        }

        VocabStorage.save(entries)
        statusBannerText = nextMastered
            ? "Marked “\(item.english)” as Mastered."
            : "Moved “\(item.english)” back to Learning."
    }

    private var selectionToolbar: some View {
        let allFilteredSelected = !filteredEntries.isEmpty && selectedIDs.count == filteredEntries.count

        return HStack(spacing: 12) {
            Text("\(selectedIDs.count) selected")
                .font(.caption.bold().monospacedDigit())
                .foregroundStyle(.indigo)
                .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 8)

            Button {
                if allFilteredSelected {
                    selectedIDs.removeAll()
                } else {
                    selectedIDs = Set(filteredEntries.map(\.id))
                }
            } label: {
                Text(allFilteredSelected ? "Clear All" : "Select All")
                    .font(.caption.bold())
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func toggleSelection(for id: UUID) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    private func deleteSelectedEntries() {
        let countBefore = entries.count
        entries.removeAll { selectedIDs.contains($0.id) }
        let removedCount = countBefore - entries.count
        VocabStorage.save(entries)
        selectedIDs.removeAll()
        isSelectionMode = false
        statusBannerText = "Deleted \(removedCount) entry(ies)."
    }

    private func exitSelectionMode() {
        isSelectionMode = false
        selectedIDs.removeAll()
    }

    private var summaryStatsRow: some View {
        HStack(spacing: 8) {
            statBox(title: "Total", value: "\(entries.count)", icon: "books.vertical.fill", tint: .indigo)
            statBox(title: "Due Now", value: "\(dueCount)", icon: "clock.badge.exclamationmark.fill", tint: .orange)
            statBox(title: "Mastered", value: "\(masteredCount)", icon: "rosette", tint: .green)
        }
    }

    private func statBox(title: String, value: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption2.bold())
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Text(value)
                .font(.title3.bold().monospacedDigit())
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func entryCard(_ item: VocabEntry) -> some View {
        let isSpeakingWord = speech.speakingKey == "list-\(item.id)"
        let isSpeakingExample = speech.speakingKey == "ex-\(item.id)"
        let isSelected = selectedIDs.contains(item.id)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                if isSelectionMode {
                    Button {
                        toggleSelection(for: item.id)
                    } label: {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(isSelected ? .indigo : .secondary)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.english)
                        .font(.headline.bold())
                        .foregroundStyle(.primary)

                    Text(item.meaning)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    Button {
                        speech.speak(item.english, key: "list-\(item.id)")
                    } label: {
                        Image(systemName: isSpeakingWord ? "speaker.wave.3.fill" : "speaker.wave.2.fill")
                            .font(.subheadline)
                            .foregroundStyle(.indigo)
                            .padding(7)
                            .background(Color.indigo.opacity(0.1))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Text(item.isPhrase ? "Phrase" : "Word")
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(item.isPhrase ? Color.purple.opacity(0.14) : Color.cyan.opacity(0.16))
                        .foregroundStyle(item.isPhrase ? .purple : .teal)
                        .clipShape(Capsule())
                }
            }

            HStack(spacing: 8) {
                Text("“\(item.example)”")
                    .font(.caption)
                    .foregroundStyle(.primary.opacity(0.85))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    speech.speak(item.example, key: "ex-\(item.id)")
                } label: {
                    Image(systemName: isSpeakingExample ? "speaker.wave.3.fill" : "play.circle.fill")
                        .font(.title3)
                        .foregroundStyle(isSpeakingExample ? .indigo : .secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(10)
            .background(Color(.tertiarySystemFill).opacity(0.65))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            Divider()

            HStack {
                HStack(spacing: 14) {
                    Button {
                        UIPasteboard.general.string = "\(item.english) — \(item.meaning)\n\(item.example)"
                        statusBannerText = "Copied “\(item.english)”."
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.indigo)
                    }
                    .buttonStyle(.plain)

                    Button {
                        editingEntry = item
                    } label: {
                        Label("Edit", systemImage: "pencil")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.indigo)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Button {
                    toggleMastered(for: item)
                } label: {
                    Label(
                        item.mastered ? "Mastered" : "Learning",
                        systemImage: item.mastered ? "checkmark.seal.fill" : "circle.dotted"
                    )
                    .font(.caption.bold())
                    .foregroundStyle(item.mastered ? .green : .orange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background((item.mastered ? Color.green : Color.orange).opacity(0.12))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(isSelected ? Color.indigo : Color.clear, lineWidth: 1.5)
        )
        .onTapGesture {
            if isSelectionMode {
                toggleSelection(for: item.id)
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 10) {
            Image(systemName: "text.book.closed")
                .font(.system(size: 34))
                .foregroundStyle(.indigo)
            Text("No Matching Entries")
                .font(.subheadline.bold())
            Text("Add a new word or change the filter.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(28)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var geminiSettingsSheet: some View {
        NavigationStack {
            Form {
                Section("Gemini API Configuration") {
                    SecureField("Paste Gemini API Key", text: $apiKeyInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Text(AdvancedAISentenceEngine.hasConfiguredAPIKey ? "API key active on device." : "No API key saved; using smart offline fallback sentences.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        Button("Save Key") {
                            AdvancedAISentenceEngine.saveAPIKey(apiKeyInput)
                            statusBannerText = "Gemini API key saved."
                            showGeminiSettingsSheet = false
                        }
                        .buttonStyle(.borderedProminent)

                        Button {
                            testCurrentKey()
                        } label: {
                            if isTestingGemini {
                                ProgressView()
                            } else {
                                Text("Test Connection")
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(isTestingGemini)
                    }
                }

                Section("Batch Examples") {
                    Button {
                        showGeminiSettingsSheet = false
                        regenerateExamplesForAll()
                    } label: {
                        Label("Generate Fresh Examples for All Entries", systemImage: "sparkles")
                    }
                    .disabled(entries.isEmpty || isGeneratingAllExamples)
                }
            }
            .navigationTitle("LexiCunning AI Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        showGeminiSettingsSheet = false
                    }
                }
            }
        }
    }

    private func testCurrentKey() {
        guard !isTestingGemini else { return }
        isTestingGemini = true
        let keyToTest = apiKeyInput
        Task {
            let result = await AdvancedAISentenceEngine.testGeminiConnection(apiKey: keyToTest)
            await MainActor.run {
                statusBannerText = result.1
                isTestingGemini = false
            }
        }
    }

    private func regenerateExamplesForAll() {
        guard !isGeneratingAllExamples, !entries.isEmpty else { return }
        isGeneratingAllExamples = true
        let snapshot = entries

        Task {
            var updated = snapshot
            for index in updated.indices {
                let item = updated[index]
                let freshExample = await AdvancedAISentenceEngine.generateOnlineExample(
                    for: item.english,
                    meaning: item.meaning,
                    isPhrase: item.isPhrase,
                    salt: Int.random(in: 1...999_999) + index
                )
                if !freshExample.isEmpty {
                    updated[index].example = freshExample
                }
            }
            await MainActor.run {
                entries = updated
                VocabStorage.save(entries)
                isGeneratingAllExamples = false
                statusBannerText = AdvancedAISentenceEngine.hasConfiguredAPIKey
                    ? "Refreshed examples across \(entries.count) entries."
                    : "Updated \(entries.count) entries using offline smart examples."
            }
        }
    }
}

private struct EntryEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let title: String
    var existing: VocabEntry?
    let onSave: (VocabEntry) -> Void

    @State private var english: String
    @State private var meaning: String
    @State private var example: String
    @State private var isPhrase: Bool
    @State private var isGeneratingExample = false

    init(title: String, existing: VocabEntry? = nil, onSave: @escaping (VocabEntry) -> Void) {
        self.title = title
        self.existing = existing
        self.onSave = onSave
        _english = State(initialValue: existing?.english ?? "")
        _meaning = State(initialValue: existing?.meaning ?? "")
        _example = State(initialValue: existing?.example ?? "")
        _isPhrase = State(initialValue: existing?.isPhrase ?? false)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("English Word / Phrase") {
                    TextField("e.g. Pay off or Resilient", text: $english)
                        .onChange(of: english) { newValue in
                            let wordCount = newValue.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ").count
                            if wordCount >= 2 {
                                isPhrase = true
                            }
                        }

                    Toggle("Phrase / Idiom", isOn: $isPhrase)
                }

                Section("Meaning") {
                    TextField("Meaning or definition", text: $meaning)
                }

                Section("Example Sentence") {
                    TextField("Example sentence", text: $example, axis: .vertical)
                        .lineLimit(2...4)

                    Button {
                        generateExampleNow()
                    } label: {
                        HStack(spacing: 6) {
                            if isGeneratingExample {
                                ProgressView()
                            } else {
                                Image(systemName: "sparkles")
                            }
                            Text("Generate AI Example")
                        }
                    }
                    .disabled(english.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isGeneratingExample)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        let cleanEng = english.trimmingCharacters(in: .whitespacesAndNewlines)
                        let cleanMean = meaning.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !cleanEng.isEmpty, !cleanMean.isEmpty else { return }

                        let finalExample: String
                        let trimmedEx = example.trimmingCharacters(in: .whitespacesAndNewlines)
                        if trimmedEx.isEmpty {
                            finalExample = AdvancedAISentenceEngine.offlineFallbackExample(
                                for: cleanEng,
                                meaning: cleanMean,
                                isPhrase: isPhrase
                            )
                        } else {
                            finalExample = trimmedEx
                        }

                        var entry = existing ?? VocabEntry(
                            english: cleanEng,
                            meaning: cleanMean,
                            example: finalExample,
                            isPhrase: isPhrase
                        )
                        entry.english = cleanEng
                        entry.meaning = cleanMean
                        entry.example = finalExample
                        entry.isPhrase = isPhrase

                        onSave(entry)
                        dismiss()
                    }
                    .bold()
                    .disabled(
                        english.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                        meaning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                }
            }
        }
    }

    private func generateExampleNow() {
        let cleanEng = english.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanEng.isEmpty, !isGeneratingExample else { return }
        isGeneratingExample = true
        let cleanMean = meaning.trimmingCharacters(in: .whitespacesAndNewlines)
        let phraseFlag = isPhrase
        let salt = Int.random(in: 1...999_999)

        Task {
            let generated = await AdvancedAISentenceEngine.generateOnlineExample(
                for: cleanEng,
                meaning: cleanMean,
                isPhrase: phraseFlag,
                salt: salt
            )
            await MainActor.run {
                if !generated.isEmpty {
                    example = generated
                }
                isGeneratingExample = false
            }
        }
    }
}