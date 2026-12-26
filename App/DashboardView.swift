import SwiftUI
import Charts

enum HogSmartFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case safeCache = "Safe Cache"
    case devBloat = "Dev Bloat"
    case offloadMedia = "Offloadable"
    case archives = "Archives"
    case cold = "Cold 30d+"
    case movers = "Movers"

    var id: String { rawValue }
}

struct DashboardView: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var state: AppState
    @ObservedObject private var intel = LocalIntelligence.shared
    var onShowOnboarding: (() -> Void)? = nil
    @State private var smartFilter: HogSmartFilter = .all
    @State private var expandedHogIDs: Set<String>
    @State private var copiedID: String? = nil
    @State private var showCommandSheet = false

    init(
        state: AppState,
        initialExpandedHogIDs: Set<String> = [],
        onShowOnboarding: (() -> Void)? = nil
    ) {
        self.state = state
        self._expandedHogIDs = State(initialValue: initialExpandedHogIDs)
        self.onShowOnboarding = onShowOnboarding
    }

    var body: some View {
        NavigationSplitView {
            List {
                Section("Activity") {
                    sidebarRow(.ai)
                    sidebarRow(.system)
                    sidebarRow(.screenTime)
                }
                Section("Storage") {
                    sidebarRow(.overview)
                    sidebarRow(.hogs)
                    sidebarRow(.reclaim)
                }
                Section {
                    sidebarRow(.settings)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
            .safeAreaInset(edge: .bottom, spacing: 0) { sidebarFooter }
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if state.isDemoMode {
                        DemoModeBanner {
                            state.disableDemoMode()
                        }
                    }

                    if !state.isDemoMode
                        && !state.dismissedPermissionBanner
                        && !state.hasFullDiskAccess
                        && !state.snapshot.permissionWarnings.isEmpty
                        && [.overview, .hogs, .reclaim].contains(state.selectedTab) {
                        PermissionBanner(
                            paths: state.snapshot.permissionWarnings,
                            onOpen: { state.openFullDiskAccessSettings() },
                            onCheck: { state.refreshPermissionStatus(rescanIfGranted: true) },
                            onDismiss: { state.dismissedPermissionBanner = true }
                        )
                    }

                    switch state.selectedTab {
                    case .ai:
                        AIUsagePage()
                    case .system:
                        SystemPage(disk: state.snapshot)
                    case .screenTime:
                        ScreenTimePage {
                            ScreenTimeRecapSection()
                        }
                    case .overview:
                        overviewSection
                    case .hogs:
                        hogsSection
                    case .reclaim:
                        reclaimSection
                    case .settings:
                        settingsSection
                    }
                }
                .padding(24)
                .frame(maxWidth: 1280, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(DPColors.windowCanvas(scheme))
            .navigationTitle(state.selectedTab.rawValue)
            .navigationSubtitle(toolbarSubtitle)
            .toolbar {
                if intel.isFeatureEnabled {
                    ToolbarItem(placement: .automatic) {
                        Button {
                            showCommandSheet = true
                        } label: {
                            Label("Ask or Jump", systemImage: "sparkles")
                        }
                        .keyboardShortcut("k", modifiers: .command)
                        .help("Ask about your Mac or jump anywhere (⌘K)")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        refreshCurrentTab()
                    } label: {
                        if isRefreshing {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Refresh", systemImage: "arrow.clockwise")
                        }
                    }
                    .help("Refresh")
                    .disabled(isRefreshing || state.isDemoMode)
                }
            }
        }
        .sheet(isPresented: $showCommandSheet) {
            LumenCommandSheet(state: state, smartFilter: $smartFilter, isPresented: $showCommandSheet)
        }
        .sheet(item: $state.pendingTerminalCommand) { req in
            TerminalCommandConfirmSheet(
                request: req,
                isDemoMode: state.isDemoMode,
                onCopy: { state.copyToClipboard(req.command) },
                onCancel: { state.pendingTerminalCommand = nil },
                onRun: { state.executeInTerminal(req) }
            )
        }
        .onAppear { SystemMonitor.shared.setMetricsViewerVisible(true) }
        .onDisappear { SystemMonitor.shared.setMetricsViewerVisible(false) }
    }

    /// Sidebar rows draw their own selection (accent tint, like Finder) so it looks the same in
    /// active and inactive windows and in rendered screenshots.
    private func sidebarRow(_ tab: DashboardTab) -> some View {
        let selected = state.selectedTab == tab
        return Button {
            state.selectedTab = tab
        } label: {
            Label {
                Text(tab.rawValue)
                    .foregroundStyle(Color(nsColor: .labelColor))
            } icon: {
                Image(systemName: tab.symbol)
                    .foregroundStyle(selected ? Color.accentColor : Color(nsColor: .secondaryLabelColor))
            }
            .font(.system(size: 13, weight: selected ? .medium : .regular))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 5)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(scheme == .dark ? 0.28 : 0.16) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 1, leading: 8, bottom: 1, trailing: 8))
    }

    private var isRefreshing: Bool {
        switch state.selectedTab {
        case .ai: return AIUsageStore.shared.isScanning
        case .system, .screenTime: return false
        default: return state.isScanning
        }
    }

    private var toolbarSubtitle: String {
        switch state.selectedTab {
        case .ai: return "Claude, Codex, Antigravity and more · last 30 days"
        case .system: return "\(Host.current().localizedName ?? "This Mac")"
        case .screenTime: return "Time in each app, on this Mac"
        case .settings: return "Lumen \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")"
        default:
            return state.isScanning
                ? state.scanStatusText
                : "\(state.snapshot.volumeName) · scanned \(ByteFmt.relativeAge(from: state.snapshot.scannedAt))"
        }
    }

    private func refreshCurrentTab() {
        switch state.selectedTab {
        case .ai: AIUsageStore.shared.refresh()
        case .system, .screenTime, .settings: break
        default: state.triggerDeepScan(force: true)
        }
    }

    private var sidebarFooter: some View {
        let pressureTone = DPColors.pressureTone(for: state.snapshot.usedFraction)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(state.snapshot.volumeName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DPColors.secondaryInk(scheme))
                Spacer()
                Text("\(ByteFmt.format(state.snapshot.freeBytes)) free")
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(DPColors.secondaryInk(scheme))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(DPColors.trackFill(scheme))
                    Capsule()
                        .fill(pressureTone.accent)
                        .frame(width: max(4, geo.size.width * state.snapshot.usedFraction))
                }
            }
            .frame(height: 4)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - Overview

    private var overviewSection: some View {
        let pressureTone = DPColors.pressureTone(for: state.snapshot.usedFraction)

        return VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 14) {
                // APFS Capacity Card (zero-wrap header + clean footer)
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center, spacing: 10) {
                        Text("APFS Capacity")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(DPColors.primaryInk(scheme))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 8)
                        if let d = state.delta {
                            DPBadge(text: d.formatted, tone: d.bytes >= 0 ? .positive : .critical)
                        }
                    }

                    HStack(alignment: .center, spacing: 16) {
                        ZStack {
                            Circle()
                                .stroke(DPColors.trackFill(scheme), lineWidth: 14)
                            Circle()
                                .trim(from: 0, to: state.snapshot.usedFraction)
                                .stroke(
                                    AngularGradient(
                                        colors: [pressureTone.accent.opacity(0.75), pressureTone.accent],
                                        center: .center
                                    ),
                                    style: StrokeStyle(lineWidth: 14, lineCap: .round)
                                )
                                .rotationEffect(.degrees(-90))
                                .animation(.easeOut(duration: 0.6), value: state.snapshot.usedFraction)
                            VStack(spacing: 2) {
                                Text(ByteFmt.format(state.snapshot.freeBytes))
                                    .font(.system(size: 23, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(DPColors.primaryInk(scheme))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                Text("FREE")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(DPColors.tertiaryInk(scheme))
                                    .tracking(1)
                                Text("\(state.snapshot.usedPercent)% used")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(pressureTone.ink(for: scheme))
                            }
                        }
                        .frame(width: 136, height: 136)

                        VStack(alignment: .leading, spacing: 9) {
                            StatRow(label: "Total SSD", value: ByteFmt.format(state.snapshot.totalBytes, decimals: 1))
                            StatRow(label: "Used", value: ByteFmt.format(state.snapshot.usedBytes, decimals: 1))
                            StatRow(label: "Truly Free", value: ByteFmt.format(state.snapshot.freeBytes, decimals: 1), color: pressureTone.ink(for: scheme))
                            StatRow(label: "Purgeable", value: ByteFmt.format(state.snapshot.purgeableBytes, decimals: 1))
                            StatRow(label: "VM Swap", value: ByteFmt.format(state.snapshot.vmSwapBytes, decimals: 1))
                        }
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    }

                    Text("Last deep scan: \(ByteFmt.relativeAge(from: state.snapshot.scannedAt)) · \(String(format: "%.1fs", state.snapshot.scanDurationSeconds))")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DPColors.tertiaryInk(scheme))
                        .lineLimit(1)
                }
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .dpCard(cornerRadius: 15, padding: 18)

                // Free Space Trend Card
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Free Space Trend")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(DPColors.primaryInk(scheme))
                            .lineLimit(1)
                        Spacer()
                        DPBadge(text: "GB free", tone: .neutral, compact: true)
                    }

                    if state.history.count < 2 {
                        VStack(spacing: 8) {
                            Image(systemName: "chart.xyaxis.line")
                                .font(.title)
                                .foregroundStyle(DPColors.tertiaryInk(scheme))
                            Text("Trend builds automatically every 10 min or 50 MB change.")
                                .font(.caption)
                                .foregroundStyle(DPColors.secondaryInk(scheme))
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        Chart(state.history) { pt in
                            AreaMark(
                                x: .value("Time", pt.timestamp),
                                y: .value("Free GB", Double(pt.freeBytes) / 1_000_000_000.0)
                            )
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [pressureTone.accent.opacity(0.32), pressureTone.accent.opacity(0.02)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            LineMark(
                                x: .value("Time", pt.timestamp),
                                y: .value("Free GB", Double(pt.freeBytes) / 1_000_000_000.0)
                            )
                            .foregroundStyle(pressureTone.accent)
                            .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                        }
                        .chartYAxis {
                            AxisMarks(position: .trailing) { value in
                                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75))
                                    .foregroundStyle(DPColors.divider(scheme))
                                AxisValueLabel()
                                    .foregroundStyle(DPColors.tertiaryInk(scheme))
                            }
                        }
                        .chartXAxis {
                            AxisMarks { _ in
                                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                                    .foregroundStyle(DPColors.divider(scheme))
                                AxisValueLabel(format: .dateTime.hour().minute())
                                    .foregroundStyle(DPColors.tertiaryInk(scheme))
                            }
                        }
                        .frame(height: 162)
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .dpCard(cornerRadius: 15, padding: 18)
            }
            .fixedSize(horizontal: false, vertical: true)

            DiskDeltaExplainCard(snapshot: state.snapshot, history: state.history)

            // Category Breakdown
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center) {
                    Text("How Your Space Is Used")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DPColors.primaryInk(scheme))
                    Spacer()
                    Text("Click any card to drill down · Cloud stubs excluded")
                        .font(.caption)
                        .foregroundStyle(DPColors.tertiaryInk(scheme))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }

                SegmentedStorageBar(snapshot: state.snapshot, height: 18)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                    ForEach(state.snapshot.categories) { slice in
                        let pct = state.snapshot.totalBytes > 0
                            ? Int((Double(slice.bytes) / Double(state.snapshot.totalBytes) * 100.0).rounded())
                            : 0
                        Button {
                            state.selectedCategory = slice.kind
                            smartFilter = .all
                            state.selectedTab = .hogs
                        } label: {
                            VStack(alignment: .leading, spacing: 9) {
                                HStack(spacing: 7) {
                                    Image(systemName: slice.kind.symbolName)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(slice.kind.color)
                                    Text(slice.kind.title)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(DPColors.primaryInk(scheme))
                                        .lineLimit(1)
                                    Spacer()
                                    DPBadge(text: "\(pct)%", tone: .neutral, compact: true)
                                }
                                Text(ByteFmt.format(slice.bytes))
                                    .font(.system(size: 24, weight: .semibold))
                                    .foregroundStyle(DPColors.primaryInk(scheme))
                                    .monospacedDigit()
                                if slice.kind == .system, let bdown = state.snapshot.systemBreakdown, !bdown.isEmpty {
                                    let nonZero = bdown.filter { $0.bytes >= 500_000_000 }.count
                                    Text("\(nonZero) OS & VM layers · Click to break down →")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(DPColors.secondaryInk(scheme))
                                        .lineLimit(1)
                                } else if let top = slice.subItems.first {
                                    Text("Top: \(top.pinpointedTitle) (\(ByteFmt.format(top.bytes)))")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(DPColors.secondaryInk(scheme))
                                        .lineLimit(1)
                                } else {
                                    Text("\(slice.fileCount.formatted()) local items")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(DPColors.tertiaryInk(scheme))
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .dpCard(cornerRadius: 13, padding: 14)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Smart Space Hogs (+ Differentiated macOS & VM Breakdown)

    private var hogsSection: some View {
        let baseList: [FolderItem]
        if let sel = state.selectedCategory {
            baseList = state.snapshot.categories.first(where: { $0.kind == sel })?.subItems ?? []
        } else {
            baseList = state.snapshot.topHogs
        }

        let movers = baseList.filter { abs($0.deltaBytes ?? 0) >= 200_000_000 }
            .sorted { abs($0.deltaBytes ?? 0) > abs($1.deltaBytes ?? 0) }

        let filtered: [FolderItem] = baseList.filter { item in
            switch smartFilter {
            case .all:          return true
            case .safeCache:    return item.smartTag == .safeCache
            case .devBloat:     return item.smartTag == .devBloat || item.smartTag == .vmRuntime
            case .offloadMedia: return item.smartTag == .offloadMedia
            case .archives:     return item.smartTag == .archives
            case .cold:         return (item.ageDays ?? 0) >= 30 || item.smartTag == .cold
            case .movers:       return abs(item.deltaBytes ?? 0) >= 100_000_000
            }
        }
        let maxBytes = max(1, filtered.map(\.bytes).max() ?? 1)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.selectedCategory?.title ?? "Pinpointed Space Hogs")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(DPColors.primaryInk(scheme))
                    Text(
                        state.selectedCategory == .system
                            ? "Separates sealed macOS volumes, VM swap, Apple AI assets, VM disks, and protected OS space."
                            : "Drills past generic folders (Documents, Downloads, .cache) straight to real culprits."
                    )
                    .font(.caption)
                    .foregroundStyle(DPColors.secondaryInk(scheme))
                }
                Spacer()
                Picker("Category", selection: $state.selectedCategory) {
                    Text("All Categories").tag(StorageCategoryKind?.none)
                    ForEach(StorageCategoryKind.allCases) { kind in
                        Text(kind.shortTitle).tag(StorageCategoryKind?.some(kind))
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 165)
            }

            // Differentiated macOS & VM Breakdown Panel
            if state.selectedCategory == .system,
               let breakdown = state.snapshot.systemBreakdown,
               !breakdown.isEmpty {
                SystemBreakdownCard(
                    items: breakdown,
                    totalSystemBytes: state.snapshot.categories.first(where: { $0.kind == .system })?.bytes ?? breakdown.reduce(0) { $0 + $1.bytes },
                    purgeableBytes: state.snapshot.purgeableBytes,
                    localSnapshotCount: state.snapshot.localSnapshotCount ?? 0,
                    isPartialScan: state.snapshot.isPartialScan ?? false,
                    hasFullDiskAccess: state.hasFullDiskAccess,
                    onReveal: { state.revealInFinder(path: $0) },
                    onInspectCommand: { title, cmd in
                        state.requestRunInTerminal(title: title, command: cmd)
                    },
                    onOpenFDA: { state.openFullDiskAccessSettings() }
                )
            }

            // Smart Filter Pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(HogSmartFilter.allCases) { f in
                        let isActive = (smartFilter == f)
                        Button {
                            smartFilter = f
                        } label: {
                            Text(f.rawValue)
                                .font(.system(size: 11.5, weight: .semibold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5.5)
                                .foregroundStyle(isActive ? Color.white : DPColors.secondaryInk(scheme))
                                .background(Capsule().fill(isActive ? AdaptiveTone.info.accent : DPColors.cardSurface(scheme)))
                                .overlay(Capsule().strokeBorder(isActive ? AdaptiveTone.info.accent : DPColors.cardBorder(scheme), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Biggest Movers Banner
            if !movers.isEmpty && smartFilter != .movers && state.selectedCategory != .system {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.up.arrow.down.circle.fill")
                        .foregroundStyle(AdaptiveTone.positive.ink(for: scheme))
                        .font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Biggest Movers since last scan")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DPColors.primaryInk(scheme))
                        Text(movers.prefix(3).map { m in
                            let d = m.deltaBytes ?? 0
                            let arrow = d < 0 ? "↘" : "↗"
                            return "\(m.pinpointedTitle) \(arrow) \(ByteFmt.formatDelta(d))"
                        }.joined(separator: "  ·  "))
                        .font(.caption2)
                        .foregroundStyle(DPColors.secondaryInk(scheme))
                        .lineLimit(1)
                    }
                    Spacer()
                    Button("View Movers") {
                        smartFilter = .movers
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AdaptiveTone.positive.badgeFill(for: scheme)))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AdaptiveTone.positive.badgeStroke(for: scheme), lineWidth: 1))
            }

            // Section subheading when SystemBreakdownCard is above
            if state.selectedCategory == .system && !filtered.isEmpty {
                Text("Concrete Folders Inside macOS & VM")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(DPColors.secondaryInk(scheme))
                    .padding(.top, 4)
            }

            // Culprit Cards with Expandable Children + Reveal + Terminal
            VStack(spacing: 9) {
                ForEach(filtered) { item in
                    let isExpanded = expandedHogIDs.contains(item.id)
                    let hasChildren = !(item.topChildren?.isEmpty ?? true)
                    let tagTone = item.smartTag.map(DPColors.tone(for:)) ?? .neutral

                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 12) {
                            Circle()
                                .fill(tagTone.accent)
                                .frame(width: 9, height: 9)
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 6) {
                                    Text(item.pinpointedTitle)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(DPColors.primaryInk(scheme))
                                        .lineLimit(1)
                                    if let tag = item.smartTag {
                                        DPBadge(text: tag.title, tone: DPColors.tone(for: tag), compact: true)
                                    }
                                    if let age = item.ageDays, age >= 30 && item.smartTag != .cold {
                                        DPBadge(text: "\(age)d old", tone: .neutral, compact: true)
                                    }
                                    if let d = item.deltaBytes {
                                        DPBadge(
                                            text: d < 0 ? "↘ \(ByteFmt.format(d))" : "↗ +\(ByteFmt.format(d))",
                                            tone: d < 0 ? .positive : .critical,
                                            compact: true
                                        )
                                    }
                                }
                                HStack(spacing: 6) {
                                    if let sum = item.detailSummary {
                                        Text(sum)
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(DPColors.secondaryInk(scheme))
                                        Text("·")
                                            .font(.caption2)
                                            .foregroundStyle(DPColors.tertiaryInk(scheme))
                                    }
                                    Text(item.displayPath)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(DPColors.tertiaryInk(scheme))
                                        .lineLimit(1)
                                }
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(DPColors.trackFill(scheme))
                                        Capsule()
                                            .fill(tagTone.accent.opacity(0.88))
                                            .frame(width: max(5, geo.size.width * CGFloat(Double(item.bytes) / Double(maxBytes))))
                                    }
                                }
                                .frame(height: 5)
                            }
                            Spacer(minLength: 8)
                            Text(ByteFmt.format(item.bytes))
                                .font(.system(size: 16, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(DPColors.primaryInk(scheme))

                            if hasChildren {
                                Button {
                                    if isExpanded {
                                        expandedHogIDs.remove(item.id)
                                    } else {
                                        expandedHogIDs.insert(item.id)
                                    }
                                } label: {
                                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundStyle(DPColors.secondaryInk(scheme))
                                        .frame(width: 24, height: 24)
                                        .background(RoundedRectangle(cornerRadius: 6).fill(DPColors.cardSurfaceElevated(scheme)))
                                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(DPColors.cardBorder(scheme), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                                .help("Inspect top items inside")
                            }

                            HStack(spacing: 6) {
                                Button {
                                    state.revealInFinder(path: item.path)
                                } label: {
                                    Text("Reveal")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button {
                                    state.openInTerminal(path: item.path)
                                } label: {
                                    Label("Terminal", systemImage: "terminal")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .help("Open folder in Terminal.app")

                                FolderExplainButton(item: item)
                            }
                            .contextMenu {
                                Button {
                                    state.revealInFinder(path: item.path)
                                } label: {
                                    Label("Reveal in Finder", systemImage: "folder")
                                }
                                Button {
                                    state.openInTerminal(path: item.path)
                                } label: {
                                    Label("Open in Terminal", systemImage: "terminal")
                                }
                                Button {
                                    let safe = state.resolveExpandedPath(item.path).replacingOccurrences(of: "'", with: "'\\''")
                                    state.requestRunInTerminal(
                                        title: "Inspect \(item.name)",
                                        command: "du -sh '\(safe)'/* 2>/dev/null | sort -hr | head -n 25",
                                        isDestructive: false
                                    )
                                } label: {
                                    Label("Inspect Largest Children (du)", systemImage: "magnifyingglass")
                                }
                            }
                        }

                        FolderExplanationNote(item: item)

                        if isExpanded, let children = item.topChildren, !children.isEmpty {
                            Divider().overlay(DPColors.divider(scheme))
                            VStack(spacing: 6) {
                                ForEach(children) { ch in
                                    HStack(spacing: 8) {
                                        Image(systemName: ch.isDirectory ? "folder.fill" : "doc.fill")
                                            .font(.caption2)
                                            .foregroundStyle(DPColors.secondaryInk(scheme))
                                        Text(ch.name)
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(DPColors.primaryInk(scheme))
                                            .lineLimit(1)
                                        if let det = ch.detail {
                                            DPBadge(text: det, tone: .neutral, compact: true)
                                        }
                                        Spacer()
                                        Text(ByteFmt.format(ch.bytes))
                                            .font(.system(size: 12, weight: .semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(DPColors.secondaryInk(scheme))
                                        Button("Reveal") {
                                            state.revealInFinder(path: ch.path)
                                        }
                                        .buttonStyle(.borderless)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(AdaptiveTone.info.ink(for: scheme))
                                        Button {
                                            state.openInTerminal(path: ch.path)
                                        } label: {
                                            Image(systemName: "terminal")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(DPColors.secondaryInk(scheme))
                                        }
                                        .buttonStyle(.borderless)
                                        .help("Open in Terminal")
                                    }
                                    .padding(.leading, 18)
                                }
                            }
                            .padding(.top, 2)
                        }
                    }
                    .dpCard(cornerRadius: 13, padding: 13)
                }

                if filtered.isEmpty {
                    Text("No culprits match this filter right now. Try switching to All or clicking Rescan Now.")
                        .foregroundStyle(DPColors.secondaryInk(scheme))
                        .padding(20)
                        .frame(maxWidth: .infinity)
                        .dpCard(cornerRadius: 12, padding: 16)
                }
            }
        }
    }

    // MARK: - Reclaimable Quick Wins

    private var reclaimSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Reclaimable Quick Wins")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(DPColors.primaryInk(scheme))
                    Text("Lumen never auto-deletes files. Inspect in Finder, copy, or review & run in Terminal.app.")
                        .font(.subheadline)
                        .foregroundStyle(DPColors.secondaryInk(scheme))
                }
                Spacer()
                DPBadge(text: "~\(ByteFmt.format(state.snapshot.totalReclaimableBytes)) potential", tone: .warning)
            }

            ReclaimGoalPlannerBar(reclaimables: state.snapshot.reclaimables, freeBytes: state.snapshot.freeBytes)

            ForEach(state.snapshot.reclaimables) { item in
                let isSafe = item.safety == "Safe cache"
                let isPlanned = intel.plannedReclaimIDs.contains(item.id)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 14) {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 8) {
                                Text(item.title)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(DPColors.primaryInk(scheme))
                                DPBadge(text: item.safety, tone: isSafe ? .positive : .warning, compact: true)
                                if isPlanned {
                                    DPBadge(text: "Planned", tone: .info, compact: true)
                                }
                            }
                            Text(item.detail)
                                .font(.caption)
                                .foregroundStyle(DPColors.secondaryInk(scheme))
                            if let cmd = item.cleanupCommand {
                                HStack(spacing: 6) {
                                    Text(cmd)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .textSelection(.enabled)
                                    Spacer(minLength: 4)
                                    Button {
                                        state.copyToClipboard(cmd)
                                        copiedID = item.id
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                            if copiedID == item.id { copiedID = nil }
                                        }
                                    } label: {
                                        Image(systemName: copiedID == item.id ? "checkmark" : "doc.on.doc")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(copiedID == item.id ? Color.green : Color.secondary)
                                            .frame(width: 22, height: 20)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.borderless)
                                    .help(copiedID == item.id ? "Copied" : "Copy command")
                                }
                                .padding(.leading, 8)
                                .padding(.trailing, 2)
                                .padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(DPColors.cardSurfaceElevated(scheme)))
                                .frame(maxWidth: 520, alignment: .leading)
                            }
                        }
                        Spacer()
                        Text(ByteFmt.format(item.bytes))
                            .font(.system(size: 17, weight: .semibold))
                            .monospacedDigit()

                        HStack(spacing: 6) {
                            ReclaimExplainButton(item: item)
                            Button {
                                state.revealInFinder(path: item.path)
                            } label: {
                                Image(systemName: "folder")
                            }
                            .help("Show in Finder")
                            if let cmd = item.cleanupCommand {
                                Button("Clean Up…") {
                                    state.requestRunInTerminal(title: item.title, command: cmd, workingDirectory: item.path)
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                        .controlSize(.regular)
                    }

                    ReclaimExplanationNote(item: item)
                }
                .dpCard(cornerRadius: 14, padding: 16)
            }

            Button {
                state.openStorageSettings()
            } label: {
                Label("Open macOS Storage Settings", systemImage: "gear")
            }
            .buttonStyle(.bordered)
        }
    }

    // MARK: - Widget & Settings

    private var settingsSection: some View {
        SettingsPage(state: state, onShowOnboarding: onShowOnboarding)
    }
}

