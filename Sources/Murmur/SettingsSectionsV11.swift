import SwiftUI
import AppKit

// Settings sections added in 1.1.0: Vocabulary, App Styles, History.
// They share the look of SettingsView via the small helpers at the bottom.

// MARK: - Vocabulary & replacements

struct VocabularySettingsSection: View {
    @ObservedObject var app: AppState
    @State private var newWord = ""
    @State private var newSpoken = ""
    @State private var newWritten = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsSectionHeader(title: "Vocabulary",
                                  subtitle: "Teach Murmur your names and jargon, and set up shortcuts.",
                                  icon: "character.book.closed")

            SettingsCard {
                Text("Custom words").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                Text("Names, products and jargon. Whisper is primed with these words and Murmur keeps your exact spelling and capitals.")
                    .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    TextField("Add a word, e.g. Kubernetes", text: $newWord)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addWord)
                        .accessibilityIdentifier("vocab-new-word")
                    Button("Add", action: addWord)
                        .disabled(newWord.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("vocab-add-word")
                }

                if app.customVocabulary.isEmpty {
                    Text("No custom words yet.").font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                } else {
                    FlowChips(items: app.customVocabulary) { word in
                        app.customVocabulary.removeAll { $0 == word }
                    }
                }
            }

            SettingsCard {
                Text("Replacements").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                Text("When you say the phrase on the left, Murmur types the text on the right. Applied after filler removal. Use \\n for a line break.")
                    .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    TextField("Say…", text: $newSpoken)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("replacement-new-spoken")
                    Image(systemName: "arrow.right").foregroundStyle(Theme.textSecondary)
                    TextField("Type…", text: $newWritten)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addReplacement)
                        .accessibilityIdentifier("replacement-new-written")
                    Button("Add", action: addReplacement)
                        .disabled(newSpoken.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("replacement-add")
                }

                if app.replacements.isEmpty {
                    Text("Examples: “my email” → you@example.com, “new paragraph” → \\n\\n")
                        .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                } else {
                    VStack(spacing: 0) {
                        ForEach($app.replacements) { $rule in
                            HStack(spacing: 10) {
                                Toggle("", isOn: $rule.isEnabled).labelsHidden().toggleStyle(.switch)
                                    .controlSize(.mini).tint(Theme.primary)
                                Text(rule.spoken).font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(Theme.textPrimary)
                                Image(systemName: "arrow.right").font(.system(size: 11))
                                    .foregroundStyle(Theme.textSecondary)
                                Text(rule.written.isEmpty ? "(delete)" : rule.written)
                                    .font(.system(size: 13, design: .monospaced))
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(1).truncationMode(.tail)
                                Spacer()
                                Button {
                                    app.replacements.removeAll { $0.id == rule.id }
                                } label: { Image(systemName: "trash") }
                                .buttonStyle(.plain).foregroundStyle(Theme.textSecondary)
                                .help("Delete replacement")
                            }
                            .padding(.vertical, 6)
                            Rectangle().fill(Theme.hair).frame(height: 1)
                        }
                    }
                }
            }
        }
    }

    private func addWord() {
        let words = newWord.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let merged = TextPostProcessor.normalizedVocabulary(app.customVocabulary + words)
        if merged != app.customVocabulary { app.customVocabulary = merged }
        newWord = ""
    }

    private func addReplacement() {
        let spoken = newSpoken.trimmingCharacters(in: .whitespaces)
        guard !spoken.isEmpty else { return }
        if let i = app.replacements.firstIndex(where: { $0.spoken.caseInsensitiveCompare(spoken) == .orderedSame }) {
            app.replacements[i].written = newWritten
            app.replacements[i].isEnabled = true
        } else {
            app.replacements.append(TextReplacement(spoken: spoken, written: newWritten))
        }
        newSpoken = ""; newWritten = ""
    }
}

// MARK: - Per-app style

struct AppStyleSettingsSection: View {
    @ObservedObject var app: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsSectionHeader(title: "App Styles",
                                  subtitle: "Format dictation to suit the app you're typing into.",
                                  icon: "textformat")

            SettingsCard {
                SettingsToggleRow(title: "Per-app style",
                                  subtitle: "Casual in chat apps, formal in email. Rule-based and fully on-device.",
                                  isOn: $app.appStylesEnabled)
            }

            SettingsCard {
                HStack {
                    Text("Rules").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Button("Reset to defaults") { app.appStyleRules = AppStyleRule.defaults }
                        .buttonStyle(.link)
                }
                ForEach(WritingStyle.allCases) { s in
                    Text("\(s.label): \(s.detail)").font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                }

                VStack(spacing: 0) {
                    ForEach($app.appStyleRules) { $rule in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(rule.appName).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.textPrimary)
                                Text(rule.bundleID).font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            Picker("", selection: $rule.style) {
                                ForEach(WritingStyle.allCases) { Text($0.label).tag($0) }
                            }
                            .labelsHidden().frame(width: 120)
                            Button {
                                app.appStyleRules.removeAll { $0.id == rule.id }
                            } label: { Image(systemName: "trash") }
                            .buttonStyle(.plain).foregroundStyle(Theme.textSecondary)
                            .help("Remove rule")
                        }
                        .padding(.vertical, 6)
                        Rectangle().fill(Theme.hair).frame(height: 1)
                    }
                }
                .disabled(!app.appStylesEnabled)
                .opacity(app.appStylesEnabled ? 1 : 0.5)

                HStack {
                    if let t = app.targetApp {
                        Text("Last app used: \(t.name)").font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Menu("Add \(t.name)…") {
                            ForEach(WritingStyle.allCases) { s in
                                Button(s.label) { app.addStyleRuleForTargetApp(style: s) }
                            }
                        }
                        .fixedSize()
                    } else {
                        Text("Switch to an app, then come back here to add a rule for it.")
                            .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                    }
                }
            }
        }
    }
}

