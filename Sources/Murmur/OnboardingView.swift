import SwiftUI

/// First-run onboarding: walks through Microphone, Accessibility, and the hotkey.
struct OnboardingView: View {
    @ObservedObject var app: AppState
    var onFinish: () -> Void

    var body: some View {
        ZStack {
            meshBackground
            VStack(spacing: 28) {
                logo
                VStack(spacing: 12) {
                    stepMic
                    stepAccessibility
                    stepHotkey
                }
                .frame(maxWidth: 460)

                Button(action: onFinish) {
                    Text(allReady ? "Start Using Murmur" : "I'll finish setup later")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(allReady ? .white : Theme.onSurfaceVariant)
                        .padding(.horizontal, 24).padding(.vertical, 12)
                        .background {
                            if allReady {
                                Capsule().fill(Theme.brandGradient)
                            } else {
                                Capsule().fill(Color.primary.opacity(0.06))
                            }
                        }
                }
                .buttonStyle(.plain)
            }
            .padding(40)
        }
        .frame(width: 620, height: 640)
    }

    private var allReady: Bool { app.micGranted && app.accessibilityGranted }

    // MARK: Logo

    private var logo: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(.ultraThinMaterial).frame(width: 96, height: 96)
                    .overlay(Circle().stroke(Color.white.opacity(0.4), lineWidth: 1))
                    .shadow(color: .black.opacity(0.1), radius: 10, y: 5)
                Image(systemName: "waveform")
                    .font(.system(size: 42, weight: .semibold))
                    .foregroundStyle(Theme.brandGradient)
            }
            Text("Murmur")
                .font(.system(size: 44, weight: .bold))
                .foregroundStyle(Theme.brandGradient)
            Text("Talk. We'll do the typing.")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Theme.onSurfaceVariant)
        }
    }

    // MARK: Steps

    private var stepMic: some View {
        StepCard(
            icon: "mic.fill",
            title: "Grant Mic Access",
            subtitle: "Allow Murmur to hear your voice so it can transcribe.",
            done: app.micGranted,
            actionTitle: "Allow",
            enabled: true
        ) { app.requestMic { _ in } }
    }

    private var stepAccessibility: some View {
        StepCard(
            icon: "accessibility",
            title: "Enable Accessibility",
            subtitle: "Required to type into other apps. We only type when you dictate. You may need to relaunch after enabling.",
            done: app.accessibilityGranted,
            actionTitle: "Open Settings",
            enabled: app.micGranted
        ) { app.openAccessibilitySettings() }
    }

    private var stepHotkey: some View {
        StepCard(
            icon: "command",
            title: "Your Hotkey",
            subtitle: "Press this anywhere to start or stop dictation.",
            done: true,
            actionTitle: app.hotKeyLabel,
            enabled: false,
            actionIsBadge: true
        ) {}
    }

    private var meshBackground: some View {
        ZStack {
            Theme.background
            RadialGradient(colors: [Theme.primary.opacity(0.12), .clear], center: .topLeading, startRadius: 0, endRadius: 400)
            RadialGradient(colors: [Theme.secondary.opacity(0.12), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 400)
        }
        .ignoresSafeArea()
    }
}

private struct StepCard: View {
    let icon: String
    let title: String
    let subtitle: String
    let done: Bool
    let actionTitle: String
    let enabled: Bool
    var actionIsBadge: Bool = false
    let action: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().fill(done ? Theme.primary.opacity(0.15) : Theme.surfaceVariant.opacity(0.6))
                    .frame(width: 48, height: 48)
                Image(systemName: done ? "checkmark" : icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(done ? Theme.primary : Theme.outline)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.onSurface)
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)

            if actionIsBadge {
                Text(actionTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.primary)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Theme.primary.opacity(0.1), in: Capsule())
            } else if done {
                Text("Done")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.primary)
                    .padding(.horizontal, 12).padding(.vertical, 8)
            } else {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(enabled ? .white : Theme.outline)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background {
                            if enabled { Capsule().fill(Theme.primary) }
                            else { Capsule().fill(Theme.surfaceVariant.opacity(0.6)) }
                        }
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
            }
        }
        .padding(18)
        .glassPanel(cornerRadius: 16, material: .ultraThinMaterial, strokeOpacity: 0.2)
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(done ? AnyShapeStyle(Theme.brandGradient) : AnyShapeStyle(Theme.primary.opacity(enabled ? 0.5 : 0.15)))
                .frame(width: 4)
                .padding(.vertical, 10)
        }
        .opacity(enabled || done || actionIsBadge ? 1 : 0.6)
    }
}
