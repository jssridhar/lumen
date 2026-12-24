import SwiftUI
import AppKit
import Charts

// MARK: - Store

@MainActor
final class AIUsageStore: ObservableObject {
    static let shared = AIUsageStore()

    @Published private(set) var summary: AIUsageSummary?
    @Published private(set) var isScanning = false
    @Published private(set) var statusText = "Not scanned yet"
    @Published var syncFolderPath: String? {
        didSet {
            UserDefaults.standard.set(syncFolderPath, forKey: "aiSyncFolderPath")
            refresh()
        }
    }

    private var timer: Timer?

    private init() {
        syncFolderPath = UserDefaults.standard.string(forKey: "aiSyncFolderPath")
    }

    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        guard !isScanning else { return }
        isScanning = true
        if summary == nil { statusText = "Indexing AI logs (first run can take a minute)…" }
        let folder = syncFolderPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
        Task.detached(priority: .utility) {
            let result = AIUsageScanner.run(syncFolder: folder) { text in
                Task { @MainActor in AIUsageStore.shared.statusText = text }
            }
            await MainActor.run {
                let store = AIUsageStore.shared
                store.summary = result
                store.isScanning = false
                store.statusText = "Updated \(ByteFmt.relativeAge(from: result.generatedAt)) · \(result.filesIndexed) log files · \(String(format: "%.1fs", result.scanSeconds))"
            }
        }
    }

    @Published private(set) var priceStatus: String?

    func updatePrices() {
        priceStatus = "Downloading prices…"
        Task {
            do {
                let n = try await AIPricing.update()
                priceStatus = "Updated \(n) model prices"
                refresh()
            } catch {
                priceStatus = "Couldn't update prices: \(error.localizedDescription)"
            }
        }
    }

    /// A Google Drive or iCloud Drive folder that already syncs between Macs.
    var suggestedSyncFolder: URL? {
        let fm = FileManager.default
        let cloud = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/CloudStorage")
        let entries = ((try? fm.contentsOfDirectory(atPath: cloud.path)) ?? []).sorted()
        if let drive = entries.first(where: { $0.hasPrefix("GoogleDrive-") }) {
            let myDrive = cloud.appendingPathComponent(drive).appendingPathComponent("My Drive")
            if fm.fileExists(atPath: myDrive.path) { return myDrive.appendingPathComponent("DiskPulse Sync") }
        }
        let iCloud = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        if fm.fileExists(atPath: iCloud.path) { return iCloud.appendingPathComponent("DiskPulse Sync") }
        return nil
    }

    func chooseSyncFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Use Folder"
        panel.message = "Pick a folder that syncs between your Macs (Google Drive, iCloud Drive, Dropbox)."
        if let suggested = suggestedSyncFolder {
            panel.directoryURL = suggested.deletingLastPathComponent()
        }
        if panel.runModal() == .OK, let url = panel.url {
            syncFolderPath = url.path
        }
    }
}

// MARK: - Formatting

enum NetFmt {
    /// Bytes per second as MB/s, KB/s (decimal, like Activity Monitor).
    static func rate(_ bps: Double) -> String {
        if bps >= 1_000_000 { return String(format: bps >= 100_000_000 ? "%.0f MB/s" : "%.1f MB/s", bps / 1_000_000) }
        if bps >= 1_000 { return String(format: "%.0f KB/s", bps / 1_000) }
        return String(format: "%.0f B/s", bps)
    }

    static func mbps(_ bps: Double) -> String { String(format: "%.1f Mbps", bps * 8 / 1_000_000) }
}

enum AICostFmt {
    static func usd(_ v: Double) -> String {
        if v >= 10_000 { return String(format: "$%.1fK", v / 1000) }
        if v >= 100 { return String(format: "$%.0f", v) }
        if v >= 0.995 { return String(format: "$%.2f", v) }
        if v > 0 { return String(format: "$%.2f", max(0.01, v)) }
        return "$0"
    }
}