// MARK: - History

struct HistorySettingsSection: View {
    @ObservedObject var app: AppState
    @ObservedObject var store: DictationHistoryStore
    @State private var query = ""
    @State private var copiedID: UUID?
    @State private var confirmClear = false

    private static let retentionChoices = [1, 7, 30, 90, 365, 0]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsSectionHeader(title: "History",
                                  subtitle: "Every dictation, saved only on this Mac.",
                                  icon: "clock.arrow.circlepath")

            SettingsCard {
                SettingsToggleRow(title: "Save dictation history",
                                  subtitle: "Keeps the text, time and target app of each dictation locally.",
                                  isOn: $app.historyEnabled)
                Rectangle().fill(Theme.hair).frame(height: 1)
                HStack {
                    Text("Delete entries after").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Picker("", selection: $app.historyRetentionDays) {
                        ForEach(Self.retentionChoices, id: \.self) { d in
                            Text(Self.retentionLabel(d)).tag(d)
                        }
                    }
                    .labelsHidden().frame(width: 140)
                    .accessibilityIdentifier("history-retention")
                }
            }

            SettingsCard {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.textSecondary)
                    TextField("Search dictations", text: $query)
                        .textFieldStyle(.plain)
                        .accessibilityIdentifier("history-search")
                    if !store.entries.isEmpty {
                        Button("Clear All…") { confirmClear = true }
                            .buttonStyle(.link)
                    }
                }
                Rectangle().fill(Theme.hair).frame(height: 1)

                let results = store.search(query)
                if results.isEmpty {
                    Text(store.entries.isEmpty ? "No dictations yet." : "No matches.")
                        .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                        .padding(.vertical, 8)
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(results.prefix(300)) { entry in
                            row(entry)
                            Rectangle().fill(Theme.hair).frame(height: 1)
                        }
                    }
                    if results.count > 300 {
                        Text("Showing 300 of \(results.count). Refine your search to see more.")
                            .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                    }
                }
            }
        }
        .alert("Delete all dictation history?", isPresented: $confirmClear) {
            Button("Delete All", role: .destructive) { store.deleteAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently removes \(store.entries.count) saved dictations from this Mac.")
        }
    }

    private func row(_ entry: DictationEntry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.text).font(.system(size: 13)).foregroundStyle(Theme.textPrimary)
                    .textSelection(.enabled)
                    .lineLimit(4)
                Text(meta(entry)).font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Button {
                app.copyToClipboard(entry.text)
                copiedID = entry.id
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { if copiedID == entry.id { copiedID = nil } }
            } label: {
                Image(systemName: copiedID == entry.id ? "checkmark" : "doc.on.doc")
            }
            .buttonStyle(.plain).foregroundStyle(Theme.accent)
            .help("Copy again")
            Button {
                store.delete(ids: [entry.id])
            } label: { Image(systemName: "trash") }
            .buttonStyle(.plain).foregroundStyle(Theme.textSecondary)
            .help("Delete")
        }
        .padding(.vertical, 8)
    }

    private func meta(_ e: DictationEntry) -> String {
        let when = e.date.formatted(date: .abbreviated, time: .shortened)
        if let app = e.appName { return "\(when) · \(app)" }
        return when
    }

    static func retentionLabel(_ days: Int) -> String {
        switch days {
        case 0: return "Never"
        case 1: return "1 day"
        case 365: return "1 year"
        default: return "\(days) days"
        }
    }
}

// MARK: - Shared helpers

struct SettingsSectionHeader: View {
    let title: String
    let subtitle: String
    let icon: String

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 26, weight: .bold)).foregroundStyle(Theme.textPrimary)
                Text(subtitle).font(.system(size: 14)).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(Theme.brandGradient).frame(width: 44, height: 44)
                Image(systemName: icon).foregroundStyle(.white).font(.system(size: 20, weight: .semibold))
            }
        }
    }
}

struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.hair, lineWidth: 1))
    }
}

struct SettingsToggleRow: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.textPrimary)
                Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle("", isOn: $isOn).labelsHidden().toggleStyle(.switch).tint(Theme.primary)
                .accessibilityIdentifier("toggle-\(title)")
        }
    }
}

/// Removable word chips that wrap onto new lines.
struct FlowChips: View {
    let items: [String]
    let onRemove: (String) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8, alignment: .leading)],
                  alignment: .leading, spacing: 8) {
            ForEach(items, id: \.self) { word in
                HStack(spacing: 6) {
                    Text(word).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    Button { onRemove(word) } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                    }
                    .buttonStyle(.plain)
                    .help("Remove \(word)")
                }
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(Theme.control))
            }
        }
    }
}
