import Foundation
import AppKit
import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Availability model

/// App-owned representation of Apple Intelligence / FoundationModels readiness.
/// Only `LocalIntelligence.detectStatus()` touches `SystemLanguageModel.default.availability`.
enum LocalModelStatus: Equatable, Sendable {
    case available
    case unsupportedOS
    case deviceNotEligible
    case appleIntelligenceDisabled
    case downloading
    case unavailable(String)

    var isAvailable: Bool { self == .available }

    /// Hidden on macOS 14/15 and ineligible (e.g., Intel) Macs so users never see dead controls.
    var shouldShowSettingsSection: Bool {
        switch self {
        case .available, .appleIntelligenceDisabled, .downloading:
            return true
        case .unsupportedOS, .deviceNotEligible, .unavailable:
            return false
        }
    }

    var shortBadge: String {
        switch self {
        case .available:                 return "Ready"
        case .appleIntelligenceDisabled: return "Off in Settings"
        case .downloading:               return "Downloading"
        case .unsupportedOS, .deviceNotEligible, .unavailable:
            return "Unavailable"
        }
    }

    var detailText: String {
        switch self {
        case .available:
            return "Runs on-device via Apple Intelligence. No prompts, code, or usage logs leave your Mac."
        case .unsupportedOS:
            return "Requires macOS 26 or later with Apple Intelligence."
        case .deviceNotEligible:
            return "This Mac does not support Apple Intelligence."
        case .appleIntelligenceDisabled:
            return "Turn on Apple Intelligence in System Settings to enable on-device briefs, triage, and natural-language jumps."
        case .downloading:
            return "Apple Intelligence is finishing setup on this Mac. Features turn on automatically when ready."
        case .unavailable(let reason):
            return reason
        }
    }
}

// MARK: - Shared value types (decoupled from LumenApp / AIUsageView so tests compile standalone)

enum LumenSectionID: String, CaseIterable, Sendable {
    case ai
    case system
    case screenTime
    case overview
    case hogs
    case reclaim
    case settings
}

enum LumenQuickAction: String, Equatable, Sendable {
    case diagnoseSystem
    case explainDiskDelta
    case draftStandup
    case explainSpendSpike
    case refreshAll
}

struct SystemMonitorSnapshot: Sendable {
    let cpuPercent: Double
    let loadAverage: (Double, Double, Double)
    let coreCount: Int
    let memoryUsedBytes: Int64
    let memoryTotalBytes: Int64
    let appMemoryBytes: Int64
    let wiredBytes: Int64
    let compressedBytes: Int64
    let swapUsedBytes: Int64
    let swapTotalBytes: Int64
    let pressure: MemoryPressure
    let topApps: [AppResourceSample]
    let aiApps: [AppResourceSample]

    @MainActor
    static func capture(from monitor: SystemMonitor? = nil) -> SystemMonitorSnapshot {
        let monitor = monitor ?? .shared
        return SystemMonitorSnapshot(
            cpuPercent: monitor.cpuPercent,
            loadAverage: monitor.loadAverage,
            coreCount: monitor.coreCount,
            memoryUsedBytes: monitor.memoryUsedBytes,
            memoryTotalBytes: monitor.memoryTotalBytes,
            appMemoryBytes: monitor.appMemoryBytes,
            wiredBytes: monitor.wiredBytes,
            compressedBytes: monitor.compressedBytes,
            swapUsedBytes: monitor.swapUsedBytes,
            swapTotalBytes: monitor.swapTotalBytes,
            pressure: monitor.pressure,
            topApps: monitor.topApps,
            aiApps: monitor.aiApps
        )
    }
}

struct LumenAnomaly: Identifiable, Equatable, Sendable {
    let id: String
    let tone: AdaptiveTone
    let headline: String
    let detail: String
}

struct SpendSpikeInfo: Equatable, Sendable {
    let day: Date
    let peakCost: Double
    let baselineAvg: Double
    let ratio: Double
    let topProvider: AIProvider
    let topProviderCost: Double
}

struct ParsedLumenCommand: Equatable, Sendable {
    var section: LumenSectionID?
    var hogFilterRaw: String?
    var action: LumenQuickAction?
    var isQuestion: Bool
}

// MARK: - Deterministic fact extraction & prompt builders

/// All arithmetic happens here in Swift so the on-device model only summarizes or routes verified facts.
enum LumenFacts {
    static let maxQAContextChars = 2_600

    private static func usd(_ v: Double) -> String {
        if v >= 10_000 { return String(format: "$%.1fK", v / 1000) }
        if v >= 100 { return String(format: "$%.0f", v) }
        if v >= 0.995 { return String(format: "$%.2f", v) }
        if v > 0 { return String(format: "$%.2f", max(0.01, v)) }
        return "$0"
    }

    private static func compactTok(_ n: Int64) -> String {
        let v = Double(n)
        if v >= 1e9 { return String(format: v >= 1e11 ? "%.0fB" : "%.1fB", v / 1e9) }
        if v >= 1e6 { return String(format: v >= 1e8 ? "%.0fM" : "%.1fM", v / 1e6) }
        if v >= 1e3 { return String(format: v >= 1e5 ? "%.0fK" : "%.1fK", v / 1e3) }
        return "\(n)"
    }

    private static func dayLabel(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE MMM d"
        return f.string(from: d)
    }