enum TokFmt {
    static func compact(_ n: Int64) -> String {
        let v = Double(n)
        if v >= 1e9 { return String(format: v >= 1e11 ? "%.0fB" : "%.1fB", v / 1e9) }
        if v >= 1e6 { return String(format: v >= 1e8 ? "%.0fM" : "%.1fM", v / 1e6) }
        if v >= 1e3 { return String(format: v >= 1e5 ? "%.0fK" : "%.1fK", v / 1e3) }
        return "\(n)"
    }

    static func rate(_ r: Double?) -> String {
        guard let r else { return "–" }
        return r >= 100 ? String(format: "%.0f tok/s", r) : String(format: "%.1f tok/s", r)
    }

    static func percent(_ v: Double) -> String { String(format: "%.0f%%", v) }

    static func resets(_ date: Date?) -> String? {
        guard let date else { return nil }
        let secs = Int(date.timeIntervalSinceNow)
        guard secs > 0 else { return "window reset since this reading" }
        if secs < 3600 { return "resets in \(secs / 60)m" }
        if secs < 86_400 { return "resets in \(secs / 3600)h \((secs % 3600) / 60)m" }
        return "resets in \(secs / 86_400)d \((secs % 86_400) / 3600)h"
    }

    static func windowName(_ minutes: Int) -> String {
        switch minutes {
        case 300:   return "5h"
        case 10080: return "Weekly"
        case 0:     return "Limit"
        default:    return minutes % 1440 == 0 ? "\(minutes / 1440)d" : "\(minutes / 60)h"
        }
    }
}

// MARK: - Small building blocks

private struct SectionLabel: View {
    @Environment(\.colorScheme) private var scheme
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .bold))
            .tracking(0.6)
            .foregroundStyle(DPColors.tertiaryInk(scheme))
    }
}

private struct MiniBar: View {
    @Environment(\.colorScheme) private var scheme
    let fraction: Double
    let tone: AdaptiveTone
    var height: CGFloat = 6
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(DPColors.trackFill(scheme))
                Capsule().fill(tone.accent).frame(width: max(height, geo.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: height)
    }
}

private struct Sparkline: View {
    let values: [Double]
    let tone: AdaptiveTone
    var maxValue: Double = 100
    var body: some View {
        Chart {
            ForEach(Array(values.enumerated()), id: \.offset) { idx, v in
                AreaMark(x: .value("t", idx), y: .value("v", v))
                    .foregroundStyle(tone.accent.opacity(0.18))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("t", idx), y: .value("v", v))
                    .foregroundStyle(tone.accent)
                    .lineStyle(StrokeStyle(lineWidth: 1.6))
                    .interpolationMethod(.monotone)
            }
        }
        .chartYScale(domain: 0...maxValue)
        .chartXScale(domain: 0...max(1, SystemMonitor.historyLength - 1))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
    }
}

private func limitTone(_ pct: Double) -> AdaptiveTone {
    pct >= 90 ? .critical : (pct >= 70 ? .warning : .positive)
}

private func cpuTone(_ pct: Double) -> AdaptiveTone {
    pct >= 85 ? .critical : (pct >= 60 ? .warning : .positive)
}

// MARK: - Menu bar section

