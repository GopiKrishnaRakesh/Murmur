import AppKit
import SwiftUI
import AVFoundation
import ServiceManagement

/// Central controller + observable model that connects the SwiftUI UI to the
/// dictation engine, hotkey, permissions, and text insertion.
final class AppState: NSObject, ObservableObject, DictationEngineDelegate {

    // Live dictation state
    @Published var isListening = false
    @Published var partialText = ""
    @Published var status = "Ready"
    @Published var history: [TranscriptLine] = []

    // Permission state (polled)
    @Published var micGranted = false
    @Published var accessibilityGranted = false

    // Settings mirrors (persist on change)
    @Published var backend: Backend { didSet { Settings.shared.backend = backend; rebuildEngine() } }
    @Published var whisperModel: WhisperModel { didSet { Settings.shared.whisperModel = whisperModel; rebuildEngine() } }
    @Published var cleanupLevel: CleanupLevel { didSet { Settings.shared.cleanupLevel = cleanupLevel } }
    @Published var autoPunctuate: Bool { didSet { Settings.shared.autoPunctuate = autoPunctuate } }
    @Published var autoCapitalize: Bool { didSet { Settings.shared.autoCapitalize = autoCapitalize } }
    @Published var onDeviceOnly: Bool { didSet { Settings.shared.onDeviceOnly = onDeviceOnly } }
    @Published var insertMode: InsertMode { didSet { Settings.shared.insertMode = insertMode } }
    @Published var ramblingReduction: Double { didSet { Settings.shared.ramblingReduction = Int(ramblingReduction) } }
    @Published var showHUD: Bool { didSet { Settings.shared.showHUD = showHUD } }
    @Published var launchAtLogin: Bool { didSet { applyLaunchAtLogin(launchAtLogin) } }

    // 1.1.0 — vocabulary, replacements, per-app style, history
    @Published var customVocabulary: [String] { didSet { Settings.shared.customVocabulary = customVocabulary } }
    @Published var replacements: [TextReplacement] { didSet { Settings.shared.replacements = replacements } }
    @Published var appStylesEnabled: Bool { didSet { Settings.shared.appStylesEnabled = appStylesEnabled } }
    @Published var appStyleRules: [AppStyleRule] { didSet { Settings.shared.appStyleRules = appStyleRules } }
    @Published var historyEnabled: Bool { didSet { Settings.shared.historyEnabled = historyEnabled } }
    @Published var historyRetentionDays: Int {
        didSet {
            Settings.shared.historyRetentionDays = historyRetentionDays
            dictationHistory.purge(olderThanDays: historyRetentionDays)
        }
    }

    /// The app dictation is typed into: the last app other than Murmur that
    /// was frontmost. Murmur is a menu-bar app, so this is the user's target
    /// even when dictation is started from Murmur's own popover.
    @Published private(set) var targetApp: TargetApp?

    // Notes / meeting transcription. Under `-uitesting`, point at a throwaway
    // temp file so automated UI tests never touch the user's real notes.
    let transcriptStore: TranscriptStore = {
        if ProcessInfo.processInfo.arguments.contains("-uitesting") {
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("murmur-uitest-\(UUID().uuidString).json")
            return TranscriptStore(fileURL: tmp, seedIfEmpty: false)
        }
        return TranscriptStore()
    }()
    lazy var meetingRecorder = MeetingRecorder(store: transcriptStore)
    @MainActor lazy var fileTranscriber = FileTranscriber(store: transcriptStore)

    /// Searchable local dictation history (temp file under `-uitesting`).
    let dictationHistory: DictationHistoryStore = {
        if ProcessInfo.processInfo.arguments.contains("-uitesting") {
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("murmur-uitest-history-\(UUID().uuidString).json")
            return DictationHistoryStore(fileURL: tmp)
        }
        return DictationHistoryStore()
    }()

    // Hooks wired by the AppDelegate
    var openSettings: () -> Void = {}
    var openOnboarding: () -> Void = {}
    var openTranscripts: () -> Void = {}

    private var engine: DictationEngine!
    private let hotKeys = HotKeyManager()
    private var permissionTimer: Timer?
    private var warnedAboutAccessibility = false

    var hotKeyLabel: String { HotKeyManager.currentLabel() }

