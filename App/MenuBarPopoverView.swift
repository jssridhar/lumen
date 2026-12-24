import SwiftUI

struct MenuBarPopoverView: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var state: AppState
    let onOpenDashboard: (DashboardTab, StorageCategoryKind?) -> Void

    var body: some View {
        let pressureTone = DPColors.pressureTone(for: state.snapshot.usedFraction)

        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Today")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(DPColors.primaryInk(scheme))
                        if state.isDemoMode {
                            DPBadge(text: "Demo", tone: .violet, compact: true)
                        }
                    }
                    Text(Date().formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DPColors.tertiaryInk(scheme))
                }
                Spacer()
                Button {
                    state.triggerDeepScan(force: true)
                    AIUsageStore.shared.refresh()
                } label: {
                    Group {
                        if state.isScanning || AIUsageStore.shared.isScanning {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DPColors.secondaryInk(scheme))
                        }
                    }
                    .frame(width: 28, height: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DPColors.cardSurfaceElevated(scheme)))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DPColors.cardBorder(scheme), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Refresh disk and AI usage")
            }

            SummaryTiles(state: state, onOpenDashboard: onOpenDashboard)

            AIPopoverSection {
                onOpenDashboard(.ai, nil)
            }

            Divider().overlay(DPColors.divider(scheme))

            // Compact disk section
            Button {
                onOpenDashboard(.hogs, nil)
            } label: {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("DISK")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(DPColors.tertiaryInk(scheme))
                            .tracking(0.6)
                        Spacer()
                        Text("\(state.snapshot.volumeName) · \(state.snapshot.pressureLabel)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(pressureTone.ink(for: scheme))
                        if let d = state.delta {
                            DPBadge(text: d.formatted, tone: d.bytes >= 0 ? .positive : .critical, compact: true)
                        }
                    }
                    SegmentedStorageBar(snapshot: state.snapshot, height: 8)
                    if let hog = state.snapshot.topHogs.first {
                        HStack(spacing: 6) {
                            Text("Biggest:")
                                .foregroundStyle(DPColors.tertiaryInk(scheme))
                            Text(hog.pinpointedTitle)
                                .foregroundStyle(DPColors.primaryInk(scheme))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(ByteFmt.format(hog.bytes))
                                .monospacedDigit()
                                .foregroundStyle(DPColors.secondaryInk(scheme))
                        }
                        .font(.system(size: 11, weight: .medium))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open Space Hogs")

            // Reclaimable banner
            if state.snapshot.totalReclaimableBytes >= 200_000_000 {
                Button {
                    onOpenDashboard(.reclaim, nil)
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AdaptiveTone.warning.ink(for: scheme))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Reclaimable ~\(ByteFmt.format(state.snapshot.totalReclaimableBytes))")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(AdaptiveTone.warning.ink(for: scheme))
                            Text(state.snapshot.reclaimables.prefix(3).map { $0.title }.joined(separator: " · "))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(DPColors.secondaryInk(scheme))
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(AdaptiveTone.warning.ink(for: scheme))
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(AdaptiveTone.warning.badgeFill(for: scheme))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(AdaptiveTone.warning.badgeStroke(for: scheme), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }

            Divider().overlay(DPColors.divider(scheme))

            // Footer actions
            HStack(spacing: 8) {
                Button("Open Dashboard") {
                    onOpenDashboard(.ai, nil)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("Disk Details") {
                    onOpenDashboard(.overview, nil)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button("Quit") {
                    state.quitExplicitly()
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .foregroundStyle(DPColors.secondaryInk(scheme))
            }

            Text(
                state.isScanning
                    ? state.scanStatusText
                    : "Scanned \(ByteFmt.relativeAge(from: state.snapshot.scannedAt)) · took \(String(format: "%.1fs", state.snapshot.scanDurationSeconds))"
            )
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(DPColors.tertiaryInk(scheme))
            .lineLimit(1)
        }
        .padding(16)
        .frame(width: 380)
        .background(DPColors.popoverBackground(scheme))
        .overlay(
            Rectangle()
                .strokeBorder(DPColors.popoverBorder(scheme), lineWidth: 1)
        )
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

/// Four headline numbers: CPU, memory, disk and AI spend.
private struct SummaryTiles: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var state: AppState
    @ObservedObject var sys = SystemMonitor.shared
    @ObservedObject var ai = AIUsageStore.shared
    let onOpenDashboard: (DashboardTab, StorageCategoryKind?) -> Void

    var body: some View {
        let today = ai.summary?.allToday
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            tile(title: "AI spend today",
                 value: today.map { AICostFmt.usd($0.cost) } ?? "…",
                 detail: today.map { "\(TokFmt.compact($0.total)) tokens · \(TokFmt.compact($0.output)) out" } ?? "Indexing logs",
                 fraction: nil, tone: .warning) { onOpenDashboard(.ai, nil) }
            tile(title: "CPU",
                 value: TokFmt.percent(sys.cpuPercent),
                 detail: String(format: "Load %.1f · %d cores", sys.loadAverage.0, sys.coreCount),
                 fraction: sys.cpuPercent / 100, tone: sys.cpuPercent >= 85 ? .critical : (sys.cpuPercent >= 60 ? .warning : .positive)) { onOpenDashboard(.ai, nil) }
            tile(title: "Memory",
                 value: "\(ByteFmt.formatCompact(sys.memoryUsedBytes)) / \(ByteFmt.formatCompact(sys.memoryTotalBytes))",
                 detail: "Pressure \(sys.pressure.label.lowercased()) · swap \(ByteFmt.formatCompact(sys.swapUsedBytes))",
                 fraction: sys.memoryUsedFraction, tone: sys.pressure.tone) { onOpenDashboard(.ai, nil) }
            tile(title: "Disk free",
                 value: ByteFmt.format(state.snapshot.freeBytes),
                 detail: "\(state.snapshot.usedPercent)% of \(ByteFmt.format(state.snapshot.totalBytes, decimals: 0)) used",
                 fraction: state.snapshot.usedFraction, tone: DPColors.pressureTone(for: state.snapshot.usedFraction)) { onOpenDashboard(.overview, nil) }
        }
    }

    private func tile(title: String, value: String, detail: String, fraction: Double?, tone: AdaptiveTone, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title.uppercased())
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(DPColors.tertiaryInk(scheme))
                Text(value)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(DPColors.primaryInk(scheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let fraction {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(DPColors.trackFill(scheme))
                            Capsule().fill(tone.accent).frame(width: max(4, geo.size.width * min(1, max(0, fraction))))
                        }
                    }
                    .frame(height: 4)
                }
                Text(detail)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(DPColors.secondaryInk(scheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DPColors.cardSurfaceElevated(scheme)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(DPColors.cardBorder(scheme), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
