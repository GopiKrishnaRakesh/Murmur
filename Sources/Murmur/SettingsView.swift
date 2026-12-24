import SwiftUI
import AppKit
import Carbon.HIToolbox

struct SettingsView: View {
    @ObservedObject var app: AppState
    @State private var section: Section = .aiEngine
    @State private var emailCopied = false

    private let developerName = "Rakesh Kode"
    private let developerEmail = "contact@rakeshkode.co.uk"

    // Shared design-system palette (solid surfaces, blue accent).
    @Environment(\.colorScheme) private var scheme
    private var isDark: Bool { scheme == .dark }
    private var windowBG: Color { Theme.surface }
    private var panelBG: Color { Theme.card }
    private var barBG: Color { Theme.sidebar }
    private var chip: Color { Theme.control }
    private var textPrimary: Color { Theme.textPrimary }
    private var textSecondary: Color { Theme.textSecondary }
    private var accent: Color { Theme.accent }
    private var hair: Color { Theme.hair }

    enum Section: String, CaseIterable, Identifiable {
        case general = "General"
        case aiEngine = "AI Engine"
        case vocabulary = "Vocabulary"
        case appStyles = "App Styles"
        case history = "History"
        case hotkeys = "Hotkeys"
        case privacy = "Privacy"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .general: return "gearshape"
            case .aiEngine: return "brain"
            case .vocabulary: return "character.book.closed"
            case .appStyles: return "textformat"
            case .history: return "clock.arrow.circlepath"
            case .hotkeys: return "keyboard"
            case .privacy: return "lock.shield"
            }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(hair).frame(width: 1)
            ScrollView {
                Group {
                    switch section {
                    case .general: generalSection
                    case .aiEngine: aiEngineSection
                    case .vocabulary: VocabularySettingsSection(app: app)
                    case .appStyles: AppStyleSettingsSection(app: app)
                    case .history: HistorySettingsSection(app: app, store: app.dictationHistory)
                    case .hotkeys: hotkeysSection
                    case .privacy: privacySection
                    }
                }
                .padding(28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(windowBG)
        }
        .frame(width: 720, height: 560)
        .background(windowBG)
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Murmur")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Theme.brandGradient)
                .padding(.bottom, 18).padding(.leading, 6)
            ForEach(Section.allCases) { s in
                Button(action: { section = s }) {
                    HStack(spacing: 10) {
                        Image(systemName: s.icon).frame(width: 20)
                        Text(s.rawValue).font(.system(size: 14, weight: .medium))
                        Spacer()
                    }
                    .foregroundStyle(section == s ? accent : textSecondary)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background {
                        if section == s {
                            RoundedRectangle(cornerRadius: 8).fill(accent.opacity(isDark ? 0.20 : 0.12))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings-tab-\(s.id)")
            }
            Spacer()
            Text("Version \(appVersionString)")
                .font(.system(size: 11))
                .foregroundStyle(textSecondary.opacity(0.7))
                .padding(.leading, 6)
                .accessibilityIdentifier("settings-version-label")
        }
        .padding(16)
        .frame(width: 200)
        .background(barBG)
    }

    // MARK: General

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            sectionHeader("General", "Startup and interface.", icon: "gearshape")
            card {
                toggleRow("Launch at login", "Start Murmur automatically when you log in.", isOn: $app.launchAtLogin)
                Rectangle().fill(hair).frame(height: 1)
                toggleRow("Show live overlay", "Display a floating pill with live transcription while dictating.", isOn: $app.showHUD)
            }
        }
    }

    // MARK: AI Engine

    private var aiEngineSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            sectionHeader("AI Engine", "Configure how Murmur processes and refines your speech.", icon: "sparkles")

