import Foundation

/// Synthetic AI and system data for screenshots. No personal paths, projects or hosts.
enum DemoAI {
    private static func totals(input: Int64, cached: Int64, write: Int64 = 0, output: Int64, calls: Int, cost: Double, tps: Double, unpriced: Int64 = 0) -> AITokenTotals {
        var t = AITokenTotals()
        t.input = input; t.cacheRead = cached; t.cacheWrite = write; t.output = output; t.calls = calls
        t.cost = cost; t.unpricedTokens = unpriced
        t.genOutput = output; t.genSeconds = tps > 0 ? Double(output) / tps : 0
        return t
    }

    static func summary(now: Date = Date()) -> AIUsageSummary {
        let cal = Calendar.current
        var claude = AIProviderSummary(provider: .claude, hasData: true)
        claude.today = totals(input: 41_000, cached: 18_400_000, write: 620_000, output: 96_000, calls: 212, cost: 14.82, tps: 84)
        claude.last24h = totals(input: 60_000, cached: 26_000_000, write: 900_000, output: 140_000, calls: 300, cost: 20.4, tps: 86)
        claude.week = totals(input: 380_000, cached: 140_000_000, write: 5_800_000, output: 980_000, calls: 2_140, cost: 118.6, tps: 81)
        claude.month = totals(input: 1_400_000, cached: 520_000_000, write: 21_000_000, output: 3_600_000, calls: 8_300, cost: 431.2, tps: 80)
        claude.sessionsToday = 6; claude.lastActive = now.addingTimeInterval(-240); claude.lastCallTokensPerSecond = 92
        claude.models = [AIModelStat(model: "claude-opus-5-6", totals: claude.week),
                         AIModelStat(model: "claude-haiku-5-5", totals: totals(input: 40_000, cached: 1_900_000, output: 30_000, calls: 120, cost: 0.42, tps: 248))]

        var codex = AIProviderSummary(provider: .codex, hasData: true)
        codex.today = totals(input: 52_000, cached: 3_100_000, output: 21_000, calls: 48, cost: 2.31, tps: 41)
        codex.last24h = codex.today
        codex.week = totals(input: 310_000, cached: 19_000_000, output: 130_000, calls: 290, cost: 13.9, tps: 38)
        codex.month = totals(input: 1_100_000, cached: 66_000_000, output: 450_000, calls: 1_020, cost: 48.7, tps: 37)
        codex.sessionsToday = 2; codex.lastActive = now.addingTimeInterval(-3_100); codex.lastCallTokensPerSecond = 44
        codex.limits = AIRateLimits(capturedAt: now.addingTimeInterval(-600),
                                    primary: AIRateWindow(usedPercent: 34, windowMinutes: 300, resetsAt: now.addingTimeInterval(2 * 3600 + 900)),
                                    secondary: AIRateWindow(usedPercent: 52, windowMinutes: 10080, resetsAt: now.addingTimeInterval(3 * 86_400)),
                                    plan: "pro", source: "Codex logs")
        codex.models = [AIModelStat(model: "gpt-6.3-astra", totals: codex.week)]

        var ag = AIProviderSummary(provider: .antigravity, hasData: true)
        ag.today = totals(input: 820_000, cached: 6_400_000, output: 160_000, calls: 96, cost: 3.94, tps: 268)
        ag.last24h = ag.today
        ag.week = totals(input: 5_200_000, cached: 41_000_000, output: 980_000, calls: 610, cost: 24.6, tps: 274, unpriced: 3_000_000)
        ag.month = totals(input: 19_000_000, cached: 150_000_000, output: 3_500_000, calls: 2_250, cost: 88.1, tps: 271, unpriced: 11_000_000)
        ag.sessionsToday = 3; ag.lastActive = now.addingTimeInterval(-1_500); ag.lastCallTokensPerSecond = 301
        ag.models = [AIModelStat(model: "Gemini Hydrogen (High)", totals: ag.week),
                     AIModelStat(model: "Claude Sonnet 5.5 (Medium)", totals: totals(input: 90_000, cached: 1_200_000, output: 60_000, calls: 40, cost: 1.12, tps: 176))]

        var kiro = AIProviderSummary(provider: .kiro, hasData: true)
        kiro.today = totals(input: 0, cached: 0, output: 0, calls: 14, cost: 0.62, tps: 0); kiro.today.credits = 31
        kiro.last24h = kiro.today
        kiro.week = totals(input: 0, cached: 0, output: 0, calls: 70, cost: 3.1, tps: 0); kiro.week.credits = 155
        kiro.month = totals(input: 0, cached: 0, output: 0, calls: 240, cost: 10.4, tps: 0); kiro.month.credits = 520
        kiro.sessionsToday = 1; kiro.lastActive = now.addingTimeInterval(-7_200)
        kiro.models = [AIModelStat(model: "auto", totals: kiro.week)]

        let providers = [claude, codex, ag, kiro, AIProviderSummary(provider: .opencode, hasData: false)]

        let dayStart = cal.startOfDay(for: now)
        let dailyCost: [AIProvider: [Double]] = [
            .claude: [9, 12, 6, 0, 14, 18, 11, 16, 21, 8, 13, 19, 17, 14.8],
            .codex: [1, 2, 0, 0, 3, 1, 2, 4, 1, 0, 2, 3, 2, 2.3],
            .antigravity: [2, 0, 4, 1, 3, 5, 2, 6, 3, 2, 4, 3, 5, 3.9],
            .kiro: [0, 0.4, 0.5, 0, 0.3, 0.6, 0.2, 0.5, 0.4, 0, 0.6, 0.5, 0.4, 0.6],
        ]
        var daily: [AIDailyPoint] = []
        for p in AIProvider.allCases {
            for i in 0..<14 {
                let day = cal.date(byAdding: .day, value: i - 13, to: dayStart)!
                let c = dailyCost[p]?[i] ?? 0
                daily.append(AIDailyPoint(day: day, provider: p, tokens: Int64(c * 1_200_000), output: Int64(c * 8_000), cost: c))
            }
        }
        let hourStart = floor(now.timeIntervalSince1970 / 3600) * 3600 - 23 * 3600
        var hourly: [AIHourlyPoint] = []
        let speeds: [AIProvider: (Double, Double)] = [.claude: (82, 9), .codex: (39, 6), .antigravity: (265, 35)]
        for p in AIProvider.allCases {
            for i in 0..<24 {
                let hour = Date(timeIntervalSince1970: hourStart + Double(i) * 3600)
                let active = (8...23).contains(cal.component(.hour, from: hour)) || i > 20
                var tps: Double? = nil
                if let (base, amp) = speeds[p], active {
                    tps = base + amp * sin(Double(i) * 0.7 + Double(p.rawValue.count))
                }
                hourly.append(AIHourlyPoint(hour: hour, provider: p, output: tps == nil ? 0 : 4_000, tokensPerSecond: tps))
            }
        }
        func project(_ p: AIProvider, _ name: String, _ cost: Double, _ ago: Double) -> AIProjectStat {
            AIProjectStat(provider: p, name: name, totals: totals(input: 0, cached: Int64(cost * 1_100_000), output: Int64(cost * 9_000), calls: Int(cost * 12), cost: cost, tps: 0),
                          lastActive: now.addingTimeInterval(-ago))
        }
        let projects = [project(.claude, "web-app", 52.4, 300), project(.claude, "api-server", 31.8, 4_000), project(.antigravity, "design-system", 14.2, 1_500),
                        project(.codex, "ios-client", 9.6, 3_100), project(.claude, "infra", 7.9, 26_000), project(.antigravity, "docs-site", 6.1, 50_000),
                        project(.codex, "data-pipeline", 4.3, 90_000), project(.kiro, "billing", 3.1, 7_200)]
        func source(_ p: AIProvider, _ name: String, host: String, local: Bool, week: AITokenTotals) -> AISourceStat {
            var s = AISourceStat(host: host, isLocal: local, provider: p, source: name)
            s.week = week; s.today = week
            return s
        }
        let sources = [source(.claude, "~/.claude", host: "MacBook Pro", local: true, week: claude.week),
                       source(.antigravity, "Antigravity", host: "MacBook Pro", local: true, week: ag.week),
                       source(.codex, "Codex", host: "MacBook Pro", local: true, week: codex.week),
                       source(.claude, "~/.claude", host: "Mac mini", local: false, week: totals(input: 90_000, cached: 30_000_000, output: 210_000, calls: 480, cost: 24.2, tps: 80))]
        return AIUsageSummary(generatedAt: now, providers: providers, daily: daily, hourly: hourly, projects: projects, sources: sources,
                              syncStatus: "Synced with Mac mini (4m ago)", scanSeconds: 1.6, filesIndexed: 1_240)
    }