struct AIPopoverSection: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var ai = AIUsageStore.shared
    @ObservedObject var sys = SystemMonitor.shared
    let onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "network")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AdaptiveTone.info.accent)
                HStack(spacing: 3) {
                    Image(systemName: "arrow.down").font(.system(size: 9, weight: .bold))
                    Text(NetFmt.rate(sys.netDownBytesPerSec))
                }
                .foregroundStyle(AdaptiveTone.info.ink(for: scheme))
                HStack(spacing: 3) {
                    Image(systemName: "arrow.up").font(.system(size: 9, weight: .bold))
                    Text(NetFmt.rate(sys.netUpBytesPerSec))
                }
                .foregroundStyle(AdaptiveTone.violet.ink(for: scheme))
                Spacer(minLength: 4)
                if let iface = sys.netInterface {
                    Text([iface, sys.netAddress].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(DPColors.tertiaryInk(scheme))
                        .lineLimit(1)
                }
            }
            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DPColors.cardSurfaceElevated(scheme)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DPColors.cardBorder(scheme), lineWidth: 1))

            HStack {
                SectionLabel(text: "AI today")
                Spacer()
                if ai.isScanning { ProgressView().controlSize(.mini) }
                if let s = ai.summary {
                    Text("\(AICostFmt.usd(s.allToday.cost)) · \(TokFmt.compact(s.allToday.total)) tokens")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(DPColors.tertiaryInk(scheme))
                }
            }
            .padding(.top, 2)

            if let s = ai.summary {
                ForEach(s.providers.filter(\.hasData)) { p in
                    Button(action: onOpen) { row(p) }.buttonStyle(.plain)
                }
            } else {
                Text(ai.statusText)
                    .font(.caption)
                    .foregroundStyle(DPColors.secondaryInk(scheme))
            }
        }
    }

    private func gauge(title: String, value: String, fraction: Double, tone: AdaptiveTone) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(DPColors.secondaryInk(scheme))
                Spacer(minLength: 2)
                Text(value)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(DPColors.primaryInk(scheme))
                    .lineLimit(1)
            }
            MiniBar(fraction: fraction, tone: tone, height: 5)
        }
        .frame(maxWidth: .infinity)
    }

    private func row(_ p: AIProviderSummary) -> some View {
        HStack(spacing: 8) {
            Image(systemName: p.provider.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(p.provider.tone.accent)
                .frame(width: 16)
            Text(p.provider.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DPColors.primaryInk(scheme))
            Text("\(AICostFmt.usd(p.today.cost)) · \(TokFmt.compact(p.today.total))")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(DPColors.secondaryInk(scheme))
                .lineLimit(1)
            Spacer(minLength: 4)
            if let r = p.last24h.tokensPerSecond {
                DPBadge(text: TokFmt.rate(r), tone: .neutral, compact: true)
            }
            if let w = p.limits?.primary {
                DPBadge(text: "\(TokFmt.windowName(w.windowMinutes)) \(TokFmt.percent(w.usedPercent))", tone: limitTone(w.usedPercent), compact: true)
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DPColors.cardSurfaceElevated(scheme)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DPColors.cardBorder(scheme), lineWidth: 1))
        .contentShape(Rectangle())
    }
}

// MARK: - Dashboard tab