    static func detectAnomalies(
        ai: AIUsageSummary?,
        sys: SystemMonitorSnapshot,
        disk: StorageSnapshot,
        history: [HistoryPoint]
    ) -> [LumenAnomaly] {
        var out: [LumenAnomaly] = []

        if sys.pressure != .normal || sys.swapUsedBytes >= 6_000_000_000 {
            let isCritical = sys.pressure == .critical || sys.swapUsedBytes >= 10_000_000_000
            let swapStr = ByteFmt.format(sys.swapUsedBytes)
            out.append(LumenAnomaly(
                id: "memory-pressure",
                tone: isCritical ? .critical : .warning,
                headline: "Memory pressure \(sys.pressure.label.lowercased())",
                detail: "\(ByteFmt.format(sys.memoryUsedBytes)) of \(ByteFmt.format(sys.memoryTotalBytes, decimals: 0)) used, swap \(swapStr)"
            ))
        }

        if disk.freeBytes > 0 && disk.freeBytes < 20_000_000_000 {
            let isCritical = disk.freeBytes < 10_000_000_000
            out.append(LumenAnomaly(
                id: "low-disk",
                tone: isCritical ? .critical : .warning,
                headline: "Low free disk space",
                detail: "\(ByteFmt.format(disk.freeBytes)) free on \(disk.volumeName)"
            ))
        }

        if let delta = SharedStore.computeDelta(history: history, currentFree: disk.freeBytes),
           delta.bytes <= -5_000_000_000 {
            out.append(LumenAnomaly(
                id: "disk-drop",
                tone: .warning,
                headline: "Sharp disk drop",
                detail: "\(ByteFmt.formatDelta(delta.bytes)) over \(delta.windowLabel)"
            ))
        }

        if let ai {
            for p in ai.providers where p.hasData {
                if let limits = p.limits {
                    let windows = [limits.primary, limits.secondary].compactMap { $0 }
                    if let maxW = windows.max(by: { $0.usedPercent < $1.usedPercent }), maxW.usedPercent >= 85 {
                        let winLabel = maxW.windowMinutes == 300 ? "5h" : (maxW.windowMinutes == 10080 ? "weekly" : "\(maxW.windowMinutes)m")
                        out.append(LumenAnomaly(
                            id: "limit-\(p.provider.rawValue)",
                            tone: maxW.usedPercent >= 95 ? .critical : .warning,
                            headline: "\(p.provider.title) \(winLabel) limit at \(Int(maxW.usedPercent.rounded()))%",
                            detail: "Approaching quota cap"
                        ))
                    }
                }

                if let wk = p.week.tokensPerSecond, let day = p.last24h.tokensPerSecond,
                   wk >= 20, day <= wk * 0.55 {
                    out.append(LumenAnomaly(
                        id: "slow-\(p.provider.rawValue)",
                        tone: .warning,
                        headline: "\(p.provider.title) throughput drop",
                        detail: "\(Int(day.rounded())) tok/s (24h) vs \(Int(wk.rounded())) tok/s (7d)"
                    ))
                }
            }

            let todayCost = ai.allToday.cost
            let weekCost = ai.providers.reduce(0.0) { $0 + $1.week.cost }
            let dailyAvg = weekCost / 7.0
            if todayCost >= 3.0 && dailyAvg > 0 && todayCost >= dailyAvg * 2.0 {
                let ratio = todayCost / dailyAvg
                out.append(LumenAnomaly(
                    id: "spend-spike-today",
                    tone: .warning,
                    headline: "AI spend \(String(format: "%.1fx", ratio)) daily avg",
                    detail: "\(usd(todayCost)) today vs \(usd(dailyAvg))/day avg"
                ))
            }
        }

        return out
    }

    static func findSpendSpike(in summary: AIUsageSummary) -> SpendSpikeInfo? {
        let cal = Calendar.current
        var byDay: [Date: [AIProvider: Double]] = [:]
        for pt in summary.daily where pt.cost > 0 {
            let day = cal.startOfDay(for: pt.day)
            byDay[day, default: [:]][pt.provider, default: 0] += pt.cost
        }
        guard byDay.count >= 2 else { return nil }

        let totals = byDay.map { ($0.key, $0.value.values.reduce(0, +)) }
        guard let peak = totals.max(by: { $0.1 < $1.1 }), peak.1 >= 3.0 else { return nil }

        let others = totals.filter { $0.0 != peak.0 }
        let baseline = others.map(\.1).reduce(0, +) / Double(max(1, others.count))
        guard baseline > 0, peak.1 >= baseline * 1.75 else { return nil }

        let providers = byDay[peak.0] ?? [:]
        let top = providers.max(by: { $0.value < $1.value }) ?? (.claude, peak.1)
        return SpendSpikeInfo(
            day: peak.0,
            peakCost: peak.1,
            baselineAvg: baseline,
            ratio: peak.1 / baseline,
            topProvider: top.key,
            topProviderCost: top.value
        )
    }

    static func cacheEfficiencyLines(from summary: AIUsageSummary) -> [String] {
        let active = summary.providers
            .filter { $0.hasData && ($0.week.total > 0 || $0.month.total > 0) }
            .sorted { $0.week.cost > $1.week.cost }
            .prefix(4)

        return active.map { p in
            let w = p.week
            let promptTotal = max(Int64(1), w.input + w.cacheRead + w.cacheWrite)
            let readPct = Int((Double(w.cacheRead) / Double(promptTotal) * 100.0).rounded())
            let writePct = Int((Double(w.cacheWrite) / Double(promptTotal) * 100.0).rounded())
            let freshOut = w.output > 0 ? String(format: "%.1f:1", Double(w.fresh) / Double(w.output)) : "n/a"
            var parts = [
                "\(p.provider.title): 7d \(usd(w.cost)) / 30d \(usd(p.month.cost))",
                "cache read \(readPct)% / write \(writePct)%",
                "fresh:out \(freshOut)",
            ]
            if let d = p.last24h.tokensPerSecond, let wk = p.week.tokensPerSecond {
                parts.append("speed \(Int(d.rounded())) vs \(Int(wk.rounded())) tok/s")
            } else if let wk = p.week.tokensPerSecond {
                parts.append("7d speed \(Int(wk.rounded())) tok/s")
            }
            if let lim = p.limits?.primary {
                parts.append("quota \(Int(lim.usedPercent.rounded()))%")
            }
            return parts.joined(separator: ", ")
        }
    }

