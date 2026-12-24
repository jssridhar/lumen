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
    private var isPreview = false

    private init() {
        // Initialise the wrapper directly so didSet (which starts a scan) doesn't run during init.
        _syncFolderPath = Published(initialValue: UserDefaults.standard.string(forKey: "aiSyncFolderPath"))
    }

    /// Screenshot renderer only: show a fixed summary without scanning.
    func injectPreview(_ s: AIUsageSummary) {
        isPreview = true
        timer?.invalidate()
        timer = Timer(timeInterval: .infinity, repeats: false) { _ in }
        summary = s
        statusText = "Updated just now"
    }

    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        guard !isScanning, !isPreview else { return }
        isScanning = true
        if summary == nil { statusText = "Indexing AI logs (first run can take a minute)…" }
        let folder = syncFolderPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
        Task.detached(priority: .utility) {
            let result = AIUsageScanner.run(syncFolder: folder) { text in
                Task { @MainActor in AIUsageStore.shared.statusText = text }
            }
            AIUsageScanner.releaseMemory()
            await MainActor.run {
                let store = AIUsageStore.shared
                guard !store.isPreview else { return }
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
            if fm.fileExists(atPath: myDrive.path) { return myDrive.appendingPathComponent("Lumen Sync") }
        }
        let iCloud = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        if fm.fileExists(atPath: iCloud.path) { return iCloud.appendingPathComponent("Lumen Sync") }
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

// MARK: - Building blocks

private struct Meter: View {
    @Environment(\.colorScheme) private var scheme
    let fraction: Double
    var tint: Color
    var height: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(DPColors.trackFill(scheme))
                Capsule().fill(tint).frame(width: max(height, geo.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: height)
    }
}

private struct Sparkline: View {
    let values: [Double]
    let tint: Color
    var maxValue: Double = 100

    var body: some View {
        Chart {
            ForEach(Array(values.enumerated()), id: \.offset) { idx, v in
                AreaMark(x: .value("t", idx), y: .value("v", v))
                    .foregroundStyle(LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.0)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("t", idx), y: .value("v", v))
                    .foregroundStyle(tint)
                    .lineStyle(StrokeStyle(lineWidth: 1.4))
                    .interpolationMethod(.monotone)
            }
        }
        .chartYScale(domain: 0...max(maxValue, 0.0001))
        .chartXScale(domain: 0...max(1, SystemMonitor.historyLength - 1))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
    }
}

/// Label above, value below. The basic unit of every card.
private struct Metric: View {
    let label: String
    let value: String
    var valueSize: CGFloat = 13

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: valueSize, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
        }
    }
}

private struct ToolDot: View {
    let provider: AIProvider
    var size: CGFloat = 8
    var body: some View {
        Circle().fill(provider.tone.accent).frame(width: size, height: size)
    }
}

private struct TableHeader: View {
    let columns: [(String, CGFloat?)]   // nil width = flexible, leading aligned

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array(columns.enumerated()), id: \.offset) { _, col in
                if let w = col.1 {
                    Text(col.0).frame(width: w, alignment: .trailing)
                } else {
                    Text(col.0).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.bottom, 6)
    }
}

private func limitTint(_ pct: Double) -> Color {
    (pct >= 90 ? AdaptiveTone.critical : (pct >= 70 ? .warning : .positive)).accent
}

private func loadTint(_ pct: Double) -> Color {
    (pct >= 85 ? AdaptiveTone.critical : (pct >= 60 ? .warning : .info)).accent
}

private let chartDomain = AIProvider.allCases.map(\.title)
private let chartRange = AIProvider.allCases.map(\.tone.accent)

// MARK: - Menu bar section

