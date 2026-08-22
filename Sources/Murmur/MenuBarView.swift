import SwiftUI

/// The popover shown from the menu-bar icon. Uses adaptive (theme-aware) colors
/// over a frosted-glass material so it blends into light and dark alike.
struct MenuBarView: View {
    @ObservedObject var app: AppState

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            transcription
            controls
            Divider()
            footer
        }
        .frame(width: 320, height: 480)
        // Background is provided by the panel's behind-window glass.
    }

    // MARK: Header

    private var header: some View {
        HStack {
            Text("Murmur")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Theme.brandGradientH)
            Spacer()
            PulsingOrb(active: app.isListening)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: Transcription

    private var transcription: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if app.history.isEmpty && app.partialText.isEmpty {
                        emptyState
                    }
                    ForEach(app.history) { line in
                        Text(line.text)
                            .font(.system(size: 15))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(line.id)
                    }
                    if !app.partialText.isEmpty {
                        Text(app.partialText)
                            .font(.system(size: 15))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id("partial")
                    }
                    if app.isListening {
                        HStack(spacing: 8) {
                            Circle().fill(Theme.primary).frame(width: 6, height: 6)
                            Text(app.status)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.primary)
                        }
                        .id("status")
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
            .onChange(of: app.partialText) { _ in withAnimation { proxy.scrollTo("partial", anchor: .bottom) } }
            .onChange(of: app.history.count) { _ in
                if let last = app.history.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Talk. We'll do the typing.")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.primary)
            Text("Press \(app.hotKeyLabel) anywhere, or hit the button below.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .padding(.top, 8)
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: 12) {
            Button(action: { app.toggleDictation() }) {
                HStack {
                    HStack(spacing: 10) {
                        Image(systemName: app.isListening ? "waveform" : "mic.fill")
                            .foregroundStyle(.white)
                            .font(.system(size: 16, weight: .semibold))
                        Text(app.isListening ? "Dictating…" : "Start Dictation")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white)
                    }
                    Spacer()
                    Waveform(active: app.isListening)
                        .frame(width: 56)
                        .opacity(app.isListening ? 1 : 0.35)
                }
                .padding(14)
                .background(Theme.brandGradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: Theme.primary.opacity(0.3), radius: 8, y: 3)
            }
            .buttonStyle(.plain)

            HStack(spacing: 8) {
                GlassToggle(title: "Smart Clean", isOn: app.smartClean)
                GlassToggle(title: "Pro Mode", isOn: app.proMode)
            }

            Button(action: { app.openTranscripts() }) {
                HStack(spacing: 10) {
                    Image(systemName: "note.text")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.primary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Notes & Meetings")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(.primary)
                        Text("Record, transcribe & save")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                }
                .padding(12)
                .glassPanel(cornerRadius: 12, material: .ultraThinMaterial, strokeOpacity: 0.15)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(Color.primary.opacity(0.03))
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 8) {
            footerButton(icon: "gearshape", help: "Settings") { app.openSettings() }
            footerButton(icon: "waveform.and.magnifyingglass", help: "Transcripts & Meetings") { app.openTranscripts() }

            Spacer()

            Text(app.hotKeyLabel)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))

            Spacer()

            footerButton(icon: "power", help: "Quit Murmur") { app.quit() }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.primary.opacity(0.04))
    }

    private func footerButton(icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 32, height: 32)
                .background(Color.primary.opacity(0.06), in: Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// Small pulsing gradient dot used in the popover header.
struct PulsingOrb: View {
    var active: Bool
    @State private var animate = false

    var body: some View {
        Circle()
            .fill(Theme.brandGradient)
            .frame(width: 12, height: 12)
            .overlay(
                Circle()
                    .stroke(Theme.primary.opacity(0.4), lineWidth: 6)
                    .scaleEffect(animate ? 2 : 1)
                    .opacity(animate ? 0 : 0.6)
            )
            .onAppear { if active { startPulse() } }
            .onChange(of: active) { on in
                animate = false
                if on { startPulse() }
            }
    }

    private func startPulse() {
        withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { animate = true }
    }
}