    static func diskDeltaSummary(snapshot: StorageSnapshot, history: [HistoryPoint]) -> String {
        var lines: [String] = [
            "Volume \(snapshot.volumeName): \(ByteFmt.format(snapshot.freeBytes)) free of \(ByteFmt.format(snapshot.totalBytes, decimals: 0)) (\(snapshot.usedPercent)% used).",
            "Purgeable: \(ByteFmt.format(snapshot.purgeableBytes)). VM swap: \(ByteFmt.format(snapshot.vmSwapBytes)).",
        ]
        if let snaps = snapshot.localSnapshotCount, snaps > 0 {
            lines.append("APFS local snapshots: \(snaps).")
        }
        if let delta = SharedStore.computeDelta(history: history, currentFree: snapshot.freeBytes) {
            lines.append("Recent free-space delta: \(ByteFmt.formatDelta(delta.bytes)) over \(delta.windowLabel).")
        }
        let movers = snapshot.topHogs
            .compactMap { item -> (String, Int64)? in
                guard let d = item.deltaBytes, d >= 50_000_000 else { return nil }
                return (item.pinpointedTitle, d)
            }
            .sorted { $0.1 > $1.1 }
            .prefix(4)
        if !movers.isEmpty {
            lines.append("Growing folders: " + movers.map { "\($0.0) (+\(ByteFmt.format($0.1)))" }.joined(separator: ", "))
        }
        if let bdown = snapshot.systemBreakdown, !bdown.isEmpty {
            let topSys = bdown.filter { $0.bytes >= 500_000_000 }.sorted { $0.bytes > $1.bytes }.prefix(3)
            if !topSys.isEmpty {
                lines.append("System layers: " + topSys.map { "\($0.title) \(ByteFmt.format($0.bytes))" }.joined(separator: ", "))
            }
        }
        return lines.joined(separator: "\n")
    }

    static func popoverBriefPrompt(
        ai: AIUsageSummary?,
        sys: SystemMonitorSnapshot,
        screenTimeToday: [ScreenTimeTracker.Usage],
        disk: StorageSnapshot,
        anomalies: [LumenAnomaly]
    ) -> (fingerprint: String, prompt: String) {
        let topST = screenTimeToday.prefix(3).map { "\($0.name) \(ScreenTimeTracker.format($0.seconds))" }.joined(separator: ", ")
        let todaySpend = ai.map { usd($0.allToday.cost) } ?? "$0"
        let activeProviders = ai?.providers
            .filter { $0.hasData && $0.today.cost > 0 }
            .sorted { $0.today.cost > $1.today.cost }
            .prefix(2)
            .map { "\($0.provider.title) \(usd($0.today.cost))" }
            .joined(separator: ", ") ?? "none"
        let anomStr = anomalies.prefix(3).map { "\($0.headline) (\($0.detail))" }.joined(separator: "; ")

        let fp = [
            anomalies.map(\.id).joined(separator: ","),
            todaySpend,
            activeProviders,
            topST,
            "\(Int((sys.cpuPercent / 10).rounded()) * 10)",
            "\(sys.pressure.rawValue)",
            "\(disk.freeBytes / 2_000_000_000)",
        ].joined(separator: "|")

        let prompt = """
        Summarize this Mac's status right now in 1 short, factual sentence (max 24 words). No greetings, no fluff, no exclamation marks. Mention alerts first if any exist.
        Alerts: \(anomStr.isEmpty ? "none" : anomStr)
        AI spend today: \(todaySpend) (\(activeProviders))
        Screen time today: \(topST.isEmpty ? "none yet" : topST)
        CPU: \(Int(sys.cpuPercent.rounded()))%, RAM: \(ByteFmt.format(sys.memoryUsedBytes))/\(ByteFmt.format(sys.memoryTotalBytes, decimals: 0)) (\(sys.pressure.label)), Swap: \(ByteFmt.format(sys.swapUsedBytes))
        Disk free: \(ByteFmt.format(disk.freeBytes))
        """
        return (fp, prompt)
    }

    static func aiCoachPrompt(summary: AIUsageSummary, spike: SpendSpikeInfo?) -> (fingerprint: String, prompt: String) {
        let lines = cacheEfficiencyLines(from: summary)
        let proj = summary.projects.sorted { $0.totals.cost > $1.totals.cost }.prefix(3)
            .map { "\($0.name) (\($0.provider.title) \(usd($0.totals.cost)))" }.joined(separator: ", ")
        let spikeLine = spike.map {
            "Peak day: \(dayLabel($0.day)) at \(usd($0.peakCost)) (\(String(format: "%.1fx", $0.ratio)) vs \(usd($0.baselineAvg)) avg, mostly \($0.topProvider.title))."
        } ?? "No major daily spend spike."

        let fp = lines.joined(separator: "|") + "|" + proj + "|" + spikeLine
        let prompt = """
        Give a crisp 2-sentence observation covering cache efficiency, speed changes, and one practical tip (like compacting earlier, switching models, or pacing quota). Cite only the given numbers.
        \(lines.joined(separator: "\n"))
        Top projects (7d): \(proj.isEmpty ? "none" : proj)
        \(spikeLine)
        """
        return (fp, prompt)
    }

    static func spendSpikePrompt(summary: AIUsageSummary, spike: SpendSpikeInfo) -> String {
        let cal = Calendar.current
        let breakdown = summary.daily
            .filter { cal.isDate($0.day, inSameDayAs: spike.day) && $0.cost > 0 }
            .sorted { $0.cost > $1.cost }
            .map { "\($0.provider.title): \(usd($0.cost)) (\(compactTok($0.tokens)) tokens, \(compactTok($0.output)) output)" }
            .joined(separator: "; ")

        let models = summary.provider(spike.topProvider)?.models.prefix(3)
            .map { "\($0.model) (\(usd($0.totals.cost)) 7d, \(compactTok($0.totals.cacheRead)) cached)" }
            .joined(separator: "; ") ?? "unavailable"

        let projects = summary.projects.filter { $0.provider == spike.topProvider }.prefix(3)
            .map { "\($0.name) (\(usd($0.totals.cost)) 7d)" }
            .joined(separator: ", ")

        return """
        Explain in 2 short sentences why \(dayLabel(spike.day)) cost \(usd(spike.peakCost)) (\(String(format: "%.1fx", spike.ratio)) above the \(usd(spike.baselineAvg)) baseline). Use only the provided facts; note if data is 7-day context rather than single-day.
        Peak day tools: \(breakdown)
        Top \(spike.topProvider.title) models (7d): \(models)
        Top projects (7d): \(projects.isEmpty ? "none" : projects)
        """
    }

