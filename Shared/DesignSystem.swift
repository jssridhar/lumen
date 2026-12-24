import SwiftUI
import AppKit

/// Semantic tones mapped to Apple's system colors, which adapt to light/dark mode and Increase Contrast.
public enum AdaptiveTone: Sendable {
    case critical
    case warning
    case positive
    case info
    case neutral
    case violet
    case teal
    case pink

    private var nsColor: NSColor {
        switch self {
        case .critical: return .systemRed
        case .warning:  return .systemOrange
        case .positive: return .systemGreen
        case .info:     return .systemBlue
        case .neutral:  return .systemGray
        case .violet:   return .systemPurple
        case .teal:     return .systemTeal
        case .pink:     return .systemPink
        }
    }

    /// Fill for dots, gauges and chart marks.
    public var accent: Color { Color(nsColor: nsColor) }

    /// Text tinted with the tone. Neutral text uses the regular label color.
    public func ink(for scheme: ColorScheme) -> Color {
        self == .neutral ? Color(nsColor: .secondaryLabelColor) : Color(nsColor: nsColor)
    }

    public func badgeFill(for scheme: ColorScheme) -> Color {
        accent.opacity(scheme == .dark ? 0.20 : 0.12)
    }

    public func badgeStroke(for scheme: ColorScheme) -> Color { .clear }
}

/// Neutral surfaces modelled on System Settings and Activity Monitor: no tint, hairline separators, no heavy shadows.
public enum DPColors {
    public static func popoverBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#1E1E20") : Color(hex: "#F6F6F7")
    }

    public static func popoverBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.10)
    }

    public static func windowCanvas(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#1C1C1E") : Color(hex: "#F5F5F7")
    }

    public static func sidebarSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#232325") : Color(hex: "#EDEDEF")
    }

    public static func cardSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#27272A") : Color.white
    }

    public static func cardSurfaceElevated(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.035)
    }

    public static func cardBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.08)
    }

    public static func borderStrong(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.22) : Color.black.opacity(0.22)
    }

    public static func divider(_ scheme: ColorScheme) -> Color {
        Color(nsColor: .separatorColor)
    }

    public static func primaryInk(_ scheme: ColorScheme) -> Color {
        Color(nsColor: .labelColor)
    }

    public static func secondaryInk(_ scheme: ColorScheme) -> Color {
        Color(nsColor: .secondaryLabelColor)
    }

    public static func tertiaryInk(_ scheme: ColorScheme) -> Color {
        Color(nsColor: .secondaryLabelColor).opacity(0.78)
    }

    public static func rowHover(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.04)
    }

    public static func trackFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08)
    }

    public static func widgetBackgroundStart(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#1C1C1E") : Color.white
    }

    public static func widgetBackgroundEnd(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#242427") : Color(hex: "#F4F4F6")
    }

    public static func pressureTone(for fraction: Double) -> AdaptiveTone {
        if fraction < 0.75 { return .positive }
        if fraction < 0.88 { return .warning }
        return .critical
    }

    public static func tone(for tag: SmartHogTag) -> AdaptiveTone {
        switch tag {
        case .safeCache:    return .positive
        case .devBloat:     return .warning
        case .offloadMedia: return .violet
        case .cold:         return .neutral
        case .vmRuntime:    return .pink
        case .archives:     return .teal
        case .appData:      return .info
        }
    }
}

public struct DPBadge: View {
    @Environment(\.colorScheme) private var scheme
    let text: String
    let tone: AdaptiveTone
    var compact: Bool = false

    public init(text: String, tone: AdaptiveTone, compact: Bool = false) {
        self.text = text
        self.tone = tone
        self.compact = compact
    }

    public var body: some View {
        Text(text)
            .font(.system(size: compact ? 9.5 : 11, weight: .medium))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(tone.ink(for: scheme))
            .padding(.horizontal, compact ? 5 : 7)
            .padding(.vertical, compact ? 1 : 2.5)
            .background(RoundedRectangle(cornerRadius: compact ? 4 : 5, style: .continuous).fill(tone.badgeFill(for: scheme)))
    }
}

public struct DPCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var cornerRadius: CGFloat
    var padding: CGFloat
    var elevated: Bool

    public func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(elevated ? DPColors.cardSurfaceElevated(scheme) : DPColors.cardSurface(scheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(DPColors.cardBorder(scheme), lineWidth: 0.5)
            )
            .shadow(color: scheme == .dark ? .clear : Color.black.opacity(0.035), radius: 1.5, x: 0, y: 0.5)
    }
}

public extension View {
    /// Corner radius is capped at 10 pt so every card in the app shares the same shape.
    func dpCard(cornerRadius: CGFloat = 10, padding: CGFloat = 16, elevated: Bool = false) -> some View {
        modifier(DPCardModifier(cornerRadius: min(cornerRadius, 10), padding: padding, elevated: elevated))
    }
}

/// Small uppercase section label used above groups, like System Settings.
public struct DPSectionHeader: View {
    let title: String
    var trailing: String? = nil

    public init(_ title: String, trailing: String? = nil) {
        self.title = title
        self.trailing = trailing
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(nsColor: .labelColor))
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .lineLimit(1)
            }
        }
    }
}

/// Crisp vector brand mark mirroring AppIcon.icns for Sidebar, Onboarding, and Banners.
public struct DPAppGlyph: View {
    var size: CGFloat = 34

    public init(size: CGFloat = 34) {
        self.size = size
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: "#0B101D"), Color(hex: "#18223A")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.20), lineWidth: max(0.75, size * 0.025))
                )

            let ringD = size * 0.62
            let strokeW = max(2.2, size * 0.11)
            Group {
                arc(from: 0.055, to: 0.220, color: "#8B5CF6", lineWidth: strokeW)
                arc(from: 0.310, to: 0.440, color: "#3B82F6", lineWidth: strokeW)
                arc(from: 0.530, to: 0.650, color: "#F97316", lineWidth: strokeW)
                arc(from: 0.740, to: 0.815, color: "#F59E0B", lineWidth: strokeW)
                arc(from: 0.905, to: 0.965, color: "#14B8A6", lineWidth: strokeW)
            }
            .frame(width: ringD, height: ringD)

            PulseWaveShape()
                .stroke(Color.white, style: StrokeStyle(lineWidth: max(1.3, size * 0.048), lineCap: .round, lineJoin: .round))
                .frame(width: size * 0.32, height: size * 0.24)
        }
        .frame(width: size, height: size)
    }

    private func arc(from: CGFloat, to: CGFloat, color: String, lineWidth: CGFloat) -> some View {
        Circle()
            .trim(from: from, to: to)
            .stroke(Color(hex: color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            .rotationEffect(.degrees(-90))
    }
}

private struct PulseWaveShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width
        let h = rect.height
        let midY = rect.midY
        p.move(to: CGPoint(x: 0, y: midY))
        p.addLine(to: CGPoint(x: w * 0.26, y: midY))
        p.addLine(to: CGPoint(x: w * 0.38, y: h * 0.26))
        p.addLine(to: CGPoint(x: w * 0.50, y: h * 0.90))
        p.addLine(to: CGPoint(x: w * 0.62, y: h * 0.08))
        p.addLine(to: CGPoint(x: w * 0.74, y: h * 0.66))
        p.addLine(to: CGPoint(x: w * 0.82, y: midY))
        p.addLine(to: CGPoint(x: w, y: midY))
        return p
    }
}
