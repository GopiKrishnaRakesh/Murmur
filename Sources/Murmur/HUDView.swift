import SwiftUI
import AppKit

/// The floating dictation pill shown while listening.
struct HUDView: View {
    @ObservedObject var app: AppState

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(Theme.primary.opacity(0.15)).frame(width: 34, height: 34)
                Waveform(active: app.isListening, color: Theme.primary, barCount: 4)
                    .frame(width: 22)
            }

            Text(displayText)
                .font(.system(size: 15))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .truncationMode(.head)
                .frame(maxWidth: .infinity, alignment: .leading)

            statusPill

            Button(action: { app.stopDictation() }) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(Theme.control, in: Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(width: 460)
        .background(Theme.card, in: Capsule())
        .overlay(Capsule().stroke(Theme.hair, lineWidth: 1))
        .shadow(color: .black.opacity(0.28), radius: 20, y: 8)
    }

    private var displayText: String {
        let t = app.partialText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return t }
        return app.status
    }

    private var statusPill: some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkles").font(.system(size: 12))
            Text(pillLabel)
                .font(.system(size: 11, weight: .semibold))
                .textCase(.uppercase)
        }
        .foregroundStyle(Theme.primary)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Theme.primary.opacity(0.1), in: Capsule())
    }

    /// The HUD stays visible (isListening) through the brief "Finishing…" /
    /// "Transcribing…" tail after you stop talking — this used to still say
    /// "LISTENING" during that window, which reads as if it were ignoring you.
    private var pillLabel: String {
        let s = app.status.lowercased()
        if s.contains("model") { return "Loading" }
        if s.contains("finish") || s.contains("transcrib") { return "Processing" }
        return "Listening"
    }
}

/// Owns a borderless, non-activating floating panel that hosts the HUD.
final class HUDPanelController {
    private var panel: NSPanel?
    private let app: AppState

    init(app: AppState) { self.app = app }

    func show() {
        if panel == nil { build() }
        position()
        panel?.orderFrontRegardless()
    }

    func hide() { panel?.orderOut(nil) }

    private func build() {
        let hosting = NSHostingView(rootView: HUDView(app: app))
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 60),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        hosting.frame = panel.contentView!.bounds
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        self.panel = panel
    }

    private func position() {
        guard let panel, let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        let width: CGFloat = 480
        let height: CGFloat = 64
        let x = visible.midX - width / 2
        let y = visible.minY + 80
        panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
    }
}