    static func systemTriagePrompt(sys: SystemMonitorSnapshot, disk: StorageSnapshot) -> String {
        let topApps = sys.topApps.prefix(5)
            .map { "\($0.name) (\(ByteFmt.format($0.memoryBytes)), \(String(format: "%.0f%%", $0.cpuPercent)) CPU, \($0.processCount) proc)" }
            .joined(separator: "; ")
        let aiApps = sys.aiApps.prefix(4)
            .map { "\($0.name) (\(ByteFmt.format($0.memoryBytes)), \(String(format: "%.0f%%", $0.cpuPercent)) CPU)" }
            .joined(separator: "; ")

        return """
        Diagnose this Mac's current responsiveness in 2 concise sentences and suggest the single most useful action (e.g., quit a memory-heavy process or free disk space). No preamble.
        CPU: \(Int(sys.cpuPercent.rounded()))% across \(sys.coreCount) cores, load \(String(format: "%.2f / %.2f / %.2f", sys.loadAverage.0, sys.loadAverage.1, sys.loadAverage.2))
        Memory: \(ByteFmt.format(sys.memoryUsedBytes))/\(ByteFmt.format(sys.memoryTotalBytes, decimals: 0)) (App \(ByteFmt.format(sys.appMemoryBytes)), Wired \(ByteFmt.format(sys.wiredBytes)), Compressed \(ByteFmt.format(sys.compressedBytes))), pressure \(sys.pressure.label)
        Swap: \(ByteFmt.format(sys.swapUsedBytes)) used of \(ByteFmt.format(sys.swapTotalBytes))
        Free disk: \(ByteFmt.format(disk.freeBytes)) on \(disk.volumeName)
        Top apps: \(topApps.isEmpty ? "still sampling" : topApps)
        AI processes: \(aiApps.isEmpty ? "none active" : aiApps)
        """
    }

    static func folderExplainPrompt(item: FolderItem) -> String {
        let children = (item.topChildren ?? []).prefix(6)
            .map { "\($0.name) (\(ByteFmt.format($0.bytes)))" }
            .joined(separator: ", ")
        return """
        Explain in 2 short sentences what this macOS folder is, whether removing or clearing it is safe or rebuilds automatically, and any catch to watch for. Use only the folder metadata below.
        Path: \(item.displayPath)
        Size: \(ByteFmt.format(item.bytes))
        Tag: \(item.smartTag?.title ?? "Untagged")
        Detail: \(item.detailSummary ?? "none")
        Child names: \(children.isEmpty ? "none listed" : children)
        """
    }

    static func reclaimExplainPrompt(item: ReclaimableItem) -> String {
        return """
        Explain in 2 short sentences what this macOS cleanup item holds and what happens after clearing it (e.g., rebuilds automatically, loses offline caches, or review carefully). Do not repeat shell commands.
        Item: \(item.title)
        Path: \(item.path)
        Size: \(ByteFmt.format(item.bytes))
        Safety label: \(item.safety)
        Summary: \(item.detail)
        """
    }

    static func goalCleanupPrompt(goal: String, reclaimables: [ReclaimableItem], freeBytes: Int64) -> String {
        let list = reclaimables.prefix(20).map {
            "- id=\($0.id) | \($0.title) | \(ByteFmt.format($0.bytes)) | \($0.safety) | \($0.detail)"
        }.joined(separator: "\n")

        return """
        Pick the minimal subset of cleanup items from the list below that satisfies the user's goal while honoring any exclusions. Never invent IDs.
        Reply in EXACTLY two lines:
        IDS: id1, id2
        NOTE: one short sentence explaining total space and what was skipped.

        Current free disk: \(ByteFmt.format(freeBytes))
        Goal: \(goal)
        Available items:
        \(list)
        """
    }

