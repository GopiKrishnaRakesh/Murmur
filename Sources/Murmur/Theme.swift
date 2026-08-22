import SwiftUI

/// Murmur brand palette + reusable "liquid glass" styling.
enum Theme {
    static let primary = Color(hex: 0x4648D4)
    static let secondary = Color(hex: 0x8127CF)
    static let onSurface = Color(hex: 0x111C2D)
    static let onSurfaceVariant = Color(hex: 0x464554)
    static let outline = Color(hex: 0x767586)
    static let outlineVariant = Color(hex: 0xC7C4D7)
    static let surfaceVariant = Color(hex: 0xD8E3FB)
    static let background = Color(hex: 0xF9F9FF)
    static let error = Color(hex: 0xBA1A1A)

    static let brandGradient = LinearGradient(
        colors: [primary, secondary],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let brandGradientH = LinearGradient(
        colors: [primary, secondary],
        startPoint: .leading,
        endPoint: .trailing
    )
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
}

/// A translucent, rounded "glass" panel background.
struct GlassPanel: ViewModifier {
    var cornerRadius: CGFloat = 20
    var material: Material = .ultraThinMaterial
    var strokeOpacity: Double = 0.25

    func body(content: Content) -> some View {
        content
            .background(material, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(strokeOpacity), lineWidth: 1)
            )
    }
}

extension View {
    func glassPanel(cornerRadius: CGFloat = 20, material: Material = .ultraThinMaterial, strokeOpacity: Double = 0.25) -> some View {
        modifier(GlassPanel(cornerRadius: cornerRadius, material: material, strokeOpacity: strokeOpacity))
    }
}

/// Animated listening waveform (native replacement for the WebGL bars).
struct Waveform: View {
    var active: Bool
    var color: Color = .white
    var barCount: Int = 5
    @State private var phase: CGFloat = 0

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.06, paused: !active)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2.5) {
                ForEach(0..<barCount, id: \.self) { i in
                    Capsule()
                        .fill(color)
                        .frame(width: 3, height: barHeight(i: i, t: t))
                }
            }
        }
        .frame(height: 18)
        .animation(.easeInOut(duration: 0.1), value: active)
    }

    private func barHeight(i: Int, t: TimeInterval) -> CGFloat {
        guard active else { return 4 }
        let speed = 6.0
        let offset = Double(i) * 0.7
        let v = (sin(t * speed + offset) + 1) / 2   // 0…1
        return 4 + CGFloat(v) * 14
    }
}

/// A small pill toggle used in the popover.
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
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                ZStack {
                    Capsule()
                        .fill(isOn ? AnyShapeStyle(Theme.brandGradient) : AnyShapeStyle(Color.secondary.opacity(0.35)))
                        .frame(width: 34, height: 20)
                    Circle()
                        .fill(.white)
                        .frame(width: 16, height: 16)
                        .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
                        .offset(x: isOn ? 7 : -7)
                }
            }
            .padding(12)
            .glassPanel(cornerRadius: 12, material: .ultraThinMaterial, strokeOpacity: 0.15)
        }
        .buttonStyle(.plain)
    }
}