/// System Settings–style grouped form. One control per row, no explanations unless they change a decision.
private struct SettingsPage: View {
    @ObservedObject var state: AppState
    @ObservedObject var ai = AIUsageStore.shared
    @ObservedObject var screenTime = ScreenTimeTracker.shared
    var onShowOnboarding: (() -> Void)?
    @State private var askedForAccess = false

    var body: some View {
        Form {
            Section("General") {
                Toggle("Open at login", isOn: Binding(get: { state.launchAtLogin }, set: { state.toggleLaunchAtLogin($0) }))
                Picker("Rescan disk", selection: $state.scanIntervalMinutes) {
                    Text("Every 5 minutes").tag(5)
                    Text("Every 15 minutes").tag(15)
                    Text("Every 30 minutes").tag(30)
                    Text("Every hour").tag(60)
                }
            }

            Section {
                LabeledContent {
                    if state.hasFullDiskAccess {
                        Label("Allowed", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else if askedForAccess {
                        Button("Relaunch to Apply") { state.restartApp(reopenDashboard: true) }
                    } else {
                        Button("Allow…") {
                            askedForAccess = true
                            state.openFullDiskAccessSettings()
                        }
                    }
                } label: {
                    Text("Full Disk Access")
                    Text(state.hasFullDiskAccess ? "Every folder is measured." : "Needed for Trash, Mail, Safari and other protected folders.")
                }
            } header: {
                Text("Access")
            }

            Section("AI Usage") {
                LabeledContent {
                    Button("Update") { ai.updatePrices() }
                } label: {
                    Text("Model prices")
                    Text(ai.priceStatus ?? AIPricing.tableDate.map { "Updated \($0.formatted(date: .abbreviated, time: .omitted))" } ?? "Bundled")
                }
            }

            LocalIntelligenceSettingsSection()

            Section("Screen Time") {
                if screenTime.store.ignored.isEmpty {
                    LabeledContent("Ignored apps") {
                        Text("None. Right-click an app in Screen Time to ignore it.").foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(screenTime.store.ignored, id: \.self) { id in
                        LabeledContent {
                            Button("Stop Ignoring") { screenTime.unignore(id) }
                        } label: {
                            HStack(spacing: 8) {
                                AppIconView(bundlePath: nil, bundleID: id, size: 18)
                                Text(screenTime.name(for: id))
                            }
                        }
                    }
                }
            }

            Section("Desktop Widget") {
                LabeledContent("Add to desktop") {
                    Text("Right-click the desktop › Edit Widgets › Lumen")
                        .foregroundStyle(.secondary)
                }
            }

            Section("Advanced") {
                Toggle("Demo data", isOn: Binding(get: { state.isDemoMode }, set: { $0 ? state.enableDemoMode() : state.disableDemoMode() }))
                if let onShowOnboarding {
                    LabeledContent("Welcome screen") {
                        Button("Show…") { onShowOnboarding() }
                    }
                }
            }

            Section {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
                LabeledContent("Website") {
                    Link("uselumen.app", destination: URL(string: "https://uselumen.app")!)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .scrollDisabled(true)
        .frame(maxWidth: 640)
        .padding(.horizontal, -20)
        .padding(.top, -20)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            state.refreshPermissionStatus(rescanIfGranted: true)
        }
    }
}

// MARK: - Differentiated macOS & VM Breakdown Card

private struct SystemBreakdownCard: View {
    @Environment(\.colorScheme) private var scheme
    let items: [SystemBreakdownItem]
    let totalSystemBytes: Int64
    let purgeableBytes: Int64
    let localSnapshotCount: Int
    let isPartialScan: Bool
    let hasFullDiskAccess: Bool
    let onReveal: (String) -> Void
    let onInspectCommand: (String, String) -> Void
    let onOpenFDA: () -> Void

    var body: some View {
        let sumBytes = max(1, items.reduce(Int64(0)) { $0 + max(0, $1.bytes) })

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Where macOS & VM Space Actually Lives")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(DPColors.primaryInk(scheme))
                    Text("Every gigabyte reconciled against your APFS container instead of one opaque System bucket.")
                        .font(.caption)
                        .foregroundStyle(DPColors.secondaryInk(scheme))
                }
                Spacer()
                DPBadge(
                    text: isPartialScan ? "Partial scan" : "APFS reconciled",
                    tone: isPartialScan ? .warning : .positive,
                    compact: true
                )
                DPBadge(text: ByteFmt.format(totalSystemBytes), tone: .neutral)
            }

            // Proportional stacked breakdown bar
            GeometryReader { geo in
                let w = geo.size.width
                HStack(spacing: 1.5) {
                    ForEach(items.filter { $0.bytes > 0 }) { it in
                        let segW = max(3, w * (Double(it.bytes) / Double(sumBytes)))
                        Rectangle()
                            .fill(it.color)
                            .frame(width: segW)
                    }
                    Spacer(minLength: 0)
                }
                .background(DPColors.trackFill(scheme))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .frame(height: 12)

            VStack(spacing: 8) {
                ForEach(items) { it in
                    let pct = totalSystemBytes > 0
                        ? Int((Double(it.bytes) / Double(totalSystemBytes) * 100.0).rounded())
                        : 0

                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(it.color.opacity(scheme == .dark ? 0.22 : 0.14))
                                .frame(width: 30, height: 30)
                            Image(systemName: it.symbolName)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(it.color)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(it.title)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(DPColors.primaryInk(scheme))
                                DPBadge(text: "\(pct)%", tone: .neutral, compact: true)
                            }
                            Text(it.subtitle)
                                .font(.caption)
                                .foregroundStyle(DPColors.secondaryInk(scheme))
                                .lineLimit(2)
                        }
                        Spacer(minLength: 8)
                        Text(ByteFmt.format(it.bytes))
                            .font(.system(size: 15, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(DPColors.primaryInk(scheme))

                        if it.kind == "unattributed" && !hasFullDiskAccess {
                            Button("Grant Access", action: onOpenFDA)
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                        if let cmd = it.inspectCommand {
                            Button {
                                onInspectCommand("Inspect \(it.title)", cmd)
                            } label: {
                                Label("Inspect", systemImage: "terminal")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        } else if let path = it.path {
                            Button("Reveal") {
                                onReveal(path)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DPColors.cardSurfaceElevated(scheme)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(DPColors.cardBorder(scheme), lineWidth: 1))
                }
            }

            // Informational APFS Purgeable + Local Snapshots note (non-additive so math stays honest!)
            HStack(spacing: 10) {
                Image(systemName: "info.circle.fill")
                    .font(.caption)
                    .foregroundStyle(AdaptiveTone.info.ink(for: scheme))
                Text("Also reported by APFS (reclaimable by macOS on demand): **\(ByteFmt.format(purgeableBytes))** purgeable · **\(localSnapshotCount)** local Time Machine snapshot\(localSnapshotCount == 1 ? "" : "s").")
                    .font(.caption)
                    .foregroundStyle(DPColors.secondaryInk(scheme))
                Spacer()
                Button {
                    onInspectCommand("List APFS Local Snapshots", "tmutil listlocalsnapshots / && diskutil apfs listSnapshots /System/Volumes/Data")
                } label: {
                    Label("List Snapshots", systemImage: "terminal")
                }
                .buttonStyle(.borderless)
                .font(.caption.weight(.semibold))
                .foregroundStyle(AdaptiveTone.info.ink(for: scheme))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(AdaptiveTone.info.badgeFill(for: scheme)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(AdaptiveTone.info.badgeStroke(for: scheme), lineWidth: 1))
        }
        .dpCard(cornerRadius: 15, padding: 18)
    }
}

// MARK: - Terminal Confirmation Sheet

private struct TerminalCommandConfirmSheet: View {
    @Environment(\.colorScheme) private var scheme
    let request: TerminalCommandRequest
    let isDemoMode: Bool
    let onCopy: () -> Void
    let onCancel: () -> Void
    let onRun: () -> Void
    @State private var didCopy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "terminal.fill")
                    .font(.title3)
                    .foregroundStyle(request.isDestructive ? AdaptiveTone.warning.ink(for: scheme) : AdaptiveTone.positive.ink(for: scheme))
                VStack(alignment: .leading, spacing: 2) {
                    Text(request.title)
                        .font(.headline)
                        .foregroundStyle(DPColors.primaryInk(scheme))
                    Text("Review command before opening Terminal.app")
                        .font(.caption)
                        .foregroundStyle(DPColors.secondaryInk(scheme))
                }
                Spacer()
                DPBadge(
                    text: request.isDestructive ? "Review before running" : "Read-only inspection",
                    tone: request.isDestructive ? .warning : .positive,
                    compact: true
                )
            }

            Text(request.safetyNote)
                .font(.callout)
                .foregroundStyle(DPColors.secondaryInk(scheme))

            if let wd = request.workingDirectory, !wd.isEmpty {
                HStack(spacing: 6) {
                    Text("Working folder:")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DPColors.tertiaryInk(scheme))
                    Text(wd)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(DPColors.primaryInk(scheme))
                        .lineLimit(1)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                Text(request.command)
                    .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(DPColors.primaryInk(scheme))
                    .textSelection(.enabled)
                    .padding(12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DPColors.cardSurfaceElevated(scheme)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(DPColors.borderStrong(scheme), lineWidth: 1))

            HStack(spacing: 10) {
                Button(didCopy ? "Copied!" : "Copy Command") {
                    onCopy()
                    didCopy = true
                }
                .buttonStyle(.bordered)

                Spacer()

                Button("Cancel", action: onCancel)
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.cancelAction)

                Button(isDemoMode ? "Copy Only (Demo Mode)" : "Open & Run in Terminal.app", action: onRun)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 540)
        .background(DPColors.popoverBackground(scheme))
    }
}

// MARK: - Supporting Components

private struct StatRow: View {
    @Environment(\.colorScheme) private var scheme
    let label: String
    let value: String
    var color: Color? = nil

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(DPColors.secondaryInk(scheme))
                .frame(width: 68, alignment: .leading)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 13.5, weight: .bold))
                .foregroundStyle(color ?? DPColors.primaryInk(scheme))
                .monospacedDigit()
                .lineLimit(1)
        }
    }
}