    static func parseGoalCleanupSelection(_ raw: String, validIDs: Set<String>) -> (ids: [String], note: String) {
        var ids: [String] = []
        var note = ""
        for line in raw.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.uppercased().hasPrefix("IDS:") {
                let body = String(trimmed.dropFirst(4))
                let parts = body.components(separatedBy: CharacterSet(charactersIn: ",; "))
                for p in parts {
                    let clean = p.trimmingCharacters(in: .whitespacesAndNewlines)
                    if validIDs.contains(clean), !ids.contains(clean) {
                        ids.append(clean)
                    }
                }
            } else if trimmed.uppercased().hasPrefix("NOTE:") {
                note = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            }
        }
        if note.isEmpty && !ids.isEmpty {
            note = "Selected \(ids.count) matching cleanup item\(ids.count == 1 ? "" : "s"). Review each command before running."
        } else if note.isEmpty {
            note = "No existing cleanup items matched that goal."
        }
        return (ids, note)
    }

    static func standupPrompt(
        ai: AIUsageSummary?,
        todayApps: [ScreenTimeTracker.Usage],
        weekApps: [ScreenTimeTracker.Usage],
        hourlySlots: [Double]
    ) -> String {
        let todayST = todayApps.prefix(5).map { "\($0.name) \(ScreenTimeTracker.format($0.seconds))" }.joined(separator: ", ")
        let weekST = weekApps.prefix(4).map { "\($0.name) \(ScreenTimeTracker.format($0.seconds))" }.joined(separator: ", ")
        let projects = (ai?.projects ?? []).sorted { $0.totals.cost > $1.totals.cost }.prefix(5)
            .map { "\($0.name) (\($0.provider.title), \(usd($0.totals.cost)) 7d)" }.joined(separator: ", ")
        let peakHour = hourlySlots.enumerated().max(by: { $0.element < $1.element })
        let peakStr = (peakHour.map { $0.element >= 600 ? "\($0.offset):00 (\(Int($0.element / 60))m)" : "none" }) ?? "none"
        let todaySpend = ai.map { usd($0.allToday.cost) } ?? "$0"

        return """
        Write a crisp 3-bullet daily recap / standup draft based only on local app and project metadata (never invent git commits or code details). Keep each bullet under 18 words. Start each line with "• ".
        Today screen time: \(todayST.isEmpty ? "none yet" : todayST)
        Peak focus hour today: \(peakStr)
        AI spend today: \(todaySpend)
        Recent projects (7d): \(projects.isEmpty ? "none logged" : projects)
        Top apps (7d): \(weekST.isEmpty ? "none yet" : weekST)
        """
    }

    static func qaContext(
        ai: AIUsageSummary?,
        sys: SystemMonitorSnapshot,
        screenTimeToday: [ScreenTimeTracker.Usage],
        screenTimeWeek: [ScreenTimeTracker.Usage],
        disk: StorageSnapshot,
        history: [HistoryPoint]
    ) -> String {
        var parts: [String] = []
        if let ai {
            let today = ai.allToday
            let weekCost = ai.providers.reduce(0.0) { $0 + $1.week.cost }
            let monthCost = ai.providers.reduce(0.0) { $0 + $1.month.cost }
            parts.append("AI totals: today \(usd(today.cost)) (\(compactTok(today.total)) tok), 7d \(usd(weekCost)), 30d \(usd(monthCost)).")
            let provs = ai.providers.filter(\.hasData).prefix(6).map {
                "\($0.provider.title): today \(usd($0.today.cost)), 7d \(usd($0.week.cost)), 30d \(usd($0.month.cost)), 7d speed \($0.week.tokensPerSecond.map { "\(Int($0.rounded())) tok/s" } ?? "n/a")"
            }
            if !provs.isEmpty { parts.append("Tools: " + provs.joined(separator: "; ")) }
            let projs = ai.projects.sorted { $0.totals.cost > $1.totals.cost }.prefix(5)
                .map { "\($0.name) (\($0.provider.title) \(usd($0.totals.cost)))" }
            if !projs.isEmpty { parts.append("Projects (7d): " + projs.joined(separator: ", ")) }
        }
        parts.append("System: CPU \(Int(sys.cpuPercent.rounded()))%, RAM \(ByteFmt.format(sys.memoryUsedBytes))/\(ByteFmt.format(sys.memoryTotalBytes, decimals: 0)) (\(sys.pressure.label)), Swap \(ByteFmt.format(sys.swapUsedBytes)).")
        let topApps = sys.topApps.prefix(5).map { "\($0.name) \(ByteFmt.format($0.memoryBytes))/\(String(format: "%.0f%%", $0.cpuPercent))" }
        if !topApps.isEmpty { parts.append("Top RAM/CPU apps: " + topApps.joined(separator: ", ")) }

        let stToday = screenTimeToday.prefix(5).map { "\($0.name) \(ScreenTimeTracker.format($0.seconds))" }
        if !stToday.isEmpty { parts.append("Screen time today: " + stToday.joined(separator: ", ")) }
        let stWeek = screenTimeWeek.prefix(4).map { "\($0.name) \(ScreenTimeTracker.format($0.seconds))" }
        if !stWeek.isEmpty { parts.append("Screen time 7d: " + stWeek.joined(separator: ", ")) }

        parts.append("Disk \(disk.volumeName): \(ByteFmt.format(disk.freeBytes)) free / \(ByteFmt.format(disk.totalBytes, decimals: 0)), purgeable \(ByteFmt.format(disk.purgeableBytes)), reclaimable \(ByteFmt.format(disk.totalReclaimableBytes)).")
        if let d = SharedStore.computeDelta(history: history, currentFree: disk.freeBytes) {
            parts.append("Disk delta: \(ByteFmt.formatDelta(d.bytes)) over \(d.windowLabel).")
        }
        let hogs = disk.topHogs.prefix(4).map { "\($0.pinpointedTitle) \(ByteFmt.format($0.bytes))" }
        if !hogs.isEmpty { parts.append("Largest folders: " + hogs.joined(separator: ", ")) }

        let full = parts.joined(separator: "\n")
        return full.count > maxQAContextChars ? String(full.prefix(maxQAContextChars)) : full
    }

    static func parseCommandFast(_ rawQuery: String) -> ParsedLumenCommand? {
        let q = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return nil }

        let questionPrefixes = ["what ", "how ", "why ", "which ", "when ", "where ", "am i ", "is my ", "compare "]
        if q.contains("?") || questionPrefixes.contains(where: { q.hasPrefix($0) }) {
            if q.contains("slow") || q.contains("swap") || q.contains("ram") || q.contains("memory") || q.contains("cpu") || q.contains("fan") {
                if q.contains("why") && (q.contains("slow") || q.contains("lag") || q.contains("fan") || q.contains("swap")) {
                    return ParsedLumenCommand(section: .system, hogFilterRaw: nil, action: .diagnoseSystem, isQuestion: false)
                }
            }
            if q.contains("why") && (q.contains("spike") || q.contains("expensive") || q.contains("cost jump")) {
                return ParsedLumenCommand(section: .ai, hogFilterRaw: nil, action: .explainSpendSpike, isQuestion: false)
            }
            if (q.contains("where") || q.contains("why")) && (q.contains("gb") || q.contains("disk") || q.contains("space") || q.contains("storage")) {
                return ParsedLumenCommand(section: .overview, hogFilterRaw: nil, action: .explainDiskDelta, isQuestion: false)
            }
            return ParsedLumenCommand(section: nil, hogFilterRaw: nil, action: nil, isQuestion: true)
        }

        if q.contains("diagnos") || q.contains("triage") || q.contains("mac slow") {
            return ParsedLumenCommand(section: .system, hogFilterRaw: nil, action: .diagnoseSystem, isQuestion: false)
        }
        if q.contains("standup") || q.contains("recap") || q.contains("work log") {
            return ParsedLumenCommand(section: .screenTime, hogFilterRaw: nil, action: .draftStandup, isQuestion: false)
        }
        if q.contains("safe cache") || q.contains("safe caches") {
            return ParsedLumenCommand(section: .hogs, hogFilterRaw: "Safe Cache", action: nil, isQuestion: false)
        }
        if q.contains("dev bloat") || q.contains("deriveddata") || q.contains("simulator") {
            return ParsedLumenCommand(section: .hogs, hogFilterRaw: "Dev Bloat", action: nil, isQuestion: false)
        }
        if q.contains("cold") || q.contains("unused") {
            return ParsedLumenCommand(section: .hogs, hogFilterRaw: "Cold 30d+", action: nil, isQuestion: false)
        }
        if q.contains("mover") || q.contains("growing") {
            return ParsedLumenCommand(section: .hogs, hogFilterRaw: "Movers", action: nil, isQuestion: false)
        }
        if q.contains("archive") || q.contains("zip") {
            return ParsedLumenCommand(section: .hogs, hogFilterRaw: "Archives", action: nil, isQuestion: false)
        }
        if q.contains("quick win") || q.contains("reclaim") || q.contains("clean") {
            return ParsedLumenCommand(section: .reclaim, hogFilterRaw: nil, action: nil, isQuestion: false)
        }
        if q.contains("disk delta") || q.contains("space change") {
            return ParsedLumenCommand(section: .overview, hogFilterRaw: nil, action: .explainDiskDelta, isQuestion: false)
        }
        if q.contains("screen time") || q.contains("focus") {
            return ParsedLumenCommand(section: .screenTime, hogFilterRaw: nil, action: nil, isQuestion: false)
        }
        if q.contains("setting") || q.contains("preference") || q.contains("full disk") {
            return ParsedLumenCommand(section: .settings, hogFilterRaw: nil, action: nil, isQuestion: false)
        }
        if q.contains("space hog") || q.contains("largest folder") {
            return ParsedLumenCommand(section: .hogs, hogFilterRaw: "All", action: nil, isQuestion: false)
        }
        if q.contains("storage") || q.contains("apfs") || q.contains("disk") {
            return ParsedLumenCommand(section: .overview, hogFilterRaw: nil, action: nil, isQuestion: false)
        }
        if q.contains("system") || q.contains("cpu") || q.contains("memory") || q.contains("swap") || q.contains("network") {
            return ParsedLumenCommand(section: .system, hogFilterRaw: nil, action: nil, isQuestion: false)
        }
        if q.contains("ai") || q.contains("claude") || q.contains("codex") || q.contains("spend") || q.contains("token") || q.contains("speed") {
            return ParsedLumenCommand(section: .ai, hogFilterRaw: nil, action: nil, isQuestion: false)
        }
        if q.contains("refresh") || q.contains("rescan") {
            return ParsedLumenCommand(section: nil, hogFilterRaw: nil, action: .refreshAll, isQuestion: false)
        }
        return nil
    }
}

