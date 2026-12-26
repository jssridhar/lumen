import SwiftUI

/// Menu bar window: a summary of AI spend, CPU, memory, network and disk, in that order.
struct MenuBarPopoverView: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var state: AppState
    @ObservedObject private var ai = AIUsageStore.shared
    let onOpenDashboard: (DashboardTab, StorageCategoryKind?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 10)

            VStack(alignment: .leading, spacing: 12) {
                SummaryTiles(state: state, onOpenDashboard: onOpenDashboard)
                LocalPopoverInsightStrip(state: state)
                AIPopoverSection { onOpenDashboard(.ai, nil) }
                Divider()
                diskSection
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 12)

            Divider()
            footer
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        }
        .frame(width: 360)
        .background(DPColors.popoverBackground(scheme))
        .onAppear { SystemMonitor.shared.setMetricsViewerVisible(true) }
        .onDisappear { SystemMonitor.shared.setMetricsViewerVisible(false) }
    }

    private var header: some View {
        HStack(spacing: 8) {
            DPAppGlyph(size: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text("Lumen")
                    .font(.system(size: 13, weight: .semibold))
                Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            if state.isDemoMode {
                DPBadge(text: "Demo", tone: .violet, compact: true)
            }
            Spacer()
            Button {
                state.triggerDeepScan(force: true)
                ai.refresh()
            } label: {
                if state.isScanning || ai.isScanning {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.borderless)
            .frame(width: 24, height: 24)
            .help("Refresh disk and AI usage")
        }
    }

    private var diskSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                onOpenDashboard(.overview, nil)
            } label: {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Storage")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        if let d = state.delta {
                            Text(d.formatted)
                                .font(.system(size: 11))
                                .foregroundStyle(d.bytes >= 0 ? AdaptiveTone.positive.accent : AdaptiveTone.critical.accent)
                        }
                        Text("\(ByteFmt.format(state.snapshot.freeBytes)) free")
                            .font(.system(size: 11.5))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    SegmentedStorageBar(snapshot: state.snapshot, height: 6)
                    if let hog = state.snapshot.topHogs.first {
                        HStack(spacing: 6) {
                            Text("Largest")
                                .foregroundStyle(.secondary)
                            Text(hog.pinpointedTitle)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 4)
                            Text(ByteFmt.format(hog.bytes))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .font(.system(size: 11.5))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if state.snapshot.totalReclaimableBytes >= 200_000_000 {
                Button {
                    onOpenDashboard(.reclaim, nil)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "wand.and.stars")
                            .foregroundStyle(AdaptiveTone.warning.accent)
                        Text("\(ByteFmt.format(state.snapshot.totalReclaimableBytes)) can be reclaimed")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .font(.system(size: 11.5))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button {
                onOpenDashboard(.ai, nil)
            } label: {
                Text("Open Lumen").frame(minWidth: 84)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)

            Button {
                onOpenDashboard(.settings, nil)
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.bordered)
            .help("Settings")

            Spacer()

            Button("Quit") { state.quitExplicitly() }
                .buttonStyle(.bordered)
                .keyboardShortcut("q")
        }
        .controlSize(.regular)
    }
}

struct SegmentedStorageBar: View {
    @Environment(\.colorScheme) private var scheme
    let snapshot: StorageSnapshot
    let height: CGFloat

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let total = max(1, Double(snapshot.totalBytes))
            HStack(spacing: 1.5) {
                ForEach(snapshot.categories.filter { $0.bytes > 0 }) { slice in
                    let segW = max(3, w * (Double(slice.bytes) / total))
                    Rectangle()
                        .fill(slice.kind.color)
                        .frame(width: segW)
                }
                Spacer(minLength: 0)
            }
            .background(DPColors.trackFill(scheme))
            .clipShape(RoundedRectangle(cornerRadius: height / 2, style: .continuous))
        }
        .frame(height: height)
    }
}

/// Four headline numbers: AI spend, CPU, memory and disk.
private struct SummaryTiles: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var state: AppState
    @ObservedObject var sys = SystemMonitor.shared
    @ObservedObject var ai = AIUsageStore.shared
    let onOpenDashboard: (DashboardTab, StorageCategoryKind?) -> Void

    var body: some View {
        let today = ai.summary?.allToday
        let weekCost = ai.summary?.providers.reduce(0) { $0 + $1.week.cost } ?? 0
        let dailyAvg = weekCost / 7
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow {
                tile(title: "AI spend today",
                     value: today.map { AICostFmt.usd($0.cost) } ?? "—",
                     detail: today.map { _ in dailyAvg > 0 ? "avg \(AICostFmt.usd(dailyAvg))/day" : "no spend this week" } ?? "Indexing…",
                     fraction: today.map { dailyAvg > 0 ? $0.cost / (dailyAvg * 2) : 0 },
                     tint: AdaptiveTone.warning.accent) { onOpenDashboard(.ai, nil) }
                tile(title: "CPU",
                     value: TokFmt.percent(sys.cpuPercent),
                     detail: String(format: "Load %.2f", sys.loadAverage.0),
                     fraction: sys.cpuPercent / 100,
                     tint: (sys.cpuPercent >= 85 ? AdaptiveTone.critical : (sys.cpuPercent >= 60 ? .warning : .info)).accent) { onOpenDashboard(.system, nil) }
            }
            GridRow {
                tile(title: "Memory",
                     value: ByteFmt.format(sys.memoryUsedBytes),
                     detail: "of \(ByteFmt.format(sys.memoryTotalBytes, decimals: 0)) · \(sys.pressure.label.lowercased())",
                     fraction: sys.memoryUsedFraction, tint: sys.pressure.tone.accent) { onOpenDashboard(.system, nil) }
                tile(title: "Disk",
                     value: ByteFmt.format(state.snapshot.freeBytes),
                     detail: "free · \(state.snapshot.usedPercent)% used",
                     fraction: state.snapshot.usedFraction, tint: DPColors.pressureTone(for: state.snapshot.usedFraction).accent) { onOpenDashboard(.overview, nil) }
            }
            GridRow {
                networkTile.gridCellColumns(2)
            }
        }
    }

    private var networkTile: some View {
        Button { onOpenDashboard(.system, nil) } label: {
            HStack(spacing: 14) {
                Text("Network")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                HStack(spacing: 3) {
                    Image(systemName: "arrow.down").font(.system(size: 9, weight: .bold)).foregroundStyle(AdaptiveTone.info.accent)
                    Text(NetFmt.rate(sys.netDownBytesPerSec))
                }
                HStack(spacing: 3) {
                    Image(systemName: "arrow.up").font(.system(size: 9, weight: .bold)).foregroundStyle(AdaptiveTone.violet.accent)
                    Text(NetFmt.rate(sys.netUpBytesPerSec))
                }
                Spacer(minLength: 4)
                if let iface = sys.netInterface {
                    Text([iface, sys.netAddress].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .font(.system(size: 12, weight: .medium))
            .monospacedDigit()
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DPColors.cardSurface(scheme)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DPColors.cardBorder(scheme), lineWidth: 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func tile(title: String, value: String, detail: String, fraction: Double?, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.system(size: 18, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                HStack(spacing: 6) {
                    Text(detail)
                        .font(.system(size: 10.5))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(fraction == nil ? .clear : DPColors.trackFill(scheme))
                        Capsule().fill(tint).frame(width: fraction.map { max(3, geo.size.width * min(1, max(0, $0))) } ?? 0)
                    }
                }
                .frame(height: 3)
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DPColors.cardSurface(scheme)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DPColors.cardBorder(scheme), lineWidth: 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