            card {
                Text("Filler Word Filtering")
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(textPrimary)
                Picker("", selection: $app.cleanupLevel) {
                    ForEach(CleanupLevel.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                Text("Removes “um”, “uh”, stutters, and repeated words. Aggressive also trims discourse fillers like “you know”.")
                    .font(.system(size: 12)).foregroundStyle(textSecondary)

                Rectangle().fill(hair).frame(height: 1).padding(.vertical, 4)

                HStack {
                    Text("Rambling Reduction").font(.system(size: 14, weight: .medium)).foregroundStyle(textPrimary)
                    Spacer()
                    Text(ramblingLabel).font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
                }
                Slider(value: $app.ramblingReduction, in: 0...100)
                    .tint(Theme.primary)
            }

            card {
                toggleRow("Auto-punctuate", "Infer commas, periods, and question marks.", isOn: $app.autoPunctuate)
                Rectangle().fill(hair).frame(height: 1)
                toggleRow("Auto-capitalize", "Capitalize the start of sentences and “I”.", isOn: $app.autoCapitalize)
            }

            card {
                Text("Transcription Engine")
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(textPrimary)
                Picker("", selection: $app.backend) {
                    ForEach(Backend.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()

                if app.backend == .whisper {
                    Text("Whisper Model").font(.system(size: 13, weight: .medium)).foregroundStyle(textSecondary).padding(.top, 4)
                    Picker("", selection: $app.whisperModel) {
                        ForEach(WhisperModel.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    Text("Whisper runs on the Neural Engine for high accuracy, fully on-device. Changing the model reloads it on next dictation.")
                        .font(.system(size: 12)).foregroundStyle(textSecondary)
                }
            }
        }
    }

    private var ramblingLabel: String {
        switch app.ramblingReduction {
        case ..<34: return "Gentle"
        case 34..<70: return "Moderate"
        default: return "Strict"
        }
    }

    // MARK: Hotkeys

    private var hotkeysSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            sectionHeader("Hotkeys", "The global shortcut to start and stop dictation.", icon: "keyboard")
            card {
                HStack {
                    Text("Dictation toggle").font(.system(size: 14, weight: .medium)).foregroundStyle(textPrimary)
                    Spacer()
                    Text(app.hotKeyLabel)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                }
                Rectangle().fill(hair).frame(height: 1)
                Text("Choose a shortcut").font(.system(size: 13, weight: .medium)).foregroundStyle(textSecondary)
                let cols = [GridItem(.adaptive(minimum: 110), spacing: 8)]
                LazyVGrid(columns: cols, spacing: 8) {
                    ForEach(HotKeyPreset.all) { preset in
                        Button(action: { app.setHotKey(code: preset.code, modifiers: preset.modifiers) }) {
                            Text(preset.label)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .foregroundStyle(isCurrent(preset) ? .white : textPrimary)
                                .background {
                                    if isCurrent(preset) { RoundedRectangle(cornerRadius: 8).fill(Theme.brandGradient) }
                                    else { RoundedRectangle(cornerRadius: 8).fill(chip) }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("hotkey-preset-\(preset.label)")
                    }
                }
            }
        }
    }

    private func isCurrent(_ p: HotKeyPreset) -> Bool {
        Settings.shared.hotKeyCode == p.code && Settings.shared.hotKeyModifiers == p.modifiers
    }

    /// Always reflects the real bundle version, so this never goes stale again.
    private var appVersionString: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }

    // MARK: Privacy

    private var privacySection: some View {
        VStack(alignment: .leading, spacing: 20) {
            sectionHeader("Privacy", "Your voice stays on your Mac.", icon: "lock.shield")

            card {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 22)).foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Everything stays on your device")
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(textPrimary)
                        Text("Audio is transcribed locally with Whisper and Apple's on-device models. Nothing is uploaded — no servers, no accounts, no tracking.")
                            .font(.system(size: 13)).foregroundStyle(textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            card {
                Text("Text Insertion").font(.system(size: 15, weight: .semibold)).foregroundStyle(textPrimary)
                Picker("", selection: $app.insertMode) {
                    ForEach(InsertMode.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()

                Rectangle().fill(hair).frame(height: 1).padding(.vertical, 4)

                HStack {
                    Image(systemName: app.accessibilityGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(app.accessibilityGranted ? .green : Theme.error)
                    Text(app.accessibilityGranted ? "Accessibility access granted." : "Accessibility access needed to type into apps.")
                        .font(.system(size: 13)).foregroundStyle(textSecondary)
                    Spacer()
                    if !app.accessibilityGranted {
                        Button("Open Settings") { app.openAccessibilitySettings() }
                            .buttonStyle(.borderedProminent).tint(Theme.primary)
                    }
                }
            }

            developerCard
        }
    }

    private var developerCard: some View {
        card {
            Text("Developer").font(.system(size: 15, weight: .semibold)).foregroundStyle(textPrimary)
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(Theme.brandGradient).frame(width: 40, height: 40)
                    Text("RK").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(developerName).font(.system(size: 14, weight: .semibold)).foregroundStyle(textPrimary)
                    Text("Made with care · Murmur").font(.system(size: 12)).foregroundStyle(textSecondary)
                }
                Spacer()
            }

            Rectangle().fill(hair).frame(height: 1).padding(.vertical, 2)

            HStack(spacing: 10) {
                Image(systemName: "envelope").font(.system(size: 14)).foregroundStyle(accent)
                Text(developerEmail).font(.system(size: 13, weight: .medium)).foregroundStyle(textPrimary)
                    .textSelection(.enabled)
                Spacer()
                Button(action: copyEmail) {
                    HStack(spacing: 6) {
                        Image(systemName: emailCopied ? "checkmark" : "doc.on.doc").font(.system(size: 12, weight: .semibold))
                        Text(emailCopied ? "Copied" : "Copy").font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(accent)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().fill(accent.opacity(0.15)))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings-copy-email-button")
            }
        }
    }

    private func copyEmail() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(developerEmail, forType: .string)
        emailCopied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { emailCopied = false }
    }

    // MARK: Helpers

    private func sectionHeader(_ title: String, _ subtitle: String, icon: String) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 26, weight: .bold)).foregroundStyle(textPrimary)
                Text(subtitle).font(.system(size: 14)).foregroundStyle(textSecondary)
            }
            Spacer()
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(Theme.brandGradient).frame(width: 44, height: 44)
                Image(systemName: icon).foregroundStyle(.white).font(.system(size: 20, weight: .semibold))
            }
        }
    }

    private func toggleRow(_ title: String, _ subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(textPrimary)
                Text(subtitle).font(.system(size: 12)).foregroundStyle(textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle("", isOn: isOn).labelsHidden().toggleStyle(.switch).tint(Theme.primary)
                .accessibilityIdentifier("toggle-\(title)")
        }
    }

    @ViewBuilder private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(panelBG, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(hair, lineWidth: 1))
    }
}

/// A handful of safe global-hotkey presets.
struct HotKeyPreset: Identifiable {
    let id = UUID()
    let label: String
    let code: UInt32
    let modifiers: UInt32

    static let all: [HotKeyPreset] = [
        .init(label: "⌃⌥D", code: UInt32(kVK_ANSI_D), modifiers: UInt32(controlKey | optionKey)),
        .init(label: "⌘⇧D", code: UInt32(kVK_ANSI_D), modifiers: UInt32(cmdKey | shiftKey)),
        .init(label: "⌃⌥Space", code: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey)),
        .init(label: "⌘⇧M", code: UInt32(kVK_ANSI_M), modifiers: UInt32(cmdKey | shiftKey)),
        .init(label: "⌃⌥R", code: UInt32(kVK_ANSI_R), modifiers: UInt32(controlKey | optionKey)),
        .init(label: "⌃⌥T", code: UInt32(kVK_ANSI_T), modifiers: UInt32(controlKey | optionKey))
    ]
}