    @MainActor
    static func injectSystem() {
        let n = SystemMonitor.historyLength
        let cpu = (0..<n).map { 18 + 9 * sin(Double($0) * 0.35) + Double(($0 * 7) % 5) }
        let mem = (0..<n).map { 71 + 2 * sin(Double($0) * 0.12) }
        let down = (0..<n).map { 1_400_000 + 900_000 * max(0, sin(Double($0) * 0.4)) }
        let up = (0..<n).map { 180_000 + 120_000 * max(0, sin(Double($0) * 0.3 + 1)) }
        let apps = [
            AppResourceSample(name: "Safari", cpuPercent: 6.2, memoryBytes: 2_100_000_000, processCount: 22, aiProvider: nil, bundlePath: "/Applications/Safari.app"),
            AppResourceSample(name: "Claude", cpuPercent: 3.1, memoryBytes: 1_250_000_000, processCount: 14, aiProvider: .claude, bundlePath: "/Applications/Claude.app"),
            AppResourceSample(name: "Antigravity", cpuPercent: 11.4, memoryBytes: 1_020_000_000, processCount: 16, aiProvider: .antigravity, bundlePath: "/Applications/Antigravity.app"),
            AppResourceSample(name: "Xcode", cpuPercent: 2.4, memoryBytes: 940_000_000, processCount: 6, aiProvider: nil, bundlePath: "/Applications/Xcode.app"),
            AppResourceSample(name: "Codex", cpuPercent: 0.8, memoryBytes: 410_000_000, processCount: 9, aiProvider: .codex, bundlePath: "/Applications/Codex.app"),
            AppResourceSample(name: "Slack", cpuPercent: 0.6, memoryBytes: 360_000_000, processCount: 7, aiProvider: nil, bundlePath: "/Applications/Slack.app"),
            AppResourceSample(name: "Claude Code (CLI)", cpuPercent: 1.9, memoryBytes: 220_000_000, processCount: 2, aiProvider: .claude),
            AppResourceSample(name: "Finder", cpuPercent: 0.2, memoryBytes: 150_000_000, processCount: 1, aiProvider: nil, bundlePath: "/System/Library/CoreServices/Finder.app"),
            AppResourceSample(name: "Lumen", cpuPercent: 0.3, memoryBytes: 41_000_000, processCount: 1, aiProvider: nil, bundlePath: "/Applications/Lumen.app"),
        ]
        SystemMonitor.shared.injectPreview(cpu: cpu, memory: mem, used: 12_300_000_000, app: 6_900_000_000, wired: 2_800_000_000,
                                           compressed: 2_600_000_000, cached: 3_100_000_000, swap: 1_200_000_000, swapTotal: 3_200_000_000,
                                           down: down, up: up, apps: apps)
    }