struct AISystemDashboardSection: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var ai = AIUsageStore.shared
    @ObservedObject var sys = SystemMonitor.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            header
            systemRow
            appsRow
            if let s = ai.summary {
                totalsStrip(s)
                providerCards(s)
                chartsRow(s)
                modelSpeedTable(s)
                HStack(alignment: .top, spacing: 14) {
                    projectsCard(s)
                    sourcesCard(s)
                }
                methodNote
            } else {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(ai.statusText).foregroundStyle(DPColors.secondaryInk(scheme))
                }
                .dpCard()
            }
        }
        .onAppear { sys.setProcessViewerVisible(true) }
        .onDisappear { sys.setProcessViewerVisible(false) }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text("AI & System")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(DPColors.primaryInk(scheme))
                Text(ai.statusText)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(DPColors.tertiaryInk(scheme))
                    .lineLimit(1)
            }
            Spacer()
            Button {
                ai.refresh()
            } label: {
                HStack(spacing: 6) {
                    if ai.isScanning { ProgressView().controlSize(.mini) } else { Image(systemName: "arrow.clockwise") }
                    Text(ai.isScanning ? "Indexing…" : "Refresh")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(ai.isScanning)
        }
    }

    // MARK: System

    private var systemRow: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionLabel(text: "CPU")
                    Spacer()
                    Text("\(sys.coreCount) cores")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(DPColors.tertiaryInk(scheme))
                }
                Text(TokFmt.percent(sys.cpuPercent))
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(cpuTone(sys.cpuPercent).ink(for: scheme))
                Sparkline(values: sys.cpuHistory, tone: cpuTone(sys.cpuPercent))
                    .frame(height: 44)
                Text(String(format: "Load %.2f · %.2f · %.2f", sys.loadAverage.0, sys.loadAverage.1, sys.loadAverage.2))
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(DPColors.secondaryInk(scheme))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .dpCard()

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionLabel(text: "Memory")
                    Spacer()
                    DPBadge(text: "Pressure: \(sys.pressure.label)", tone: sys.pressure.tone, compact: true)
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(ByteFmt.format(sys.memoryUsedBytes))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DPColors.primaryInk(scheme))
                    Text("of \(ByteFmt.format(sys.memoryTotalBytes, decimals: 0))")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DPColors.secondaryInk(scheme))
                }
                Sparkline(values: sys.memoryHistory, tone: sys.pressure.tone)
                    .frame(height: 44)
                HStack(spacing: 12) {
                    memStat("App", sys.appMemoryBytes)
                    memStat("Wired", sys.wiredBytes)
                    memStat("Compressed", sys.compressedBytes)
                    memStat("Cached", sys.cachedFilesBytes)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .dpCard()

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionLabel(text: "Network")
                    Spacer()
                    if let iface = sys.netInterface {
                        Text([iface, sys.netAddress].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(DPColors.tertiaryInk(scheme))
                            .lineLimit(1)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("↓ \(NetFmt.rate(sys.netDownBytesPerSec))")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundStyle(AdaptiveTone.info.ink(for: scheme))
                        Text(NetFmt.mbps(sys.netDownBytesPerSec))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(DPColors.tertiaryInk(scheme))
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text("↑ \(NetFmt.rate(sys.netUpBytesPerSec))")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundStyle(AdaptiveTone.violet.ink(for: scheme))
                        Text(NetFmt.mbps(sys.netUpBytesPerSec))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(DPColors.tertiaryInk(scheme))
                    }
                }
                .monospacedDigit()
                let peak = max(1, (sys.netDownHistory + sys.netUpHistory).max() ?? 1)
                ZStack {
                    Sparkline(values: sys.netDownHistory, tone: .info, maxValue: peak)
                    Sparkline(values: sys.netUpHistory, tone: .violet, maxValue: peak)
                }
                .frame(height: 44)
                Text("Since boot: ↓ \(ByteFmt.format(Int64(sys.netReceivedSinceBoot))) · ↑ \(ByteFmt.format(Int64(sys.netSentSinceBoot)))")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(DPColors.secondaryInk(scheme))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .dpCard()

            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Swap & uptime")
                Text(ByteFmt.format(sys.swapUsedBytes))
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(sys.swapUsedBytes > 4_000_000_000 ? AdaptiveTone.warning.ink(for: scheme) : DPColors.primaryInk(scheme))
                MiniBar(fraction: sys.swapTotalBytes > 0 ? Double(sys.swapUsedBytes) / Double(sys.swapTotalBytes) : 0,
                        tone: sys.swapUsedBytes > 4_000_000_000 ? .warning : .neutral)
                Text("of \(ByteFmt.format(sys.swapTotalBytes)) swap file")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DPColors.secondaryInk(scheme))
                Text("Up \(uptimeText(sys.uptime))")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DPColors.secondaryInk(scheme))
            }
            .frame(width: 170, alignment: .leading)
            .dpCard()
        }
    }

    private func memStat(_ label: String, _ bytes: Int64) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(DPColors.tertiaryInk(scheme))
            Text(ByteFmt.formatCompact(bytes))
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(DPColors.primaryInk(scheme))
        }
    }

    private func uptimeText(_ t: TimeInterval) -> String {
        let s = Int(t)
        let d = s / 86_400, h = (s % 86_400) / 3600, m = (s % 3600) / 60
        return d > 0 ? "\(d)d \(h)h" : "\(h)h \(m)m"
    }

    // MARK: Apps

    private var appsRow: some View {
        HStack(alignment: .top, spacing: 14) {
            appList(title: "AI apps right now", apps: sys.aiApps, empty: "No Claude, Codex or Antigravity processes running.")
            appList(title: "Top apps by memory", apps: Array(sys.topApps.prefix(8)), empty: "Sampling…")
        }
    }

    private func appList(title: String, apps: [AppResourceSample], empty: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionLabel(text: title)
                Spacer()
                Text("CPU · RAM")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(DPColors.tertiaryInk(scheme))
            }
            if apps.isEmpty {
                Text(empty)
                    .font(.caption)
                    .foregroundStyle(DPColors.secondaryInk(scheme))
            }
            ForEach(apps) { app in
                HStack(spacing: 8) {
                    Circle()
                        .fill(app.aiProvider?.tone.accent ?? DPColors.borderStrong(scheme))
                        .frame(width: 7, height: 7)
                    Text(app.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DPColors.primaryInk(scheme))
                        .lineLimit(1)
                    if app.processCount > 1 {
                        Text("\(app.processCount) procs")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(DPColors.tertiaryInk(scheme))
                    }
                    Spacer(minLength: 6)
                    Text(String(format: "%.0f%%", app.cpuPercent))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(cpuTone(app.cpuPercent / Double(max(1, sys.coreCount))).ink(for: scheme))
                        .frame(width: 44, alignment: .trailing)
                    Text(ByteFmt.format(app.memoryBytes))
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DPColors.primaryInk(scheme))
                        .frame(width: 70, alignment: .trailing)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dpCard()
    }

    // MARK: Totals

    private func totalsStrip(_ s: AIUsageSummary) -> some View {
        func sum(_ key: KeyPath<AIProviderSummary, AITokenTotals>) -> AITokenTotals {
            s.providers.reduce(into: AITokenTotals()) { acc, p in
                let t = p[keyPath: key]
                acc.input += t.input; acc.cacheRead += t.cacheRead; acc.cacheWrite += t.cacheWrite; acc.output += t.output
                acc.calls += t.calls; acc.cost += t.cost; acc.credits += t.credits; acc.unpricedTokens += t.unpricedTokens
            }
        }
        let periods: [(String, AITokenTotals)] = [("Today", sum(\.today)), ("Last 7 days", sum(\.week)), ("Last 30 days", sum(\.month))]
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(periods, id: \.0) { label, t in
                    VStack(alignment: .leading, spacing: 3) {
                        SectionLabel(text: label)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(AICostFmt.usd(t.cost))
                                .font(.system(size: 24, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(DPColors.primaryInk(scheme))
                            Text("\(TokFmt.compact(t.total)) tokens")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(DPColors.secondaryInk(scheme))
                        }
                        if t.unpricedTokens > 0 {
                            Text("+ \(TokFmt.compact(t.unpricedTokens)) tokens with no public price")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(DPColors.tertiaryInk(scheme))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            HStack(spacing: 8) {
                Text("Estimated at API list prices (LiteLLM table\(AIPricing.tableDate.map { ", \($0.formatted(date: .abbreviated, time: .omitted))" } ?? "")). Subscriptions cost less; this is what the same tokens would cost pay-as-you-go. Kiro credits valued at $\(String(format: "%.2f", AIUsageScanner.kiroUSDPerCredit)) each.")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(DPColors.tertiaryInk(scheme))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if let status = ai.priceStatus {
                    Text(status)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(DPColors.secondaryInk(scheme))
                }
                Button("Update Prices") { ai.updatePrices() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .dpCard()
    }

    // MARK: Providers

    private func providerCards(_ s: AIUsageSummary) -> some View {
        let active = s.providers.filter(\.hasData)
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
            ForEach(active) { p in
                ProviderCard(p: p)
            }
        }
    }

    // MARK: Charts

    private func chartsRow(_ s: AIUsageSummary) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Estimated cost per day · last 14 days")
                Chart(s.daily) { pt in
                    BarMark(x: .value("Day", pt.day, unit: .day), y: .value("USD", pt.cost))
                        .foregroundStyle(by: .value("Tool", pt.provider.title))
                }
                .chartForegroundStyleScale(domain: AIProvider.allCases.map(\.title), range: AIProvider.allCases.map(\.tone.accent))
                .chartYAxis {
                    AxisMarks { v in
                        AxisGridLine()
                        AxisValueLabel { if let n = v.as(Double.self) { Text(AICostFmt.usd(n)) } }
                    }
                }
                .frame(height: 180)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .dpCard()

            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Output tok/s by hour · last 24h")
                Chart(s.hourly.filter { $0.tokensPerSecond != nil }) { pt in
                    LineMark(x: .value("Hour", pt.hour, unit: .hour), y: .value("tok/s", pt.tokensPerSecond ?? 0))
                        .foregroundStyle(by: .value("Tool", pt.provider.title))
                        .symbol(.circle)
                        .interpolationMethod(.monotone)
                }
                .chartForegroundStyleScale(domain: AIProvider.allCases.map(\.title), range: AIProvider.allCases.map(\.tone.accent))
                .chartXScale(domain: (s.hourly.first?.hour ?? Date())...(Date()))
                .frame(height: 180)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .dpCard()
        }
    }

    // MARK: Model speed

    private func modelSpeedTable(_ s: AIUsageSummary) -> some View {
        let rows: [(AIProvider, AIModelStat)] = s.providers
            .flatMap { p in p.models.map { (p.provider, $0) } }
            .sorted { $0.1.totals.total > $1.1.totals.total }
        return VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Models · last 7 days")
            HStack {
                Text("Model").frame(maxWidth: .infinity, alignment: .leading)
                Text("Calls").frame(width: 60, alignment: .trailing)
                Text("Input").frame(width: 70, alignment: .trailing)
                Text("Cache read").frame(width: 80, alignment: .trailing)
                Text("Output").frame(width: 70, alignment: .trailing)
                Text("Cost").frame(width: 70, alignment: .trailing)
                Text("Avg speed").frame(width: 90, alignment: .trailing)
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(DPColors.tertiaryInk(scheme))
            ForEach(rows.prefix(12), id: \.1.id) { prov, m in
                HStack {
                    HStack(spacing: 6) {
                        Circle().fill(prov.tone.accent).frame(width: 7, height: 7)
                        Text(m.model)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DPColors.primaryInk(scheme))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Group {
                        Text("\(m.totals.calls)").frame(width: 60, alignment: .trailing)
                        Text(TokFmt.compact(m.totals.input + m.totals.cacheWrite)).frame(width: 70, alignment: .trailing)
                        Text(TokFmt.compact(m.totals.cacheRead)).frame(width: 80, alignment: .trailing)
                        Text(TokFmt.compact(m.totals.output)).frame(width: 70, alignment: .trailing)
                        Text(m.totals.unpricedTokens > 0 && m.totals.cost == 0 ? "–" : AICostFmt.usd(m.totals.cost)).frame(width: 70, alignment: .trailing)
                        Text(TokFmt.rate(m.totals.tokensPerSecond)).frame(width: 90, alignment: .trailing)
                    }
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(DPColors.secondaryInk(scheme))
                }
            }
            if rows.isEmpty {
                Text("No model calls in the last 7 days.").font(.caption).foregroundStyle(DPColors.secondaryInk(scheme))
            }
        }
        .dpCard()
    }

    // MARK: Projects & sources

    private func projectsCard(_ s: AIUsageSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Projects · last 7 days")
            let maxTotal = Double(s.projects.first?.totals.total ?? 1)
            ForEach(s.projects.prefix(10)) { pr in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Circle().fill(pr.provider.tone.accent).frame(width: 7, height: 7)
                        Text(pr.name)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DPColors.primaryInk(scheme))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(ByteFmt.relativeAge(from: pr.lastActive))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(DPColors.tertiaryInk(scheme))
                        Text(TokFmt.compact(pr.totals.total))
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(DPColors.primaryInk(scheme))
                            .frame(width: 56, alignment: .trailing)
                    }
                    MiniBar(fraction: Double(pr.totals.total) / max(1, maxTotal), tone: pr.provider.tone, height: 4)
                }
            }
            if s.projects.isEmpty {
                Text("No project activity this week.").font(.caption).foregroundStyle(DPColors.secondaryInk(scheme))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dpCard()
    }

    private func sourcesCard(_ s: AIUsageSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Macs & log sources")
            HStack {
                Text("Source").frame(maxWidth: .infinity, alignment: .leading)
                Text("Today").frame(width: 60, alignment: .trailing)
                Text("7 days").frame(width: 60, alignment: .trailing)
                Text("7d cost").frame(width: 64, alignment: .trailing)
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(DPColors.tertiaryInk(scheme))
            ForEach(s.sources.filter { $0.week.calls > 0 }) { src in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Circle().fill(src.provider.tone.accent).frame(width: 7, height: 7)
                            Text(src.source)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DPColors.primaryInk(scheme))
                                .lineLimit(1)
                        }
                        Text(src.isLocal ? "\(src.host) (this Mac)" : src.host)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(DPColors.tertiaryInk(scheme))
                            .padding(.leading, 13)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(TokFmt.compact(src.today.total)).frame(width: 60, alignment: .trailing)
                    Text(TokFmt.compact(src.week.total)).frame(width: 60, alignment: .trailing)
                    Text(AICostFmt.usd(src.week.cost)).frame(width: 64, alignment: .trailing)
                }
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(DPColors.secondaryInk(scheme))
            }

            Divider().overlay(DPColors.divider(scheme))

            VStack(alignment: .leading, spacing: 6) {
                Text("Sync with other Macs")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DPColors.primaryInk(scheme))
                if let path = ai.syncFolderPath {
                    Text(path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~"))
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(DPColors.secondaryInk(scheme))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let status = s.syncStatus {
                        Text(status)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(DPColors.tertiaryInk(scheme))
                    }
                } else {
                    Text("Install DiskPulse on each Mac and point them at the same synced folder. Each Mac shares hourly token totals only, no prompts or code.")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(DPColors.secondaryInk(scheme))
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    if ai.syncFolderPath == nil, let suggested = ai.suggestedSyncFolder {
                        Button("Use \(suggested.deletingLastPathComponent().lastPathComponent)") {
                            ai.syncFolderPath = suggested.path
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    Button(ai.syncFolderPath == nil ? "Choose Folder…" : "Change…") { ai.chooseSyncFolder() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    if ai.syncFolderPath != nil {
                        Button("Turn Off") { ai.syncFolderPath = nil }
                            .buttonStyle(.borderless)
                            .controlSize(.small)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dpCard()
    }

    private var methodNote: some View {
        Text("Read locally from ~/.claude*/projects, Claude Cowork sessions, ~/.codex/sessions, Antigravity's conversation databases, Kiro CLI sessions and OpenCode's database. Last 30 days. Speed is output tokens divided by the time from the request (prompt or tool result) to the last streamed chunk, so it includes time to first token. Claude Desktop chat, ChatGPT, Cursor, Devin/Windsurf and Kiro IDE chats don't keep token counts on disk, so they can't be counted.")
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(DPColors.tertiaryInk(scheme))
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ProviderCard: View {
    @Environment(\.colorScheme) private var scheme
    let p: AIProviderSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: p.provider.symbol)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(p.provider.tone.accent)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(p.provider.tone.badgeFill(for: scheme)))
                VStack(alignment: .leading, spacing: 0) {
                    Text(p.provider.title)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(DPColors.primaryInk(scheme))
                    Text(p.lastActive.map { "Active \(ByteFmt.relativeAge(from: $0))" } ?? p.provider.subtitle)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(DPColors.tertiaryInk(scheme))
                        .lineLimit(1)
                }
                Spacer()
            }

            if !p.hasData {
                Text("No logs found in the last 30 days.")
                    .font(.caption)
                    .foregroundStyle(DPColors.secondaryInk(scheme))
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(TokFmt.compact(p.today.total))
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DPColors.primaryInk(scheme))
                    Text("tokens today")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DPColors.secondaryInk(scheme))
                    Spacer()
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(AICostFmt.usd(p.today.cost))
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(AdaptiveTone.warning.ink(for: scheme))
                        Text(p.today.credits > 0 ? String(format: "%.1f credits", p.today.credits) : "est. today")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(DPColors.tertiaryInk(scheme))
                    }
                }

                HStack(spacing: 10) {
                    stat("Output", TokFmt.compact(p.today.output))
                    stat("Fresh in", TokFmt.compact(p.today.input + p.today.cacheWrite))
                    stat("Cached", TokFmt.compact(p.today.cacheRead))
                    stat("Calls", "\(p.today.calls)")
                }

                VStack(alignment: .leading, spacing: 4) {
                    SpeedRow(label: "Last call", value: p.lastCallTokensPerSecond)
                    SpeedRow(label: "24h avg", value: p.last24h.tokensPerSecond)
                    SpeedRow(label: "7d avg", value: p.week.tokensPerSecond)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(DPColors.cardSurfaceElevated(scheme)))

                if let limits = p.limits {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array([limits.primary, limits.secondary].compactMap { $0 }.enumerated()), id: \.offset) { _, w in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text("\(TokFmt.windowName(w.windowMinutes)) limit")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(DPColors.secondaryInk(scheme))
                                    Spacer()
                                    if let r = TokFmt.resets(w.resetsAt) {
                                        Text(r)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(DPColors.tertiaryInk(scheme))
                                    }
                                    Text(TokFmt.percent(w.usedPercent))
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .foregroundStyle(limitTone(w.usedPercent).ink(for: scheme))
                                }
                                MiniBar(fraction: w.usedPercent / 100, tone: limitTone(w.usedPercent), height: 5)
                            }
                        }
                        Text("\(limits.plan.map { "\($0.capitalized) plan · " } ?? "")from \(limits.source), \(ByteFmt.relativeAge(from: limits.capturedAt))")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(DPColors.tertiaryInk(scheme))
                    }
                }

                Divider().overlay(DPColors.divider(scheme))

                HStack(spacing: 10) {
                    stat("7 days", "\(TokFmt.compact(p.week.total)) · \(AICostFmt.usd(p.week.cost))")
                    stat("30 days", "\(TokFmt.compact(p.month.total)) · \(AICostFmt.usd(p.month.cost))")
                    stat("Sessions", "\(p.sessionsToday)")
                }
                if p.month.unpricedTokens > 0 {
                    Text("\(TokFmt.compact(p.month.unpricedTokens)) tokens in 30 days are on models with no public price.")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(DPColors.tertiaryInk(scheme))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .dpCard()
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(DPColors.tertiaryInk(scheme))
                .lineLimit(1)
            Text(value)
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(DPColors.primaryInk(scheme))
                .lineLimit(1)
        }
    }
}

private struct SpeedRow: View {
    @Environment(\.colorScheme) private var scheme
    let label: String
    let value: Double?

    var body: some View {
        HStack {
            Image(systemName: "speedometer")
                .font(.system(size: 10))
                .foregroundStyle(DPColors.tertiaryInk(scheme))
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DPColors.secondaryInk(scheme))
            Spacer()
            Text(TokFmt.rate(value))
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(DPColors.primaryInk(scheme))
        }
    }
}
