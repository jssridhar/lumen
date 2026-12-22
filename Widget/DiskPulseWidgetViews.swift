import SwiftUI
import WidgetKit
import AppIntents

struct DiskPulseWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DiskPulseEntry

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                SmallDiskPulseView(entry: entry)
            case .systemMedium:
                MediumDiskPulseView(entry: entry)
            case .systemLarge:
                LargeDiskPulseView(entry: entry)
            default:
                MediumDiskPulseView(entry: entry)
            }
        }
        .containerBackground(for: .widget) {
            WidgetBackgroundSurface(pressureColor: entry.snapshot.pressureColor)
        }
    }
}

private struct WidgetBackgroundSurface: View {
    @Environment(\.colorScheme) private var scheme
    let pressureColor: Color

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    DPColors.widgetBackgroundStart(scheme),
                    DPColors.widgetBackgroundEnd(scheme),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [pressureColor.opacity(scheme == .dark ? 0.16 : 0.08), .clear],
                center: .topLeading,
                startRadius: 4,
                endRadius: 220
            )
        }
    }
}

// MARK: - Small Widget

private struct SmallDiskPulseView: View {
    @Environment(\.colorScheme) private var scheme
    let entry: DiskPulseEntry

    private var snap: StorageSnapshot { entry.snapshot }

    var body: some View {
        let pTone = DPColors.pressureTone(for: snap.usedFraction)

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Spacer()
                ZStack {
                    Circle()
                        .stroke(DPColors.trackFill(scheme), lineWidth: 8)
                    Circle()
                        .trim(from: 0, to: snap.usedFraction)
                        .stroke(
                            pTone.accent,
                            style: StrokeStyle(lineWidth: 8, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text(ByteFmt.formatCompact(snap.freeBytes))
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundStyle(DPColors.primaryInk(scheme))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text("FREE")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(DPColors.tertiaryInk(scheme))
                            .tracking(0.8)
                        Text("\(snap.usedPercent)% used")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(pTone.ink(for: scheme))
                    }
                }
                .frame(width: 82, height: 82)
                Spacer()
            }

            WidgetSegmentedBar(snapshot: snap, height: 5)

            HStack(spacing: 6) {
                ForEach(snap.categories.prefix(2)) { slice in
                    HStack(spacing: 3) {
                        Circle()
                            .fill(slice.kind.color)
                            .frame(width: 5.5, height: 5.5)
                        Text(ByteFmt.formatCompact(slice.bytes))
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(DPColors.primaryInk(scheme))
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if let d = entry.delta {
                    let tone: AdaptiveTone = d.bytes >= 0 ? .positive : .critical
                    Text(ByteFmt.formatCompact(d.bytes).hasPrefix("-") ? ByteFmt.formatCompact(d.bytes) : "+\(ByteFmt.formatCompact(d.bytes))")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(tone.ink(for: scheme))
                } else if snap.totalReclaimableBytes >= 1_000_000_000 {
                    Text("~\(ByteFmt.formatCompact(snap.totalReclaimableBytes))")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(AdaptiveTone.warning.ink(for: scheme))
                }
            }
        }
        .padding(2)
        .widgetURL(URL(string: "diskpulse://open"))
    }
}

// MARK: - Medium Widget

private struct MediumDiskPulseView: View {
    @Environment(\.colorScheme) private var scheme
    let entry: DiskPulseEntry

    private var snap: StorageSnapshot { entry.snapshot }

    private var showHogs: Bool {
        switch entry.focusMode {
        case .topHogs: return true
        case .categories: return false
        case .smartAuto: return snap.usedFraction >= 0.90 && !snap.topHogs.isEmpty
        }
    }