private struct StepRow: View {
    @Environment(\.colorScheme) private var scheme
    let number: String
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Text(number)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(AdaptiveTone.info.accent))
            Text(text)
                .font(.callout)
                .foregroundStyle(DPColors.primaryInk(scheme))
        }
    }
}

private struct DemoModeBanner: View {
    @Environment(\.colorScheme) private var scheme
    let onExitDemo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles.tv.fill")
                .foregroundStyle(AdaptiveTone.violet.ink(for: scheme))
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text("Demo Mode — Showing Synthetic 1 TB Developer Mac Data")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AdaptiveTone.violet.ink(for: scheme))
                Text("No files on your Mac are being read. Exit Demo Mode anytime to scan your real SSD offline.")
                    .font(.caption)
                    .foregroundStyle(DPColors.secondaryInk(scheme))
            }
            Spacer()
            Button("Scan My Mac", action: onExitDemo)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AdaptiveTone.violet.badgeFill(for: scheme)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AdaptiveTone.violet.badgeStroke(for: scheme), lineWidth: 1))
    }
}

private struct PermissionBanner: View {
    @Environment(\.colorScheme) private var scheme
    let paths: [String]
    let onOpen: () -> Void
    let onCheck: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield")
                .foregroundStyle(AdaptiveTone.warning.ink(for: scheme))
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text("Some folders need permission to scan")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AdaptiveTone.warning.ink(for: scheme))
                Text("Protected: \(paths.prefix(3).joined(separator: ", "))")
                    .font(.caption)
                    .foregroundStyle(DPColors.secondaryInk(scheme))
                    .lineLimit(1)
            }
            Spacer()
            Button("Check Again", action: onCheck)
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button("Grant Access", action: onOpen)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DPColors.secondaryInk(scheme))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help("Dismiss banner")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AdaptiveTone.warning.badgeFill(for: scheme)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AdaptiveTone.warning.badgeStroke(for: scheme), lineWidth: 1))
    }
}