struct AIPopoverSection: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var ai = AIUsageStore.shared
    @ObservedObject var sys = SystemMonitor.shared
    let onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("AI Usage")
                    .font(.system(size: 12, weight: .semibold))
                if ai.isScanning { ProgressView().controlSize(.mini) }
                Spacer()
                Group {
                    Text("Speed").frame(width: 62, alignment: .trailing)
                    Text("Tokens").frame(width: 44, alignment: .trailing)
                    Text("Today").frame(width: 54, alignment: .trailing)
                }
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            }

            if let s = ai.summary {
                let active = s.providers.filter { $0.hasData }
                if active.isEmpty {
                    Text("No AI activity in the last 30 days.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                VStack(spacing: 0) {
                    ForEach(active) { p in
                        Button(action: onOpen) { row(p) }
                            .buttonStyle(.plain)
                    }
                }
            } else {
                Text(ai.statusText)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Same three columns for every tool: speed, tokens, cost. A plan limit, when the tool reports one, sits next to the name.
    private func row(_ p: AIProviderSummary) -> some View {
        HStack(spacing: 8) {
            ToolDot(provider: p.provider, size: 7)
            Text(p.provider.title)
                .font(.system(size: 12.5))
            if let w = p.limits?.primary {
                Text("\(TokFmt.windowName(w.windowMinutes)) \(TokFmt.percent(w.usedPercent)) used")
                    .font(.system(size: 10))
                    .foregroundStyle(limitTint(w.usedPercent))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(limitTint(w.usedPercent).opacity(0.14)))
            }
            Spacer(minLength: 6)
            Text(p.last24h.tokensPerSecond.map { String(format: "%.0f tok/s", $0) } ?? "–")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 62, alignment: .trailing)
            Text(p.today.credits > 0 && p.today.total == 0 ? String(format: "%.0f cr", p.today.credits) : TokFmt.compact(p.today.total))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
            Text(AICostFmt.usd(p.today.cost))
                .font(.system(size: 12.5, weight: .medium))
                .frame(width: 54, alignment: .trailing)
        }
        .monospacedDigit()
        .padding(.vertical, 5)
        .contentShape(Rectangle())
    }
}

private struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.font(.system(size: 9, weight: .bold))
            configuration.title
        }
    }
}

// MARK: - AI Usage page

