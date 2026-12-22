import SwiftUI

/// Dual-polarity WCAG AA/AAA adaptive semantic tones aligned with Stitch DESIGN.md.
public enum AdaptiveTone: Sendable {
    case critical
    case warning
    case positive
    case info
    case neutral
    case violet
    case teal
    case pink

    /// Primary saturated accent dot / gauge / progress bar fill.
    public var accent: Color {
        switch self {
        case .critical: return Color(hex: "#EF4444")
        case .warning:  return Color(hex: "#F59E0B")
        case .positive: return Color(hex: "#10B981")
        case .info:     return Color(hex: "#3B82F6")
        case .neutral:  return Color(hex: "#64748B")
        case .violet:   return Color(hex: "#8B5CF6")
        case .teal:     return Color(hex: "#14B8A6")
        case .pink:     return Color(hex: "#EC4899")
        }
    }

    /// Deep saturated ink on Light surfaces / luminous high-contrast ink on Dark surfaces.
    public func ink(for scheme: ColorScheme) -> Color {
        switch (self, scheme) {
        case (.critical, .light): return Color(hex: "#991B1B")
        case (.critical, .dark):  return Color(hex: "#FECACA")
        case (.warning, .light):  return Color(hex: "#78350F")
        case (.warning, .dark):   return Color(hex: "#FDE68A")
        case (.positive, .light): return Color(hex: "#14532D")
        case (.positive, .dark):  return Color(hex: "#BBF7D0")
        case (.info, .light):     return Color(hex: "#1E3A8A")
        case (.info, .dark):      return Color(hex: "#BFDBFE")
        case (.neutral, .light):  return Color(hex: "#0F172A")
        case (.neutral, .dark):   return Color(hex: "#F1F5F9")
        case (.violet, .light):   return Color(hex: "#4C1D95")
        case (.violet, .dark):    return Color(hex: "#DDD6FE")
        case (.teal, .light):     return Color(hex: "#134E4A")
        case (.teal, .dark):      return Color(hex: "#99F6E4")
        case (.pink, .light):     return Color(hex: "#831843")
        case (.pink, .dark):      return Color(hex: "#FBCFE8")
        @unknown default:         return accent
        }
    }

    /// Explicit high-contrast container fills from Stitch DESIGN.md.
    public func badgeFill(for scheme: ColorScheme) -> Color {
        switch (self, scheme) {
        case (.critical, .light): return Color(hex: "#FEE2E2")
        case (.critical, .dark):  return Color(hex: "#4C1116")
        case (.warning, .light):  return Color(hex: "#FEF3C7")
        case (.warning, .dark):   return Color(hex: "#4A2807")
        case (.positive, .light): return Color(hex: "#DCFCE7")
        case (.positive, .dark):  return Color(hex: "#0B3B21")
        case (.info, .light):     return Color(hex: "#DBEAFE")
        case (.info, .dark):      return Color(hex: "#172E5C")
        case (.neutral, .light):  return Color(hex: "#E2E8F0")
        case (.neutral, .dark):   return Color(hex: "#242D40")
        case (.violet, .light):   return Color(hex: "#EDE9FE")
        case (.violet, .dark):    return Color(hex: "#321B5E")
        case (.teal, .light):     return Color(hex: "#CCFBF1")
        case (.teal, .dark):      return Color(hex: "#0D3B38")
        case (.pink, .light):     return Color(hex: "#FCE7F3")
        case (.pink, .dark):      return Color(hex: "#4C132D")
        @unknown default:         return accent.opacity(0.16)
        }
    }

    public func badgeStroke(for scheme: ColorScheme) -> Color {
        accent.opacity(scheme == .dark ? 0.45 : 0.34)
    }
}

public enum DPColors {
    /// Solid high-opacity backing defeating macOS 27 Liquid Glass popover washout.
    public static func popoverBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#111622").opacity(0.98) : Color(hex: "#FFFFFF").opacity(0.98)
    }

    public static func popoverBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#2D3343") : Color(hex: "#CBD5E1")
    }

    public static func windowCanvas(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#0A0E17") : Color(hex: "#F4F6FB")
    }

    public static func sidebarSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#0F141F") : Color(hex: "#EBEEF6")
    }

    public static func cardSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#151B29") : Color(hex: "#FFFFFF")
    }

    public static func cardSurfaceElevated(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#1C2436") : Color(hex: "#F8FAFF")
    }

    public static func cardBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#283248") : Color(hex: "#CBD5E1")
    }

    public static func borderStrong(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#3E4C6B") : Color(hex: "#94A3B8")
    }

    public static func divider(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#283248") : Color(hex: "#E2E8F0")
    }

    public static func primaryInk(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#F8FAFC") : Color(hex: "#0F172A")
    }

    public static func secondaryInk(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#CBD5E1") : Color(hex: "#334155")
    }

    public static func tertiaryInk(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#94A3B8") : Color(hex: "#475569")
    }

    public static func rowHover(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#1E2638") : Color(hex: "#F1F5F9")
    }

    public static func trackFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#283147") : Color(hex: "#E2E8F0")
    }

    public static func widgetBackgroundStart(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#0D1119") : Color(hex: "#FFFFFF")
    }

    public static func widgetBackgroundEnd(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#141B2B") : Color(hex: "#EEF2F9")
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
            .font(.system(size: compact ? 9 : 11, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(tone.ink(for: scheme))
            .padding(.horizontal, compact ? 5.5 : 8)
            .padding(.vertical, compact ? 1.5 : 3)
            .background(Capsule().fill(tone.badgeFill(for: scheme)))
            .overlay(Capsule().strokeBorder(tone.badgeStroke(for: scheme), lineWidth: 1))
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
                    .strokeBorder(DPColors.cardBorder(scheme), lineWidth: 1)
            )
            .shadow(
                color: scheme == .dark ? Color.black.opacity(0.24) : Color(hex: "#0F172A").opacity(0.04),
                radius: scheme == .dark ? 8 : 5,
                x: 0,
                y: 2
            )
    }
}

public extension View {
    func dpCard(cornerRadius: CGFloat = 14, padding: CGFloat = 16, elevated: Bool = false) -> some View {
        modifier(DPCardModifier(cornerRadius: cornerRadius, padding: padding, elevated: elevated))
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