    override init() {
        backend = Settings.shared.backend
        whisperModel = Settings.shared.whisperModel
        cleanupLevel = Settings.shared.cleanupLevel
        autoPunctuate = Settings.shared.autoPunctuate
        autoCapitalize = Settings.shared.autoCapitalize
        onDeviceOnly = Settings.shared.onDeviceOnly
        insertMode = Settings.shared.insertMode
        ramblingReduction = Double(Settings.shared.ramblingReduction)
        showHUD = Settings.shared.showHUD
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
        customVocabulary = Settings.shared.customVocabulary
        replacements = Settings.shared.replacements
        appStylesEnabled = Settings.shared.appStylesEnabled
        appStyleRules = Settings.shared.appStyleRules
        historyEnabled = Settings.shared.historyEnabled
        historyRetentionDays = Settings.shared.historyRetentionDays
        super.init()
        dictationHistory.purge(olderThanDays: historyRetentionDays)
        trackFrontmostApp()
        buildEngine()
        hotKeys.onHotKey = { [weak self] in
            Log.write("hotkey fired")
            self?.toggleDictation()
        }
        hotKeys.register()
        refreshPermissions()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.refreshPermissions()
        }
    }

    // MARK: - Derived toggle bindings (for the popover)

    var smartClean: Binding<Bool> {
        Binding(
            get: { self.cleanupLevel != .off },
            set: { on in self.cleanupLevel = on ? (self.cleanupLevel == .aggressive ? .aggressive : .standard) : .off }
        )
    }

    var proMode: Binding<Bool> {
        Binding(
            get: { self.cleanupLevel == .aggressive },
            set: { on in self.cleanupLevel = on ? .aggressive : (self.cleanupLevel == .off ? .off : .standard) }
        )
    }

    // MARK: - Engine

    private func buildEngine() {
        switch Settings.shared.backend {
        case .appleSpeech:
            engine = SpeechEngine()
        case .whisper:
            let w = WhisperEngine()
            engine = w
            w.preload()   // warm the model so the first dictation starts instantly
        }
        engine.delegate = self
    }

    private func rebuildEngine() {
        let wasListening = engine?.isListening ?? false
        engine?.stop()
        buildEngine()
        if wasListening { engine.start() }
    }

    // MARK: - Control

    func toggleDictation() {
        Log.write("toggleDictation: mic=\(micGranted) ax=\(accessibilityGranted) listening=\(engine.isListening)")
        engine.requestPermissions { [weak self] granted, message in
            guard let self else { return }
            self.micGranted = granted
            if granted {
                self.engine.toggle()
            } else if let message {
                self.showError(message)
            }
        }
    }

    func startDictation() { if !engine.isListening { toggleDictation() } }
    func stopDictation() { if engine.isListening { engine.stop() } }

    // MARK: - Permissions

    func requestMic(_ completion: @escaping (Bool) -> Void) {
        engine.requestPermissions { [weak self] granted, _ in
            self?.micGranted = granted
            completion(granted)
        }
    }

    func promptAccessibility() {
        TextInserter.promptForAccessibility()
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        TextInserter.promptForAccessibility()
    }

    private func refreshPermissions() {
        let mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        let ax = TextInserter.hasAccessibilityPermission
        if mic != micGranted { micGranted = mic }
        if ax != accessibilityGranted { accessibilityGranted = ax }
    }

    // MARK: - Target app + post-processing

    struct TargetApp: Equatable {
        let name: String
        let bundleID: String
    }

    private func trackFrontmostApp() {
        updateTargetApp(NSWorkspace.shared.frontmostApplication)
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.updateTargetApp(app)
        }
    }

    private func updateTargetApp(_ app: NSRunningApplication?) {
        guard let app, let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return }
        targetApp = TargetApp(name: app.localizedName ?? id, bundleID: id)
    }

    /// Style for the current target app (or .standard when disabled).
    var currentStyle: WritingStyle {
        appStylesEnabled ? AppStyleRule.style(for: targetApp?.bundleID, in: appStyleRules) : .standard
    }

    /// Snapshotted when a dictation starts so a mid-dictation app switch or
    /// settings edit can't change the formatting of text already typed.
    private var sessionProcessor = TextPostProcessor()
    private var sessionTarget: TargetApp?

    private func beginSession() {
        sessionTarget = targetApp
        sessionProcessor = TextPostProcessor(
            replacements: replacements,
            vocabulary: customVocabulary,
            style: currentStyle
        )
    }

    private func recordHistory(_ text: String) {
        guard historyEnabled else { return }
        dictationHistory.add(text, appName: sessionTarget?.name, bundleID: sessionTarget?.bundleID)
        dictationHistory.purge(olderThanDays: historyRetentionDays)
    }

    /// Put a past dictation back on the clipboard.
    func copyToClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Add the frontmost app (or the last target) as a style rule.
    func addStyleRuleForTargetApp(style: WritingStyle) {
        guard let t = targetApp else { return }
        if let i = appStyleRules.firstIndex(where: { $0.bundleID == t.bundleID }) {
            appStyleRules[i].style = style
        } else {
            appStyleRules.append(AppStyleRule(bundleID: t.bundleID, appName: t.name, style: style))
        }
    }

    // Live-typing session state.
    private var committedText = ""   // exactly what we've typed into the field
    private var prevFull = ""        // previous pass's full transcription
    private var stableLen = 0        // chars locked (never rewritten), at a word boundary
    private var liveTyping: Bool { engine.emitsIncrementalFullText && TextInserter.hasAccessibilityPermission }

    private func resetLiveState() {
        committedText = ""; prevFull = ""; stableLen = 0
    }

    // MARK: - DictationEngineDelegate (may arrive off-main; hop to main)

    func dictationDidUpdatePartial(_ rawText: String) {
        DispatchQueue.main.async {
            let text = self.sessionProcessor.process(rawText, final: false)
            self.partialText = text
            if self.liveTyping { self.reconcileType(to: text) }
        }
    }

    func dictationDidFinalize(_ filteredText: String) {
        DispatchQueue.main.async {
            let cleanedText = self.sessionProcessor.process(filteredText, final: true)
            if !cleanedText.isEmpty { self.recordHistory(cleanedText) }
            if self.liveTyping {
                self.reconcileType(to: cleanedText)
                if !cleanedText.isEmpty { TextInserter.typeString(" ") }
                if !cleanedText.isEmpty { self.appendHistory(cleanedText) }
                self.resetLiveState()
            } else {
                self.insertFinalized(cleanedText)
            }
        }
    }

    func dictationDidChangeState(listening: Bool) {
        DispatchQueue.main.async {
            self.isListening = listening
            self.status = listening ? "Listening…" : "Ready"
            self.partialText = ""
            if listening { self.resetLiveState(); self.beginSession() }
        }
    }

    /// Type live, freezing any prefix that two consecutive passes agree on so it
    /// is never deleted. Only the still-changing tail is revised. This keeps
    /// already-typed text stable while new words stream in.
    private func reconcileType(to newText: String) {
        let newChars = Array(newText)

        // Grow the locked prefix to where the last two passes agree (word-aligned).
        let agree = commonPrefixLength(prevFull, newText)
        let agreeWord = snapToWordBoundary(newChars, min(agree, newChars.count))
        stableLen = min(max(stableLen, agreeWord), newChars.count)
        prevFull = newText

        let committed = Array(committedText)
        let start = min(stableLen, committed.count)

        // Delete only the volatile tail (everything after the locked prefix)…
        let deleteCount = committed.count - start
        if deleteCount > 0 { TextInserter.deleteBackward(deleteCount) }
        // …and type the new tail.
        let tail = start < newChars.count ? String(newChars[start...]) : ""
        if !tail.isEmpty { TextInserter.typeString(tail) }

        committedText = String(committed[0..<start]) + tail
    }

    private func commonPrefixLength(_ a: String, _ b: String) -> Int {
        let ac = Array(a), bc = Array(b)
        var i = 0
        let n = min(ac.count, bc.count)
        while i < n && ac[i] == bc[i] { i += 1 }
        return i
    }

    /// Move `idx` back to the start of the current word so we never lock mid-word.
    private func snapToWordBoundary(_ chars: [Character], _ idx: Int) -> Int {
        var j = min(idx, chars.count)
        while j > 0 && chars[j - 1] != " " { j -= 1 }
        return j
    }

    private func appendHistory(_ text: String) {
        history.append(TranscriptLine(text: text))
        if history.count > 50 { history.removeFirst(history.count - 50) }
    }

    func dictationDidChangeStatus(_ status: String) {
        DispatchQueue.main.async { self.status = status }
    }

    func dictationDidError(_ message: String) {
        Log.write("ERROR: \(message)")
        let lower = message.lowercased()
        if lower.contains("permission") || lower.contains("microphone") || lower.contains("model") {
            DispatchQueue.main.async { self.showError(message) }
        }
    }

    // MARK: - Insertion

    private func insertFinalized(_ cleanedText: String) {
        Log.write("FINALIZE: \"\(cleanedText)\" | ax=\(TextInserter.hasAccessibilityPermission)")
        history.append(TranscriptLine(text: cleanedText))
        if history.count > 50 { history.removeFirst(history.count - 50) }

        let toInsert = cleanedText.hasSuffix(" ") ? cleanedText : cleanedText + " "
        guard TextInserter.hasAccessibilityPermission else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(cleanedText, forType: .string)
            status = "Copied — grant Accessibility to auto-type"
            if !warnedAboutAccessibility {
                warnedAboutAccessibility = true
                openOnboarding()
            }
            return
        }
        TextInserter.insert(toInsert, mode: Settings.shared.insertMode)
    }

    // MARK: - Misc

    func setHotKey(code: UInt32, modifiers: UInt32) {
        Settings.shared.hotKeyCode = code
        Settings.shared.hotKeyModifiers = modifiers
        hotKeys.register()
        objectWillChange.send()
    }

    private func applyLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            Log.write("launchAtLogin error: \(error.localizedDescription)")
        }
    }

    func quit() {
        engine.stop()
        NSApp.terminate(nil)
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Murmur"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

struct TranscriptLine: Identifiable {
    let id = UUID()
    let text: String
    let time = Date()
}
