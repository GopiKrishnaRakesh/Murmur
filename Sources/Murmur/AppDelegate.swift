import AppKit
import SwiftUI
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {

    private let app = AppState()
    private var statusItem: NSStatusItem!
    private var menuPanel: MenuPanelController!
    private var hud: HUDPanelController!
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var transcriptsWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.write("=== Murmur launched (SwiftUI). backend=\(Settings.shared.backend.label) ax=\(TextInserter.hasAccessibilityPermission) ===")

        hud = HUDPanelController(app: app)
        app.openSettings = { [weak self] in self?.showSettings() }
        app.openOnboarding = { [weak self] in self?.showOnboarding() }
        app.openTranscripts = { [weak self] in self?.showTranscripts() }

        setupStatusItem()
        menuPanel = MenuPanelController(statusItem: statusItem, rootView: MenuBarView(app: app))
        observeState()

        if ProcessInfo.processInfo.arguments.contains("-uitesting") {
            // Deterministic entry point for automated UI tests: skip the
            // onboarding/permission branch and open exactly what was asked for.
            switch ProcessInfo.processInfo.environment["UITEST_WINDOW"] ?? "transcripts" {
            case "settings": showSettings()
            case "onboarding": showOnboarding()
            default: showTranscripts()
            }
            // Stands in for choosing a file, which automated tests can't do in the system panel.
            if let path = ProcessInfo.processInfo.environment["UITEST_FILE"] {
                MainActor.assumeIsolated { app.fileTranscriber.start(URL(fileURLWithPath: path)) }
            }
            return
        }

        if !Settings.shared.hasCompletedOnboarding || !app.micGranted || !app.accessibilityGranted {
            showOnboarding()
        } else {
            showTranscripts()
        }
    }

    /// Without this, quitting mid-meeting-recording (⌘Q, Apple menu, Dock, or
    /// the in-app Quit button — all of which funnel through
    /// `NSApplication.terminate(_:)`) kills the process before the recording's
    /// async flush+save ever runs, silently discarding everything captured so
    /// far. Intercept termination, let the recording finish saving, then quit.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard app.meetingRecorder.isRecording else { return .terminateNow }
        Log.write("applicationShouldTerminate: recording in progress, flushing before quit")
        app.meetingRecorder.stop {
            DispatchQueue.main.async { NSApp.reply(toApplicationShouldTerminate: true) }
        }
        return .terminateLater
    }

    // MARK: - Status item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateStatusIcon(listening: false)
        statusItem.button?.action = #selector(togglePopover)
        statusItem.button?.target = self
    }

    private func updateStatusIcon(listening: Bool) {
        guard let button = statusItem.button else { return }
        let symbol = listening ? "waveform" : "mic.fill"
        let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "Murmur")
        img?.isTemplate = true
        button.image = img
        button.contentTintColor = listening ? NSColor(Theme.primary) : nil
    }

    @objc private func togglePopover() {
        menuPanel.toggle()
    }

    // MARK: - Observe state → drive HUD + icon

    private func observeState() {
        app.$isListening
            .receive(on: RunLoop.main)
            .sink { [weak self] listening in
                guard let self else { return }
                self.updateStatusIcon(listening: listening)
                if listening && Settings.shared.showHUD {
                    self.hud.show()
                } else {
                    self.hud.hide()
                }
            }
            .store(in: &cancellables)
    }

    // MARK: - Windows

    private func showSettings() {
        if settingsWindow == nil {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 720, height: 560),
                styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            win.title = "Murmur Settings"
            win.titlebarAppearsTransparent = true
            win.isReleasedWhenClosed = false
            win.center()
            win.contentView = NSHostingView(rootView: SettingsView(app: app))
            win.delegate = self
            settingsWindow = win
        }
        presentWindow(settingsWindow)
    }

    private func showTranscripts() {
        if transcriptsWindow == nil {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 940, height: 620),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            win.title = "Murmur Transcripts"
            win.titlebarAppearsTransparent = true
            win.isReleasedWhenClosed = false
            win.center()
            win.contentView = NSHostingView(rootView: TranscriptsView(
                store: app.transcriptStore,
                recorder: app.meetingRecorder, files: MainActor.assumeIsolated { app.fileTranscriber },
                onOpenSettings: { [weak self] in self?.showSettings() }
            ))
            win.delegate = self
            transcriptsWindow = win
        }
        presentWindow(transcriptsWindow)
    }

    /// Show a real app window: give the app a Dock icon + Cmd-Tab entry so it's
    /// clearly visible, not just a menu-bar popover.
    private func presentWindow(_ window: NSWindow?) {
        menuPanel.hide()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.updateActivationPolicy() }
    }

    /// Revert to a menu-bar-only app once all real windows are closed.
    private func updateActivationPolicy() {
        let anyVisible = [transcriptsWindow, settingsWindow, onboardingWindow]
            .compactMap { $0 }
            .contains { $0.isVisible }
        if !anyVisible { NSApp.setActivationPolicy(.accessory) }
    }

    private func showOnboarding() {
        if onboardingWindow == nil {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 620, height: 640),
                styleMask: [.titled, .closable, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            win.titlebarAppearsTransparent = true
            win.titleVisibility = .hidden
            win.isMovableByWindowBackground = true
            win.isReleasedWhenClosed = false
            win.center()
            let root = OnboardingView(app: app, onFinish: { [weak self] in
                Settings.shared.hasCompletedOnboarding = true
                self?.onboardingWindow?.close()
            })
            win.contentView = NSHostingView(rootView: root)
            win.delegate = self
            onboardingWindow = win
        }
        presentWindow(onboardingWindow)
    }
}