    @MainActor
    static func injectScreenTime() {
        var store = ScreenTimeTracker.Store()
        let apps: [(String, String, Double)] = [
            ("com.apple.dt.Xcode", "Xcode", 3.1), ("com.apple.Safari", "Safari", 2.2), ("com.anthropic.claudefordesktop", "Claude", 1.6),
            ("com.google.antigravity", "Antigravity", 1.3), ("com.tinyspeck.slackmacgap", "Slack", 0.8), ("com.apple.Terminal", "Terminal", 0.7),
            ("com.apple.finder", "Finder", 0.3), ("com.apple.mail", "Mail", 0.25), ("com.apple.Notes", "Notes", 0.15),
        ]
        let factors: [Double] = [0.9, 1.1, 0.7, 0.3, 1.0, 1.2, 0.8]
        for i in 0..<7 {
            let day = ScreenTimeTracker.dayKey(Date().addingTimeInterval(-Double(i) * 86_400))
            for (id, name, h) in apps {
                store.days[day, default: [:]][id] = h * 3600 * (i == 0 ? 0.72 : factors[i])
                store.names[id] = name
            }
        }
        let shape: [Double] = [0,0,0,0,0,0,0,0.1,0.5,0.85,0.9,0.75,0.4,0.7,0.95,0.9,0.8,0.6,0.3,0.45,0.55,0.35,0.1,0]
        store.hours[ScreenTimeTracker.dayKey(Date())] = shape.map { $0 * 3600 }
        store.ignored = ["com.apple.Music"]
        store.names["com.apple.Music"] = "Music"
        ScreenTimeTracker.shared.injectPreview(store)
    }
}