struct AIUsagePage: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var ai = AIUsageStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let s = ai.summary {
                spendCard(s)
                toolsSection(s)
                trendsSection(s)
                modelsSection(s)
                HStack(alignment: .top, spacing: 16) {
                    projectsSection(s)
                    sourcesSection(s)
                }
                footnote
            } else {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(ai.statusText).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .dpCard()
            }
        }
    }

    // MARK: Spend

    private func spendCard(_ s: AIUsageSummary) -> some View {
        func sum(_ key: KeyPath<AIProviderSummary, AITokenTotals>) -> AITokenTotals {
            s.providers.reduce(into: AITokenTotals()) { acc, p in
                let t = p[keyPath: key]
                acc.input += t.input; acc.cacheRead += t.cacheRead; acc.cacheWrite += t.cacheWrite; acc.output += t.output
                acc.calls += t.calls; acc.cost += t.cost; acc.credits += t.credits; acc.unpricedTokens += t.unpricedTokens
            }
        }
        let periods: [(String, AITokenTotals)] = [("Today", sum(\.today)), ("Last 7 days", sum(\.week)), ("Last 30 days", sum(\.month))]
        return VStack(alignment: .leading, spacing: 8) {
            DPSectionHeader("Estimated spend", trailing: ai.priceStatus ?? AIPricing.tableDate.map { "Prices from \($0.formatted(date: .abbreviated, time: .omitted))" })
            HStack(spacing: 0) {
                ForEach(Array(periods.enumerated()), id: \.offset) { idx, item in
                    if idx > 0 {
                        Divider().padding(.vertical, 4)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.0)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Text(AICostFmt.usd(item.1.cost))
                            .font(.system(size: 26, weight: .semibold))
                            .monospacedDigit()
                        Text("\(TokFmt.compact(item.1.total)) tokens · \(item.1.calls.formatted()) calls")
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, idx == 0 ? 0 : 16)
                }
            }
            .dpCard()
            HStack(alignment: .top, spacing: 8) {
                Text("API list prices for the same tokens. Your subscriptions cost less. Kiro credits at $\(String(format: "%.2f", AIUsageScanner.kiroUSDPerCredit)) each.\(periods[2].1.unpricedTokens > 0 ? " \(TokFmt.compact(periods[2].1.unpricedTokens)) tokens are on models without a public price." : "")")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Update Prices") { ai.updatePrices() }
                    .buttonStyle(.link)
                    .font(.system(size: 11))
            }
        }
    }

    // MARK: Tools

    private func toolsSection(_ s: AIUsageSummary) -> some View {
        let active = s.providers.filter(\.hasData)
        return VStack(alignment: .leading, spacing: 8) {
            DPSectionHeader("Tools", trailing: "Today")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 290), spacing: 16, alignment: .top)], alignment: .leading, spacing: 16) {
                ForEach(active) { p in ToolCard(p: p) }
            }
        }
    }

    // MARK: Trends

    private func trendsSection(_ s: AIUsageSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            DPSectionHeader("Trends")
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Spend per day")
                        .font(.system(size: 12, weight: .medium))
                    Chart(s.daily) { pt in
                        BarMark(x: .value("Day", pt.day, unit: .day), y: .value("USD", pt.cost), width: .ratio(0.6))
                            .foregroundStyle(by: .value("Tool", pt.provider.title))
                            .cornerRadius(2)
                    }
                    .chartForegroundStyleScale(domain: chartDomain, range: chartRange)
                    .chartLegend(position: .bottom, alignment: .leading, spacing: 10)
                    .chartYAxis {
                        AxisMarks(position: .trailing) { v in
                            AxisGridLine().foregroundStyle(DPColors.divider(scheme))
                            AxisValueLabel { if let n = v.as(Double.self) { Text(AICostFmt.usd(n)) } }
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .day, count: 3)) { _ in
                            AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                        }
                    }
                    .frame(height: 190)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .dpCard()

                VStack(alignment: .leading, spacing: 12) {
                    Text("Output speed, last 24 hours")
                        .font(.system(size: 12, weight: .medium))
                    Chart(s.hourly.filter { $0.tokensPerSecond != nil }) { pt in
                        LineMark(x: .value("Hour", pt.hour, unit: .hour), y: .value("tok/s", pt.tokensPerSecond ?? 0))
                            .foregroundStyle(by: .value("Tool", pt.provider.title))
                            .interpolationMethod(.monotone)
                            .lineStyle(StrokeStyle(lineWidth: 1.6))
                        PointMark(x: .value("Hour", pt.hour, unit: .hour), y: .value("tok/s", pt.tokensPerSecond ?? 0))
                            .foregroundStyle(by: .value("Tool", pt.provider.title))
                            .symbolSize(14)
                    }
                    .chartForegroundStyleScale(domain: chartDomain, range: chartRange)
                    .chartLegend(position: .bottom, alignment: .leading, spacing: 10)
                    .chartXScale(domain: (s.hourly.first?.hour ?? Date())...Date())
                    .chartYAxis {
                        AxisMarks(position: .trailing) { _ in
                            AxisGridLine().foregroundStyle(DPColors.divider(scheme))
                            AxisValueLabel()
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                            AxisValueLabel(format: .dateTime.hour())
                        }
                    }
                    .frame(height: 190)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .dpCard()
            }
        }
    }

    // MARK: Models

    private func modelsSection(_ s: AIUsageSummary) -> some View {
        let rows: [(AIProvider, AIModelStat)] = s.providers
            .flatMap { p in p.models.map { (p.provider, $0) } }
            .sorted { $0.1.totals.total > $1.1.totals.total }
        return VStack(alignment: .leading, spacing: 8) {
            DPSectionHeader("Models", trailing: "Last 7 days")
            VStack(spacing: 0) {
                TableHeader(columns: [("Model", nil), ("Calls", 56), ("Input", 64), ("Cached", 64), ("Output", 64), ("Speed", 72), ("Cost", 70)])
                Divider()
                ForEach(Array(rows.prefix(12).enumerated()), id: \.offset) { idx, item in
                    let (prov, m) = item
                    HStack(spacing: 12) {
                        HStack(spacing: 8) {
                            ToolDot(provider: prov, size: 7)
                            Text(m.model).lineLimit(1)
                            Text(prov.title)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(m.totals.calls.formatted()).frame(width: 56, alignment: .trailing).foregroundStyle(.secondary)
                        Text(TokFmt.compact(m.totals.input + m.totals.cacheWrite)).frame(width: 64, alignment: .trailing).foregroundStyle(.secondary)
                        Text(TokFmt.compact(m.totals.cacheRead)).frame(width: 64, alignment: .trailing).foregroundStyle(.secondary)
                        Text(TokFmt.compact(m.totals.output)).frame(width: 64, alignment: .trailing).foregroundStyle(.secondary)
                        Text(m.totals.tokensPerSecond.map { String(format: "%.0f tok/s", $0) } ?? "–").frame(width: 72, alignment: .trailing).foregroundStyle(.secondary)
                        Text(m.totals.unpricedTokens > 0 && m.totals.cost == 0 ? "–" : AICostFmt.usd(m.totals.cost))
                            .fontWeight(.medium)
                            .frame(width: 70, alignment: .trailing)
                    }
                    .font(.system(size: 12.5))
                    .monospacedDigit()
                    .padding(.vertical, 7)
                    if idx < min(rows.count, 12) - 1 { Divider() }
                }
                if rows.isEmpty {
                    Text("No model calls in the last 7 days.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                }
            }
            .dpCard()
        }
    }

    // MARK: Projects & sources

    private func projectsSection(_ s: AIUsageSummary) -> some View {
        let top = Array(s.projects.prefix(8))
        let maxTotal = Double(top.first?.totals.total ?? 1)
        return VStack(alignment: .leading, spacing: 8) {
            DPSectionHeader("Projects", trailing: "Last 7 days")
            VStack(spacing: 0) {
                ForEach(Array(top.enumerated()), id: \.offset) { idx, pr in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            ToolDot(provider: pr.provider, size: 7)
                            Text(pr.name).lineLimit(1)
                            Spacer(minLength: 6)
                            Text(ByteFmt.relativeAge(from: pr.lastActive))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Text(AICostFmt.usd(pr.totals.cost))
                                .fontWeight(.medium)
                                .frame(width: 60, alignment: .trailing)
                        }
                        Meter(fraction: Double(pr.totals.total) / max(1, maxTotal), tint: pr.provider.tone.accent.opacity(0.75), height: 3)
                            .padding(.leading, 15)
                    }
                    .font(.system(size: 12.5))
                    .monospacedDigit()
                    .padding(.vertical, 7)
                    if idx < top.count - 1 { Divider() }
                }
                if top.isEmpty {
                    Text("No project activity this week.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .dpCard()
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func sourcesSection(_ s: AIUsageSummary) -> some View {
        let rows = s.sources.filter { $0.week.calls > 0 }
        return VStack(alignment: .leading, spacing: 8) {
            DPSectionHeader("Macs & sources", trailing: "Last 7 days")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { idx, src in
                    HStack(spacing: 8) {
                        ToolDot(provider: src.provider, size: 7)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(src.source).lineLimit(1)
                            Text(src.isLocal ? "\(src.host) · this Mac" : src.host)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        Text(TokFmt.compact(src.week.total))
                            .foregroundStyle(.secondary)
                            .frame(width: 52, alignment: .trailing)
                        Text(AICostFmt.usd(src.week.cost))
                            .fontWeight(.medium)
                            .frame(width: 60, alignment: .trailing)
                    }
                    .font(.system(size: 12.5))
                    .monospacedDigit()
                    .padding(.vertical, 6)
                    if idx < rows.count - 1 { Divider() }
                }

                Divider().padding(.vertical, 10)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Sync with other Macs")
                        .font(.system(size: 12.5, weight: .medium))
                    if let path = ai.syncFolderPath {
                        Text(path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if let status = s.syncStatus {
                            Text(status)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Run Lumen on each Mac with the same synced folder. Only hourly token totals are shared.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 8) {
                        if ai.syncFolderPath == nil, let suggested = ai.suggestedSyncFolder {
                            Button("Use \(suggested.deletingLastPathComponent().lastPathComponent)") {
                                ai.syncFolderPath = suggested.path
                            }
                            .controlSize(.small)
                        }
                        Button(ai.syncFolderPath == nil ? "Choose Folder…" : "Change…") { ai.chooseSyncFolder() }
                            .controlSize(.small)
                        if ai.syncFolderPath != nil {
                            Button("Turn Off") { ai.syncFolderPath = nil }
                                .controlSize(.small)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .dpCard()
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var footnote: some View {
        Text("Read locally from Claude Code (~/.claude*, Cowork), Codex, Antigravity, Kiro CLI and OpenCode logs. Speed is output tokens divided by the time from request to the last streamed token, including time to first token. ChatGPT, Claude Desktop chat, Cursor, Devin and Kiro IDE don't store token counts on disk.")
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ToolCard: View {
    @Environment(\.colorScheme) private var scheme
    let p: AIProviderSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: p.provider.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(p.provider.tone.accent.gradient))
                VStack(alignment: .leading, spacing: 0) {
                    Text(p.provider.title)
                        .font(.system(size: 13, weight: .semibold))
                    Text(p.lastActive.map { "Active \(ByteFmt.relativeAge(from: $0))" } ?? p.provider.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(AICostFmt.usd(p.today.cost))
                        .font(.system(size: 20, weight: .semibold))
                        .monospacedDigit()
                    Text(p.today.credits > 0 ? String(format: "%.1f credits", p.today.credits) : "\(TokFmt.compact(p.today.total)) tokens")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                GridRow {
                    Metric(label: "Output", value: TokFmt.compact(p.today.output))
                    Metric(label: "Input", value: TokFmt.compact(p.today.input + p.today.cacheWrite))
                    Metric(label: "Cached", value: TokFmt.compact(p.today.cacheRead))
                    Metric(label: "Calls", value: p.today.calls.formatted())
                }
                GridRow {
                    Metric(label: "Last call", value: rate(p.lastCallTokensPerSecond))
                    Metric(label: "24h avg", value: rate(p.last24h.tokensPerSecond))
                    Metric(label: "7d avg", value: rate(p.week.tokensPerSecond))
                    Metric(label: "Sessions", value: "\(p.sessionsToday)")
                }
            }

            if let limits = p.limits {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array([limits.primary, limits.secondary].compactMap { $0 }.enumerated()), id: \.offset) { _, w in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("\(TokFmt.windowName(w.windowMinutes)) limit")
                                Spacer()
                                if let r = TokFmt.resets(w.resetsAt) {
                                    Text(r).foregroundStyle(.secondary)
                                }
                                Text(TokFmt.percent(w.usedPercent))
                                    .fontWeight(.medium)
                                    .monospacedDigit()
                            }
                            .font(.system(size: 11))
                            Meter(fraction: w.usedPercent / 100, tint: limitTint(w.usedPercent))
                        }
                    }
                    Text("\(limits.plan.map { "\($0.capitalized) plan · " } ?? "")updated \(ByteFmt.relativeAge(from: limits.capturedAt))")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            HStack {
                Text("7 days")
                    .foregroundStyle(.secondary)
                Text("\(AICostFmt.usd(p.week.cost)) · \(TokFmt.compact(p.week.total))")
                Spacer()
                Text("30 days")
                    .foregroundStyle(.secondary)
                Text("\(AICostFmt.usd(p.month.cost)) · \(TokFmt.compact(p.month.total))")
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .font(.system(size: 11.5))
            .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .dpCard()
    }

    private func rate(_ r: Double?) -> String {
        r.map { String(format: "%.0f tok/s", $0) } ?? "–"
    }
}

// MARK: - System page

struct SystemPage: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var sys = SystemMonitor.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                DPSectionHeader("Now", trailing: "Updates every 3 seconds")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14, alignment: .top), GridItem(.flexible(), spacing: 14, alignment: .top)], spacing: 14) {
                    cpuCard
                    memoryCard
                    networkCard
                    swapCard
                }
            }
            appsSection
        }
        .onAppear { sys.setProcessViewerVisible(true) }
        .onDisappear { sys.setProcessViewerVisible(false) }
    }

    private func gaugeCard<Footer: View>(title: String, value: String, detail: String, history: [Double], maxValue: Double, tint: Color, @ViewBuilder footer: () -> Footer) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(value)
                .font(.system(size: 24, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Sparkline(values: history, tint: tint, maxValue: maxValue)
                .frame(height: 40)
            footer()
        }
        .frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
        .dpCard()
    }

    private var cpuCard: some View {
        gaugeCard(title: "CPU", value: TokFmt.percent(sys.cpuPercent), detail: "\(sys.coreCount) cores",
                  history: sys.cpuHistory, maxValue: 100, tint: loadTint(sys.cpuPercent)) {
            Text(String(format: "Load average  %.2f  %.2f  %.2f", sys.loadAverage.0, sys.loadAverage.1, sys.loadAverage.2))
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    private var memoryCard: some View {
        let total = max(1, Double(sys.memoryTotalBytes))
        let parts: [(String, Int64, Color)] = [
            ("App", sys.appMemoryBytes, AdaptiveTone.info.accent),
            ("Wired", sys.wiredBytes, AdaptiveTone.warning.accent),
            ("Compressed", sys.compressedBytes, AdaptiveTone.violet.accent),
        ]
        return gaugeCard(title: "Memory", value: "\(ByteFmt.format(sys.memoryUsedBytes)) of \(ByteFmt.format(sys.memoryTotalBytes, decimals: 0))",
                         detail: "Pressure \(sys.pressure.label.lowercased())",
                         history: sys.memoryHistory, maxValue: 100, tint: sys.pressure.tone.accent) {
            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { geo in
                    HStack(spacing: 1) {
                        ForEach(parts, id: \.0) { part in
                            Rectangle().fill(part.2).frame(width: geo.size.width * Double(part.1) / total)
                        }
                        Spacer(minLength: 0)
                    }
                    .background(DPColors.trackFill(scheme))
                    .clipShape(Capsule())
                }
                .frame(height: 4)
                HStack(spacing: 8) {
                    ForEach(parts, id: \.0) { part in
                        HStack(spacing: 3) {
                            Circle().fill(part.2).frame(width: 6, height: 6)
                            Text("\(part.0 == "Compressed" ? "Comp." : part.0) \(ByteFmt.formatCompact(part.1))")
                        }
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .font(.system(size: 10.5))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
        }
    }

    private var networkCard: some View {
        let peak = max(1, (sys.netDownHistory + sys.netUpHistory).max() ?? 1)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Network")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text([sys.netInterface, sys.netAddress].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Image(systemName: "arrow.down").font(.system(size: 11, weight: .bold)).foregroundStyle(AdaptiveTone.info.accent)
                    Text(NetFmt.rate(sys.netDownBytesPerSec)).font(.system(size: 20, weight: .semibold))
                }
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Image(systemName: "arrow.up").font(.system(size: 11, weight: .bold)).foregroundStyle(AdaptiveTone.violet.accent)
                    Text(NetFmt.rate(sys.netUpBytesPerSec)).font(.system(size: 20, weight: .semibold))
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            ZStack {
                Sparkline(values: sys.netDownHistory, tint: AdaptiveTone.info.accent, maxValue: peak)
                Sparkline(values: sys.netUpHistory, tint: AdaptiveTone.violet.accent, maxValue: peak)
            }
            .frame(height: 40)
            Text("Since boot  ↓ \(ByteFmt.format(Int64(sys.netReceivedSinceBoot)))  ↑ \(ByteFmt.format(Int64(sys.netSentSinceBoot)))")
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
        .dpCard()
    }

    private var swapCard: some View {
        let frac = sys.swapTotalBytes > 0 ? Double(sys.swapUsedBytes) / Double(sys.swapTotalBytes) : 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Swap")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Up \(uptimeText(sys.uptime))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Text(ByteFmt.format(sys.swapUsedBytes))
                .font(.system(size: 24, weight: .semibold))
                .monospacedDigit()
            Spacer(minLength: 0)
            Meter(fraction: frac, tint: sys.swapUsedBytes > 4_000_000_000 ? AdaptiveTone.warning.accent : AdaptiveTone.neutral.accent)
            Text("\(ByteFmt.format(sys.swapTotalBytes)) swap file · \(ByteFmt.format(sys.cachedFilesBytes)) cached files")
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
        .dpCard()
    }

    private func uptimeText(_ t: TimeInterval) -> String {
        let s = Int(t)
        let d = s / 86_400, h = (s % 86_400) / 3600, m = (s % 3600) / 60
        return d > 0 ? "\(d)d \(h)h" : "\(h)h \(m)m"
    }

    private var appsSection: some View {
        let apps = Array(sys.topApps.prefix(14))
        let aiCPU = sys.aiApps.reduce(0) { $0 + $1.cpuPercent }
        let aiMem = sys.aiApps.reduce(Int64(0)) { $0 + $1.memoryBytes }
        return VStack(alignment: .leading, spacing: 8) {
            DPSectionHeader("Apps", trailing: sys.aiApps.isEmpty ? "By memory" : "AI apps: \(String(format: "%.0f%%", aiCPU)) CPU · \(ByteFmt.format(aiMem))")
            VStack(spacing: 0) {
                TableHeader(columns: [("Name", nil), ("Processes", 72), ("CPU", 60), ("Memory", 80)])
                Divider()
                ForEach(Array(apps.enumerated()), id: \.offset) { idx, app in
                    HStack(spacing: 12) {
                        HStack(spacing: 8) {
                            AppIconView(bundlePath: app.bundlePath, size: 18)
                            Text(app.name).lineLimit(1)
                            if let p = app.aiProvider, !app.name.hasPrefix(p.title) {
                                Text(p.title)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(app.processCount)").frame(width: 72, alignment: .trailing).foregroundStyle(.secondary)
                        Text(String(format: "%.1f%%", app.cpuPercent)).frame(width: 60, alignment: .trailing).foregroundStyle(.secondary)
                        Text(ByteFmt.format(app.memoryBytes)).fontWeight(.medium).frame(width: 80, alignment: .trailing)
                    }
                    .font(.system(size: 12.5))
                    .monospacedDigit()
                    .padding(.vertical, 6)
                    if idx < apps.count - 1 { Divider() }
                }
                if apps.isEmpty {
                    Text("Sampling processes…")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                }
            }
            .dpCard()
        }
    }
}
