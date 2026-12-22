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
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(pressureTone.accent)
                            .frame(width: 8, height: 8)
                        Text(state.snapshot.volumeName)
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(DPColors.primaryInk(scheme))
                        Text("· \(state.snapshot.pressureLabel)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(pressureTone.ink(for: scheme))
                        if state.isDemoMode {
                            DPBadge(text: "Demo", tone: .violet, compact: true)
                        }
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(ByteFmt.format(state.snapshot.freeBytes))
                            .font(.system(size: 27, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(DPColors.primaryInk(scheme))
                        Text("free of \(ByteFmt.format(state.snapshot.totalBytes, decimals: 0))")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(DPColors.secondaryInk(scheme))
                    }
                }
                Spacer()
                Button {
                    state.triggerDeepScan(force: true)
                } label: {
                    Group {
                        if state.isScanning {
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
                .help("Rescan disk usage now")
            }

            // High-contrast non-wrapping status pills
            HStack(spacing: 6) {
                DPBadge(text: "\(state.snapshot.usedPercent)% used", tone: pressureTone)
                if let d = state.delta {
                    DPBadge(text: d.formatted, tone: d.bytes >= 0 ? .positive : .critical)
                }
                if state.snapshot.purgeableBytes >= 500_000_000 {
                    DPBadge(text: "\(ByteFmt.format(state.snapshot.purgeableBytes)) purgeable", tone: .neutral)
                }
                Spacer(minLength: 0)
            }

            // Segmented bar + clickable 2-col legend
            VStack(alignment: .leading, spacing: 9) {
                SegmentedStorageBar(snapshot: state.snapshot, height: 10)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 5) {
                    ForEach(state.snapshot.categories) { slice in
                        Button {
                            onOpenDashboard(.hogs, slice.kind)
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(slice.kind.color)
                                    .frame(width: 7.5, height: 7.5)
                                Text(slice.kind.shortTitle)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(DPColors.primaryInk(scheme))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(ByteFmt.format(slice.bytes))
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(DPColors.secondaryInk(scheme))
                                    .monospacedDigit()
                            }
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Inspect \(slice.kind.title)")
                    }
                }
            }

            Divider().overlay(DPColors.divider(scheme))

            // Top Space Hogs with Finder & Terminal buttons
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("TOP SPACE HOGS")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(DPColors.tertiaryInk(scheme))
                        .tracking(0.6)
                    Spacer()
                    Text("Finder · Terminal")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(DPColors.tertiaryInk(scheme))
                }

                if state.snapshot.topHogs.isEmpty {
                    Text(state.isScanning ? state.scanStatusText : "Run a scan to inspect folders.")
                        .font(.caption)
                        .foregroundStyle(DPColors.secondaryInk(scheme))
                        .padding(.vertical, 6)
                } else {
                    ForEach(state.snapshot.topHogs.prefix(5)) { hog in
                        let tagTone = hog.smartTag.map(DPColors.tone(for:)) ?? .neutral
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 7) {
                                Circle()
                                    .fill(tagTone.accent)
                                    .frame(width: 7, height: 7)
                                Text(hog.pinpointedTitle)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(DPColors.primaryInk(scheme))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(ByteFmt.format(hog.bytes))
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(DPColors.primaryInk(scheme))

                                // Quick Finder & Terminal action icons
                                HStack(spacing: 3) {
                                    Button {
                                        state.revealInFinder(path: hog.path)
                                    } label: {
                                        Image(systemName: "folder")
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(DPColors.secondaryInk(scheme))
                                            .frame(width: 22, height: 22)
                                            .background(RoundedRectangle(cornerRadius: 6).fill(DPColors.cardSurface(scheme)))
                                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(DPColors.cardBorder(scheme), lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                    .help("Reveal in Finder")

                                    Button {
                                        state.openInTerminal(path: hog.path)
                                    } label: {
                                        Image(systemName: "terminal")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(DPColors.secondaryInk(scheme))
                                            .frame(width: 22, height: 22)
                                            .background(RoundedRectangle(cornerRadius: 6).fill(DPColors.cardSurface(scheme)))
                                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(DPColors.cardBorder(scheme), lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                    .help("Open folder in Terminal")
                                }
                            }
                            HStack(spacing: 5) {
                                if let tag = hog.smartTag {
                                    DPBadge(text: tag.title, tone: DPColors.tone(for: tag), compact: true)
                                }
                                if let d = hog.deltaBytes {
                                    DPBadge(
                                        text: d < 0 ? "↘ \(ByteFmt.format(d))" : "↗ +\(ByteFmt.format(d))",
                                        tone: d < 0 ? .positive : .critical,
                                        compact: true
                                    )
                                }
                                if let sum = hog.detailSummary {
                                    Text(sum)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(DPColors.tertiaryInk(scheme))
                                        .lineLimit(1)
                                }
                            }
                            .padding(.leading, 14)
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(DPColors.cardSurfaceElevated(scheme))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(DPColors.cardBorder(scheme), lineWidth: 1)
                        )
                    }
                }
            }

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
                    onOpenDashboard(.overview, nil)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("Storage Settings") {
                    state.openStorageSettings()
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