// MARK: - Serialized on-device runner (short-lived sessions keep RAM low)

private actor LocalModelRunner {
    func generate(
        instructions: String,
        prompt: String,
        temperature: Double = 0.2,
        maxTokens: Int = 180
    ) async throws -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let model = SystemLanguageModel.default
            guard case .available = model.availability else {
                throw NSError(domain: "app.uselumen.localmodel", code: 1, userInfo: [NSLocalizedDescriptionKey: "On-device model is unavailable."])
            }
            let session = LanguageModelSession(instructions: instructions)
            let options = GenerationOptions(temperature: temperature, maximumResponseTokens: maxTokens)
            let response = try await session.respond(to: prompt, options: options)
            return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        #endif
        throw NSError(domain: "app.uselumen.localmodel", code: 2, userInfo: [NSLocalizedDescriptionKey: "On-device model requires macOS 26 or later."])
    }
}

// MARK: - Observable manager

@MainActor
final class LocalIntelligence: ObservableObject {
    static let shared = LocalIntelligence()
    private static let enabledKey = "localIntelligenceEnabled"

    @Published private(set) var status: LocalModelStatus
    @Published var userEnabled: Bool {
        didSet {
            guard !isPreview else { return }
            UserDefaults.standard.set(userEnabled, forKey: Self.enabledKey)
            if !userEnabled { clearCache() }
        }
    }

    var isFeatureEnabled: Bool { status.isAvailable && userEnabled }

    @Published private(set) var popoverBrief: String?
    @Published private(set) var popoverBriefTone: AdaptiveTone = .neutral
    @Published private(set) var isGeneratingPopover = false

    @Published private(set) var aiCoachText: String?
    @Published private(set) var isGeneratingAICoach = false

    @Published private(set) var spendSpikeText: String?
    @Published private(set) var isGeneratingSpendSpike = false

    @Published private(set) var systemDiagnosis: String?
    @Published private(set) var isDiagnosingSystem = false

    @Published private(set) var diskDeltaText: String?
    @Published private(set) var isExplainingDiskDelta = false

    @Published private(set) var standupDraft: String?
    @Published private(set) var isDraftingStandup = false

    @Published private(set) var folderExplanations: [String: String] = [:]
    @Published private(set) var loadingFolderIDs: Set<String> = []

    @Published private(set) var reclaimExplanations: [String: String] = [:]
    @Published private(set) var loadingReclaimIDs: Set<String> = []

    @Published private(set) var plannedReclaimIDs: [String] = []
    @Published private(set) var plannedReclaimNote: String?
    @Published private(set) var isPlanningCleanup = false

    @Published private(set) var commandAnswer: String?
    @Published private(set) var isRunningCommand = false

    private let runner = LocalModelRunner()
    private var activeObserver: NSObjectProtocol?
    private var isPreview = false

    private var popoverCache: (fingerprint: String, date: Date, hasAnomaly: Bool)?
    private var aiCoachCache: (fingerprint: String, date: Date)?
    private var folderCacheKeys: [String: String] = [:]
    private var reclaimCacheKeys: [String: String] = [:]