    var body: some View {
        let pTone = DPColors.pressureTone(for: snap.usedFraction)

        HStack(spacing: 14) {
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .stroke(DPColors.trackFill(scheme), lineWidth: 8.5)
                    Circle()
                        .trim(from: 0, to: snap.usedFraction)
                        .stroke(
                            pTone.accent,
                            style: StrokeStyle(lineWidth: 8.5, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text(ByteFmt.formatCompact(snap.freeBytes))
                            .font(.system(size: 19, weight: .bold, design: .rounded))
                            .foregroundStyle(DPColors.primaryInk(scheme))
                            .monospacedDigit()
                            .minimumScaleFactor(0.7)
                            .lineLimit(1)
                        Text("FREE")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(DPColors.tertiaryInk(scheme))
                            .tracking(0.8)
                    }
                }
                .frame(width: 78, height: 78)

                Text("\(ByteFmt.formatCompact(snap.usedBytes)) / \(ByteFmt.formatCompact(snap.totalBytes))")
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(DPColors.secondaryInk(scheme))
                    .monospacedDigit()

                HStack(spacing: 5) {
                    if let d = entry.delta {
                        DPBadge(text: ByteFmt.formatDelta(d.bytes), tone: d.bytes >= 0 ? .positive : .critical, compact: true)
                    } else if snap.totalReclaimableBytes >= 1_000_000_000 {
                        DPBadge(text: "~\(ByteFmt.formatCompact(snap.totalReclaimableBytes)) win", tone: .warning, compact: true)
                    } else {
                        DPBadge(text: "\(snap.usedPercent)% used", tone: pTone, compact: true)
                    }

                    Button(intent: RefreshStorageIntent()) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(DPColors.secondaryInk(scheme))
                            .frame(width: 18, height: 18)
                            .background(Circle().fill(DPColors.cardSurfaceElevated(scheme)))
                            .overlay(Circle().strokeBorder(DPColors.cardBorder(scheme), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(width: 108)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(showHogs ? "TOP SPACE HOGS" : "STORAGE BREAKDOWN")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(DPColors.tertiaryInk(scheme))
                        .tracking(0.7)
                    Spacer()
                    Text(snap.volumeName)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(DPColors.tertiaryInk(scheme))
                }

                WidgetSegmentedBar(snapshot: snap, height: 6)

                if showHogs {
                    let maxB = max(1, snap.topHogs.first?.bytes ?? 1)
                    ForEach(snap.topHogs.prefix(5)) { hog in
                        let urlStr = "diskpulse://reveal?path=" + (hog.path.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")
                        Link(destination: URL(string: urlStr) ?? URL(string: "diskpulse://open")!) {
                            CompactBarRow(
                                label: hog.pinpointedTitle,
                                value: ByteFmt.format(hog.bytes),
                                color: (hog.smartTag.map(DPColors.tone(for:))?.accent) ?? hog.category.color,
                                fraction: Double(hog.bytes) / Double(maxB),
                                badgeText: compactBadge(for: hog),
                                badgeTone: compactBadgeTone(for: hog)
                            )
                        }
                    }
                } else {
                    let maxB = max(1, snap.categories.first?.bytes ?? 1)
                    ForEach(snap.categories.prefix(5)) { slice in
                        CompactBarRow(
                            label: slice.kind.shortTitle,
                            value: ByteFmt.format(slice.bytes),
                            color: slice.kind.color,
                            fraction: Double(slice.bytes) / Double(maxB)
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 2)
        .widgetURL(URL(string: "diskpulse://open"))
    }
}

// MARK: - Large Widget

private struct LargeDiskPulseView: View {
    @Environment(\.colorScheme) private var scheme
    let entry: DiskPulseEntry

    private var snap: StorageSnapshot { entry.snapshot }

    var body: some View {
        let pTone = DPColors.pressureTone(for: snap.usedFraction)

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(pTone.accent)
                            .frame(width: 7, height: 7)
                        Text(snap.volumeName)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(DPColors.primaryInk(scheme))
                        Text("· \(snap.pressureLabel)")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(pTone.ink(for: scheme))
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(ByteFmt.format(snap.freeBytes))
                            .font(.system(size: 27, weight: .bold, design: .rounded))
                            .foregroundStyle(DPColors.primaryInk(scheme))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text("free")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(DPColors.secondaryInk(scheme))
                    }
                    HStack(spacing: 5) {
                        DPBadge(text: "\(snap.usedPercent)% used", tone: pTone, compact: true)
                        if let d = entry.delta {
                            DPBadge(text: d.formatted, tone: d.bytes >= 0 ? .positive : .critical, compact: true)
                        }
                        if snap.purgeableBytes >= 500_000_000 {
                            DPBadge(text: "\(ByteFmt.formatCompact(snap.purgeableBytes)) purg.", tone: .neutral, compact: true)
                        }
                    }
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 6) {
                    Button(intent: RefreshStorageIntent()) {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 9, weight: .bold))
                            Text(ByteFmt.relativeAge(from: snap.scannedAt))
                                .font(.system(size: 9, weight: .semibold))
                        }
                        .foregroundStyle(DPColors.secondaryInk(scheme))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(DPColors.cardSurfaceElevated(scheme)))
                        .overlay(Capsule().strokeBorder(DPColors.cardBorder(scheme), lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    SparklineView(points: entry.history, color: pTone.accent)
                        .frame(width: 92, height: 34)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                WidgetSegmentedBar(snapshot: snap, height: 9)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 3) {
                    ForEach(snap.categories) { slice in
                        HStack(spacing: 5) {
                            Circle()
                                .fill(slice.kind.color)
                                .frame(width: 6, height: 6)
                            Text(slice.kind.shortTitle)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(DPColors.primaryInk(scheme))
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            Text(ByteFmt.format(slice.bytes))
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(DPColors.secondaryInk(scheme))
                                .monospacedDigit()
                        }
                    }
                }
            }

            Divider().overlay(DPColors.divider(scheme))

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("TOP SPACE HOGS")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(DPColors.tertiaryInk(scheme))
                        .tracking(0.7)
                    Spacer()
                    Text("Click to reveal in Finder")
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundStyle(DPColors.tertiaryInk(scheme))
                }

                let maxB = max(1, snap.topHogs.first?.bytes ?? 1)
                ForEach(snap.topHogs.prefix(5)) { hog in
                    let encoded = hog.path.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                    Link(destination: URL(string: "diskpulse://reveal?path=\(encoded)") ?? URL(string: "diskpulse://open")!) {
                        CompactBarRow(
                            label: hog.pinpointedTitle,
                            value: ByteFmt.format(hog.bytes),
                            color: (hog.smartTag.map(DPColors.tone(for:))?.accent) ?? hog.category.color,
                            fraction: Double(hog.bytes) / Double(maxB),
                            showFolderIcon: true,
                            badgeText: compactBadge(for: hog),
                            badgeTone: compactBadgeTone(for: hog)
                        )
                    }
                }
            }

            Spacer(minLength: 0)

            Link(destination: URL(string: "diskpulse://reclaim")!) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(AdaptiveTone.warning.ink(for: scheme))
                    Text(
                        snap.totalReclaimableBytes >= 200_000_000
                            ? "Reclaimable ~\(ByteFmt.format(snap.totalReclaimableBytes))"
                            : "Disk looks tidy"
                    )
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(AdaptiveTone.warning.ink(for: scheme))
                    Text("· " + snap.reclaimables.prefix(2).map { $0.title }.joined(separator: " · "))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(DPColors.secondaryInk(scheme))
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(AdaptiveTone.warning.ink(for: scheme))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(AdaptiveTone.warning.badgeFill(for: scheme)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(AdaptiveTone.warning.badgeStroke(for: scheme), lineWidth: 1))
            }
        }
        .padding(2)
        .widgetURL(URL(string: "diskpulse://open"))
    }
}

