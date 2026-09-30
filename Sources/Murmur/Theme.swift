import SwiftUI
import AppKit

/// Murmur design system — a clean, solid, macOS-native palette with a single
/// blue accent (light + dark). Centralized so every surface stays consistent.
enum Theme {
    // Accent
    static let accent = Color(hex: 0x4C8DFF)
    static let accentDim = Color(hex: 0x3A7DF0)
    static let destructive = Color(light: Color(hex: 0xE5484D), dark: Color(hex: 0xFF5C5C))

    // Solid surfaces (adaptive)
    static let surface  = Color(light: Color(hex: 0xF2F2F5), dark: Color(hex: 0x1B1B1D))
    static let sidebar  = Color(light: Color(hex: 0xEBEBEF), dark: Color(hex: 0x201F22))
    static let card     = Color(light: Color(hex: 0xFFFFFF), dark: Color(hex: 0x2A2A2D))
    static let card2    = Color(light: Color(hex: 0xF3F3F6), dark: Color(hex: 0x323236))
    static let control  = Color(light: Color(hex: 0xE6E6EC), dark: Color(hex: 0x3A3A3E))

    // Text
    static let textPrimary   = Color(light: Color(hex: 0x1A1A1C), dark: Color(hex: 0xF2F2F5))
    static let textSecondary = Color(light: Color(hex: 0x6B6B72), dark: Color(hex: 0x9A9AA2))
    static let textTertiary  = Color(light: Color(hex: 0x9A9AA0), dark: Color(hex: 0x6E6E76))
    static let hair = Color(light: Color.black.opacity(0.08), dark: Color.white.opacity(0.09))

    // Legacy aliases so existing views keep compiling — now blue/solid.
    static var primary: Color { accent }
    static var secondary: Color { accentDim }
    static var onSurface: Color { textPrimary }
    static var onSurfaceVariant: Color { textSecondary }
    static var outline: Color { textTertiary }
    static var outlineVariant: Color { textTertiary }
    static var background: Color { surface }
    static var surfaceVariant: Color { card2 }
    static var error: Color { destructive }

    static let brandGradient = LinearGradient(colors: [accent, accentDim], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let brandGradientH = LinearGradient(colors: [accent, accentDim], startPoint: .leading, endPoint: .trailing)
}

extension Color {
    init(hex: UInt, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xff) / 255,
            green: Double((hex >> 8) & 0xff) / 255,
            blue: Double(hex & 0xff) / 255,
            opacity: alpha
        )
    }

    /// Dynamic color that adapts to light/dark automatically.
    init(light: Color, dark: Color) {
        self = Color(nsColor: NSColor(name: nil, dynamicProvider: { appearance in
            switch appearance.bestMatch(from: [.aqua, .darkAqua]) {
            case .darkAqua: return NSColor(dark)
            default: return NSColor(light)
            }
        }))
    }
}

/// A solid, rounded card surface (replaces the old glass panels).
struct SurfaceCard: ViewModifier {
    var cornerRadius: CGFloat = 12
    var fill: Color = Theme.card
    func body(content: Content) -> some View {
        content
            .background(fill, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).stroke(Theme.hair, lineWidth: 1))
    }
}

extension View {
    func card(cornerRadius: CGFloat = 12, fill: Color = Theme.card) -> some View {
        modifier(SurfaceCard(cornerRadius: cornerRadius, fill: fill))
    }
    /// Back-compat shim for older call sites — now a solid card, not glass.
    func glassPanel(cornerRadius: CGFloat = 12, material: Material = .ultraThinMaterial, strokeOpacity: Double = 0.25) -> some View {
        modifier(SurfaceCard(cornerRadius: cornerRadius, fill: Theme.card2))
    }
    /// Uppercase, letter-spaced section label (Vorssaint-style).
    func sectionLabel() -> some View {
        self.font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.textSecondary)
            .tracking(0.8)
            .textCase(.uppercase)
    }
}

/// Animated listening waveform.
struct Waveform: View {
    var active: Bool
    var color: Color = .white
    var barCount: Int = 5

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.06, paused: !active)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2.5) {
                ForEach(0..<barCount, id: \.self) { i in
                    Capsule().fill(color).frame(width: 3, height: barHeight(i: i, t: t))
                }
            }
        }
        .frame(height: 18)
        .animation(.easeInOut(duration: 0.1), value: active)
    }

    private func barHeight(i: Int, t: TimeInterval) -> CGFloat {
        guard active else { return 4 }
        let v = (sin(t * 6.0 + Double(i) * 0.7) + 1) / 2
        return 4 + CGFloat(v) * 14
    }
}

/// Vorssaint-style switch: blue when on, neutral control when off.
struct GlassToggle: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { isOn.toggle() }
        } label: {
            HStack {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 8)
                ZStack {
                    Capsule().fill(isOn ? Theme.accent : Theme.control).frame(width: 34, height: 20)
                    Circle().fill(.white).frame(width: 16, height: 16)
                        .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
                        .offset(x: isOn ? 7 : -7)
                }
            }
            .padding(12)
            .card(cornerRadius: 10, fill: Theme.card2)
        }
        .buttonStyle(.plain)
    }
}