    private init() {
        self.status = Self.detectStatus()
        if UserDefaults.standard.object(forKey: Self.enabledKey) == nil {
            self.userEnabled = true
        } else {
            self.userEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        }
        self.activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshAvailability()
            }
        }
    }

    deinit {
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
    }

    static func detectStatus() -> LocalModelStatus {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return .available
            case .unavailable(let reason):
                switch reason {
                case .deviceNotEligible:
                    return .deviceNotEligible
                case .appleIntelligenceNotEnabled:
                    return .appleIntelligenceDisabled
                case .modelNotReady:
                    return .downloading
                @unknown default:
                    return .unavailable("On-device model is currently unavailable.")
                }
            @unknown default:
                return .unavailable("On-device model is currently unavailable.")
            }
        }
        #endif
        return .unsupportedOS
    }

    func refreshAvailability() {
        guard !isPreview else { return }
        let updated = Self.detectStatus()
        if updated != status {
            status = updated
            if !updated.isAvailable {
                clearCache()
            }
        }
    }

    func injectPreview(status: LocalModelStatus = .unsupportedOS) {
        isPreview = true
        self.status = status
    }

    func openAppleIntelligenceSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func clearCache() {
        popoverBrief = nil
        popoverBriefTone = .neutral
        aiCoachText = nil
        spendSpikeText = nil
        systemDiagnosis = nil
        diskDeltaText = nil
        standupDraft = nil
        folderExplanations.removeAll()
        reclaimExplanations.removeAll()
        plannedReclaimIDs = []
        plannedReclaimNote = nil
        commandAnswer = nil
        popoverCache = nil
        aiCoachCache = nil
        folderCacheKeys.removeAll()
        reclaimCacheKeys.removeAll()
    }

    func clearSystemDiagnosis() { systemDiagnosis = nil }
    func clearCleanupPlan() { plannedReclaimIDs = []; plannedReclaimNote = nil }
    func clearCommandAnswer() { commandAnswer = nil }

    // MARK: On-device tasks

    func refreshPopoverBriefIfNeeded(
        ai: AIUsageSummary?,
        disk: StorageSnapshot,
        history: [HistoryPoint],
        force: Bool = false
    ) {
        guard isFeatureEnabled, !isPreview, !isGeneratingPopover else { return }
        let sys = SystemMonitorSnapshot.capture()
        let anomalies = LumenFacts.detectAnomalies(ai: ai, sys: sys, disk: disk, history: history)
        let stToday = ScreenTimeTracker.shared.usage(on: Date())
        let (fp, prompt) = LumenFacts.popoverBriefPrompt(ai: ai, sys: sys, screenTimeToday: stToday, disk: disk, anomalies: anomalies)
        let ttl: TimeInterval = anomalies.isEmpty ? 3600 : 1800

        if !force, let c = popoverCache, c.fingerprint == fp, Date().timeIntervalSince(c.date) < ttl {
            return
        }

        let topTone: AdaptiveTone = anomalies.contains(where: { $0.tone == .critical }) ? .critical : (anomalies.isEmpty ? .neutral : .warning)
        popoverBriefTone = topTone
        isGeneratingPopover = true

        Task {
            defer { isGeneratingPopover = false }
            do {
                let text = try await runner.generate(
                    instructions: "You write concise, plain-English macOS status lines using only the given figures. Never invent numbers.",
                    prompt: prompt,
                    temperature: 0.15,
                    maxTokens: 90
                )
                guard !text.isEmpty, isFeatureEnabled else { return }
                popoverBrief = text
                popoverCache = (fp, Date(), !anomalies.isEmpty)
            } catch {
                if popoverBrief == nil, let first = anomalies.first {
                    popoverBrief = "\(first.headline): \(first.detail)."
                }
            }
        }
    }

    func refreshAICoachIfNeeded(summary: AIUsageSummary, force: Bool = false) {
        guard isFeatureEnabled, !isPreview, !isGeneratingAICoach else { return }
        let spike = LumenFacts.findSpendSpike(in: summary)
        let (fp, prompt) = LumenFacts.aiCoachPrompt(summary: summary, spike: spike)
        if !force, let c = aiCoachCache, c.fingerprint == fp, Date().timeIntervalSince(c.date) < 3600 {
            return
        }

        isGeneratingAICoach = true
        Task {
            defer { isGeneratingAICoach = false }
            do {
                let text = try await runner.generate(
                    instructions: "You summarize AI coding tool metrics concisely and honestly. Cite only provided numbers. Avoid filler.",
                    prompt: prompt,
                    temperature: 0.2,
                    maxTokens: 140
                )
                guard !text.isEmpty, isFeatureEnabled else { return }
                aiCoachText = text
                aiCoachCache = (fp, Date())
            } catch {
                aiCoachText = "Couldn't generate an on-device brief right now."
            }
        }
    }

    func explainSpendSpike(summary: AIUsageSummary) {
        guard isFeatureEnabled, !isPreview, !isGeneratingSpendSpike,
              let spike = LumenFacts.findSpendSpike(in: summary) else { return }
        isGeneratingSpendSpike = true
        Task {
            defer { isGeneratingSpendSpike = false }
            do {
                let text = try await runner.generate(
                    instructions: "Explain cost spikes in plain English from the provided data only. Be honest when context is 7-day rather than single-day.",
                    prompt: LumenFacts.spendSpikePrompt(summary: summary, spike: spike),
                    temperature: 0.2,
                    maxTokens: 150
                )
                if !text.isEmpty { spendSpikeText = text }
            } catch {
                spendSpikeText = "Couldn't analyze that spend spike right now."
            }
        }
    }

    func diagnoseSystem(disk: StorageSnapshot) {
        guard isFeatureEnabled, !isPreview, !isDiagnosingSystem else { return }
        let sys = SystemMonitorSnapshot.capture()
        isDiagnosingSystem = true
        Task {
            defer { isDiagnosingSystem = false }
            do {
                let text = try await runner.generate(
                    instructions: "You triage macOS performance using Activity Monitor style facts. Give 2 concise sentences with one practical next step.",
                    prompt: LumenFacts.systemTriagePrompt(sys: sys, disk: disk),
                    temperature: 0.2,
                    maxTokens: 150
                )
                if !text.isEmpty { systemDiagnosis = text }
            } catch {
                systemDiagnosis = "Couldn't run an on-device system check right now."
            }
        }
    }

    func explainDiskDelta(snapshot: StorageSnapshot, history: [HistoryPoint]) {
        guard isFeatureEnabled, !isPreview, !isExplainingDiskDelta else { return }
        let summary = LumenFacts.diskDeltaSummary(snapshot: snapshot, history: history)
        isExplainingDiskDelta = true
        Task {
            defer { isExplainingDiskDelta = false }
            do {
                let text = try await runner.generate(
                    instructions: "Summarize why macOS free disk space changed in 2 concise sentences. Distinguish APFS snapshots and purgeable space when listed.",
                    prompt: summary,
                    temperature: 0.2,
                    maxTokens: 150
                )
                if !text.isEmpty { diskDeltaText = text }
            } catch {
                diskDeltaText = "Couldn't summarize the disk change right now."
            }
        }
    }

    func explainFolder(_ item: FolderItem) {
        guard isFeatureEnabled, !isPreview else { return }
        let key = "\(item.id):\(item.bytes)"
        if folderCacheKeys[item.id] == key, folderExplanations[item.id] != nil { return }
        guard !loadingFolderIDs.contains(item.id) else { return }

        loadingFolderIDs.insert(item.id)
        Task {
            defer { loadingFolderIDs.remove(item.id) }
            do {
                let text = try await runner.generate(
                    instructions: "Explain macOS folder paths clearly and cautiously in 2 short sentences. Never encourage blindly deleting app data.",
                    prompt: LumenFacts.folderExplainPrompt(item: item),
                    temperature: 0.2,
                    maxTokens: 130
                )
                if !text.isEmpty {
                    folderExplanations[item.id] = text
                    folderCacheKeys[item.id] = key
                }
            } catch {
                folderExplanations[item.id] = "Couldn't inspect this folder description right now."
            }
        }
    }

    func explainReclaimable(_ item: ReclaimableItem) {
        guard isFeatureEnabled, !isPreview else { return }
        let key = "\(item.id):\(item.bytes)"
        if reclaimCacheKeys[item.id] == key, reclaimExplanations[item.id] != nil { return }
        guard !loadingReclaimIDs.contains(item.id) else { return }

        loadingReclaimIDs.insert(item.id)
        Task {
            defer { loadingReclaimIDs.remove(item.id) }
            do {
                let text = try await runner.generate(
                    instructions: "Explain what this macOS cache or artifact is and whether clearing it is reversible. Keep it under 2 short sentences.",
                    prompt: LumenFacts.reclaimExplainPrompt(item: item),
                    temperature: 0.2,
                    maxTokens: 130
                )
                if !text.isEmpty {
                    reclaimExplanations[item.id] = text
                    reclaimCacheKeys[item.id] = key
                }
            } catch {
                reclaimExplanations[item.id] = "Couldn't generate a safety note right now."
            }
        }
    }

    func planCleanup(goal: String, reclaimables: [ReclaimableItem], freeBytes: Int64) {
        let trimmed = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isFeatureEnabled, !isPreview, !isPlanningCleanup, !trimmed.isEmpty, !reclaimables.isEmpty else { return }

        let validIDs = Set(reclaimables.map(\.id))
        isPlanningCleanup = true
        Task {
            defer { isPlanningCleanup = false }
            do {
                let raw = try await runner.generate(
                    instructions: "Select only existing cleanup IDs that best satisfy the user's storage goal and exclusions. Follow the exact two-line format.",
                    prompt: LumenFacts.goalCleanupPrompt(goal: trimmed, reclaimables: reclaimables, freeBytes: freeBytes),
                    temperature: 0.1,
                    maxTokens: 140
                )
                let parsed = LumenFacts.parseGoalCleanupSelection(raw, validIDs: validIDs)
                plannedReclaimIDs = parsed.ids
                plannedReclaimNote = parsed.note
            } catch {
                plannedReclaimIDs = []
                plannedReclaimNote = "Couldn't build a cleanup plan right now."
            }
        }
    }

    func draftStandup(ai: AIUsageSummary?) {
        guard isFeatureEnabled, !isPreview, !isDraftingStandup else { return }
        let now = Date()
        let tracker = ScreenTimeTracker.shared
        let today = tracker.usage(on: now)
        let week = tracker.usage(lastDays: 7)
        let slots = tracker.hourly(on: now)
        isDraftingStandup = true
        Task {
            defer { isDraftingStandup = false }
            do {
                let text = try await runner.generate(
                    instructions: "Draft a brief, factual 3-bullet daily recap using only the supplied local metadata. Do not fabricate tasks.",
                    prompt: LumenFacts.standupPrompt(ai: ai, todayApps: today, weekApps: week, hourlySlots: slots),
                    temperature: 0.25,
                    maxTokens: 180
                )
                if !text.isEmpty { standupDraft = text }
            } catch {
                standupDraft = "Couldn't draft a recap right now."
            }
        }
    }

    func handleCommandOrQuestion(
        _ rawQuery: String,
        ai: AIUsageSummary?,
        disk: StorageSnapshot,
        history: [HistoryPoint]
    ) async -> ParsedLumenCommand {
        commandAnswer = nil
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return ParsedLumenCommand(section: nil, hogFilterRaw: nil, action: nil, isQuestion: false)
        }

        if let fast = LumenFacts.parseCommandFast(query), !fast.isQuestion {
            return fast
        }

        guard isFeatureEnabled, !isPreview else {
            return LumenFacts.parseCommandFast(query) ?? ParsedLumenCommand(section: nil, hogFilterRaw: nil, action: nil, isQuestion: true)
        }

        isRunningCommand = true
        defer { isRunningCommand = false }

        let sys = SystemMonitorSnapshot.capture()
        let tracker = ScreenTimeTracker.shared
        let now = Date()
        let ctx = LumenFacts.qaContext(
            ai: ai,
            sys: sys,
            screenTimeToday: tracker.usage(on: now),
            screenTimeWeek: tracker.usage(lastDays: 7),
            disk: disk,
            history: history
        )

        let prompt = """
        Answer the user's question strictly using the snapshot below in 1-2 short sentences. If they are only asking to navigate to a screen, reply with ROUTE:<ai|system|screenTime|overview|hogs|reclaim|settings>.
        Question: \(query)

        Snapshot:
        \(ctx)
        """

        do {
            let text = try await runner.generate(
                instructions: "Answer questions about this Mac strictly from the provided snapshot. Never invent numbers.",
                prompt: prompt,
                temperature: 0.15,
                maxTokens: 150
            )
            let upper = text.uppercased()
            if upper.hasPrefix("ROUTE:") {
                let raw = String(text.dropFirst(6)).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if let match = LumenSectionID.allCases.first(where: { $0.rawValue.lowercased() == raw }) {
                    return ParsedLumenCommand(section: match, hogFilterRaw: nil, action: nil, isQuestion: false)
                }
            }
            commandAnswer = text.isEmpty ? "No matching details in the current snapshot." : text
        } catch {
            commandAnswer = "Couldn't answer that right now."
        }
        return ParsedLumenCommand(section: nil, hogFilterRaw: nil, action: nil, isQuestion: true)
    }
}