// MARK: - Shared Widget Components

private struct WidgetSegmentedBar: View {
    @Environment(\.colorScheme) private var scheme
    let snapshot: StorageSnapshot
    let height: CGFloat

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let total = max(1, Double(snapshot.totalBytes))
            HStack(spacing: 1) {
                ForEach(snapshot.categories.filter { $0.bytes > 0 }) { slice in
                    Rectangle()
                        .fill(slice.kind.color)
                        .frame(width: max(2.5, w * (Double(slice.bytes) / total)))
                }
                Spacer(minLength: 0)
            }
            .background(DPColors.trackFill(scheme))
            .clipShape(RoundedRectangle(cornerRadius: height / 2, style: .continuous))
        }
        .frame(height: height)
    }
}

private func compactBadge(for hog: FolderItem) -> String? {
    if let d = hog.deltaBytes, abs(d) >= 200_000_000 {
        let txt = ByteFmt.formatCompact(d)
        return txt.hasPrefix("-") ? txt : "+\(txt)"
    }
    if let tag = hog.smartTag, tag != .appData {
        return tag.compactTitle
    }
    if let age = hog.ageDays, age >= 30 {
        return "\(age)d+"
    }
    return nil
}

private func compactBadgeTone(for hog: FolderItem) -> AdaptiveTone {
    if let d = hog.deltaBytes, abs(d) >= 200_000_000 {
        return d < 0 ? .positive : .critical
    }
    return hog.smartTag.map(DPColors.tone(for:)) ?? .neutral
}

private struct CompactBarRow: View {
    @Environment(\.colorScheme) private var scheme
    let label: String
    let value: String
    let color: Color
    let fraction: Double
    var showFolderIcon: Bool = false
    var badgeText: String? = nil
    var badgeTone: AdaptiveTone = .neutral

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Circle()
                    .fill(color)
                    .frame(width: 5.5, height: 5.5)
                Text(label)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(DPColors.primaryInk(scheme))
                    .lineLimit(1)
                Spacer(minLength: 3)
                if let badgeText {
                    Text(badgeText)
                        .font(.system(size: 7.5, weight: .bold, design: .rounded))
                        .foregroundStyle(badgeTone.ink(for: scheme))
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(badgeTone.badgeFill(for: scheme)))
                        .lineLimit(1)
                }
                Text(value)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(DPColors.secondaryInk(scheme))
                    .monospacedDigit()
                if showFolderIcon {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 8.5))
                        .foregroundStyle(DPColors.tertiaryInk(scheme))
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(DPColors.trackFill(scheme))
                    Capsule()
                        .fill(color.opacity(0.92))
                        .frame(width: max(3, geo.size.width * CGFloat(min(1, max(0, fraction)))))
                }
            }
            .frame(height: 3)
        }
    }
}

private struct SparklineView: View {
    let points: [HistoryPoint]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            if points.count < 2 {
                HStack(spacing: 3) {
                    Spacer()
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 12))
                        .foregroundStyle(color.opacity(0.55))
                }
                .frame(maxHeight: .infinity)
            } else {
                let vals = points.map { Double($0.freeBytes) }
                let minV = vals.min() ?? 0
                let maxV = vals.max() ?? 1
                let span = max(1, maxV - minV)
                let w = geo.size.width
                let h = geo.size.height

                Path { path in
                    for (idx, v) in vals.enumerated() {
                        let x = w * CGFloat(idx) / CGFloat(max(1, vals.count - 1))
                        let y = h - (h * 0.8 * CGFloat((v - minV) / span) + h * 0.1)
                        if idx == 0 {
                            path.move(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.85, lineCap: .round, lineJoin: .round))
            }
        }
    }
}
