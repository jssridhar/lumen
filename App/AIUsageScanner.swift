import Foundation
import SQLite3

// MARK: - Providers

enum AIProvider: String, Codable, CaseIterable, Identifiable, Sendable {
    case claude
    case codex
    case antigravity
    case kiro
    case opencode

    var id: String { rawValue }

    var title: String {
        switch self {
        case .claude:      return "Claude"
        case .codex:       return "Codex"
        case .antigravity: return "Antigravity"
        case .kiro:        return "Kiro"
        case .opencode:    return "OpenCode"
        }
    }

    var subtitle: String {
        switch self {
        case .claude:      return "Claude Code · CLI, Desktop & Cowork"
        case .codex:       return "Codex CLI & app"
        case .antigravity: return "Antigravity agent"
        case .kiro:        return "Kiro CLI (credits)"
        case .opencode:    return "OpenCode"
        }
    }

    var symbol: String {
        switch self {
        case .claude:      return "sparkle"
        case .codex:       return "chevron.left.forwardslash.chevron.right"
        case .antigravity: return "atom"
        case .kiro:        return "wand.and.stars"
        case .opencode:    return "terminal"
        }
    }

    var tone: AdaptiveTone {
        switch self {
        case .claude:      return .warning
        case .codex:       return .info
        case .antigravity: return .violet
        case .kiro:        return .teal
        case .opencode:    return .pink
        }
    }
}

// MARK: - Cached per-file records

/// One model call, packed into 88 bytes. Optional fields use sentinels (0 or NaN) so the struct stays
/// trivially copyable and can be written to disk as raw bytes.
struct AIUsageEvent: Sendable {
    var t: Double   // unix seconds
    var k: UInt64   // dedupe key
    var i: Int64    // uncached input tokens
    var cr: Int64   // cache read tokens
    var cw: Int64   // cache write tokens
    var o: Int64    // output tokens (incl. reasoning)
    private var _cw1: Int64 = 0
    private var _usd: Double = .nan
    private var _d: Float = 0
    private var _c: Float = 0
    private var _n: UInt32 = 0
    private var _m: Int32 = 0
    private var _p: Int32 = -1

    init(t: Double, k: UInt64, m: Int, p: Int, i: Int64, cr: Int64, cw: Int64, o: Int64, d: Double,
         n: Int? = nil, cw1: Int64? = nil, c: Double? = nil, usd: Double? = nil) {
        self.t = t; self.k = k; self.i = i; self.cr = cr; self.cw = cw; self.o = o
        self.m = m; self.p = p; self.d = d; self.n = n; self.cw1 = cw1; self.c = c; self.usd = usd
    }

    /// Index into AIFileRecord.models.
    var m: Int { get { Int(_m) } set { _m = Int32(clamping: newValue) } }
    /// Index into AIFileRecord.projects, -1 = none.
    var p: Int { get { Int(_p) } set { _p = Int32(clamping: newValue) } }
    /// Seconds from request to last streamed chunk, 0 = unknown.
    var d: Double { get { Double(_d) } set { _d = Float(newValue) } }
    /// Calls this event stands for (synced hourly buckets); nil = 1.
    var n: Int? { get { _n == 0 ? nil : Int(_n) } set { _n = newValue.map { UInt32(clamping: $0) } ?? 0 } }
    /// Part of cw written to Anthropic's 1-hour cache (billed higher).
    var cw1: Int64? { get { _cw1 == 0 ? nil : _cw1 } set { _cw1 = newValue ?? 0 } }
    /// Kiro credits.
    var c: Double? { get { _c == 0 ? nil : Double(_c) } set { _c = Float(newValue ?? 0) } }
    /// Cost reported by the tool itself (OpenCode, Kiro, synced buckets).
    var usd: Double? { get { _usd.isNaN ? nil : _usd } set { _usd = newValue ?? .nan } }
}

/// Only used for the small multi-Mac sync export; the local cache stores events as raw bytes.
extension AIUsageEvent: Codable {
    private enum CodingKeys: String, CodingKey { case t, k, m, p, i, cr, cw, o, d, n, cw1, c, usd }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            t: try c.decode(Double.self, forKey: .t), k: try c.decode(UInt64.self, forKey: .k),
            m: try c.decode(Int.self, forKey: .m), p: try c.decode(Int.self, forKey: .p),
            i: try c.decode(Int64.self, forKey: .i), cr: try c.decode(Int64.self, forKey: .cr),
            cw: try c.decode(Int64.self, forKey: .cw), o: try c.decode(Int64.self, forKey: .o),
            d: try c.decode(Double.self, forKey: .d),
            n: try c.decodeIfPresent(Int.self, forKey: .n), cw1: try c.decodeIfPresent(Int64.self, forKey: .cw1),
            c: try c.decodeIfPresent(Double.self, forKey: .c), usd: try c.decodeIfPresent(Double.self, forKey: .usd)
        )
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(t, forKey: .t); try c.encode(k, forKey: .k); try c.encode(m, forKey: .m); try c.encode(p, forKey: .p)
        try c.encode(i, forKey: .i); try c.encode(cr, forKey: .cr); try c.encode(cw, forKey: .cw); try c.encode(o, forKey: .o)
        try c.encode(d, forKey: .d)
        try c.encodeIfPresent(n, forKey: .n); try c.encodeIfPresent(cw1, forKey: .cw1)
        try c.encodeIfPresent(self.c, forKey: .c); try c.encodeIfPresent(usd, forKey: .usd)
    }
}

struct AIRateWindow: Codable, Sendable {
    var usedPercent: Double
    var windowMinutes: Int
    var resetsAt: Date?
}

struct AIRateLimits: Codable, Sendable {
    var capturedAt: Date
    var primary: AIRateWindow?
    var secondary: AIRateWindow?
    var plan: String?
    var source: String
}

struct AIFileRecord: Codable, Sendable {
    var provider: AIProvider
    var source: String? = nil  // e.g. "~/.claude", "Cowork", nil = provider default
    var host: String? = nil    // nil = this Mac
    var size: Int64
    var mtime: Double
    var models: [String]
    var projects: [String]
    var events: [AIUsageEvent]
    var rateLimits: AIRateLimits?
    /// Claude transcripts are append-only: bytes already parsed and the last prompt time, so a grown file resumes.
    var parsedBytes: Int64 = 0
    var lastInputTs: Double? = nil
}

struct AIUsageCache {
    static let currentVersion = 6
    var version: Int = AIUsageCache.currentVersion
    var files: [String: AIFileRecord] = [:]
    /// Antigravity stores a numeric model enum per call; display names come from gen_metadata.
    var antigravityModelNames: [String: String] = [:]
    /// Model IDs (e.g. "gemini-4-neon") for the same enums, used for pricing.
    var antigravityModelIDs: [String: String] = [:]
    var dirty = false
}

// MARK: - Summary models (what the UI reads)

struct AITokenTotals: Sendable {
    var input: Int64 = 0
    var cacheRead: Int64 = 0
    var cacheWrite: Int64 = 0
    var output: Int64 = 0
    var calls: Int = 0
    var genOutput: Int64 = 0
    var genSeconds: Double = 0
    var cost: Double = 0
    var credits: Double = 0
    /// Tokens for models with no known price (e.g. Antigravity's Gemini models).
    var unpricedTokens: Int64 = 0

    var total: Int64 { input + cacheRead + cacheWrite + output }
    /// Tokens that were not served from cache.
    var fresh: Int64 { input + cacheWrite + output }
    var tokensPerSecond: Double? { genSeconds >= 1 && genOutput > 0 ? Double(genOutput) / genSeconds : nil }

    mutating func add(_ e: AIUsageEvent, cost: Double?) {
        if let cost { self.cost += cost } else { unpricedTokens += e.i + e.cr + e.cw + e.o }
        credits += e.c ?? 0
        input += e.i
        cacheRead += e.cr
        cacheWrite += e.cw
        output += e.o
        calls += e.n ?? 1
        if e.d >= 0.3 && e.o > 0 {
            genOutput += e.o
            genSeconds += e.d
        }
    }
}

struct AIModelStat: Identifiable, Sendable {
    var id: String { model }
    let model: String
    var totals: AITokenTotals
}

struct AIProjectStat: Identifiable, Sendable {
    var id: String { "\(provider.rawValue):\(name)" }
    let provider: AIProvider
    let name: String
    var totals: AITokenTotals
    var lastActive: Date
}

struct AISourceStat: Identifiable, Sendable {
    var id: String { "\(host)|\(provider.rawValue)|\(source)" }
    let host: String
    let isLocal: Bool
    let provider: AIProvider
    let source: String
    var today = AITokenTotals()
    var week = AITokenTotals()
    var lastActive: Date?
}

struct AIDailyPoint: Identifiable, Sendable {
    var id: String { "\(provider.rawValue)-\(day.timeIntervalSince1970)" }
    let day: Date
    let provider: AIProvider
    let tokens: Int64
    let output: Int64
    let cost: Double
}

struct AIHourlyPoint: Identifiable, Sendable {
    var id: String { "\(provider.rawValue)-\(hour.timeIntervalSince1970)" }
    let hour: Date
    let provider: AIProvider
    let output: Int64
    let tokensPerSecond: Double?
}

struct AIProviderSummary: Identifiable, Sendable {
    var id: String { provider.rawValue }
    let provider: AIProvider
    var hasData: Bool
    var today = AITokenTotals()
    var last24h = AITokenTotals()
    var week = AITokenTotals()
    var month = AITokenTotals()
    var sessionsToday = 0
    var sessionsWeek = 0
    var lastActive: Date?
    var lastCallTokensPerSecond: Double?
    var models: [AIModelStat] = []   // last 7 days
    var limits: AIRateLimits?
}

struct AIUsageSummary: Sendable {
    var generatedAt: Date
    var providers: [AIProviderSummary]
    var daily: [AIDailyPoint]      // last 14 days
    var hourly: [AIHourlyPoint]    // last 24 hours
    var projects: [AIProjectStat]  // last 7 days
    var sources: [AISourceStat]    // per machine and per log source
    var syncStatus: String?
    var scanSeconds: Double
    var filesIndexed: Int

    func provider(_ p: AIProvider) -> AIProviderSummary? { providers.first { $0.provider == p } }

    var allToday: AITokenTotals {
        var t = AITokenTotals()
        for p in providers {
            t.input += p.today.input; t.cacheRead += p.today.cacheRead; t.cacheWrite += p.today.cacheWrite
            t.output += p.today.output; t.calls += p.today.calls
            t.genOutput += p.today.genOutput; t.genSeconds += p.today.genSeconds
            t.cost += p.today.cost; t.credits += p.today.credits; t.unpricedTokens += p.today.unpricedTokens
        }
        return t
    }
}

// MARK: - Scanner

/// Reads local logs written by Claude Code, Codex and Antigravity. Read-only, no network.
enum AIUsageScanner {
    static let windowDays = 30
    private static let maxGenSeconds: Double = 900

    private struct Candidate {
        let path: String
        let provider: AIProvider
        let source: String
        let size: Int64
        let mtime: Double
    }

    static var cacheURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("app.uselumen.lumen", isDirectory: true).appendingPathComponent("ai-usage-cache.json")
    }

    static func run(now: Date = Date(), syncFolder: URL? = nil, progress: @escaping @Sendable (String) -> Void) -> AIUsageSummary {
        let started = Date()
        var cache = loadCache()
        let cutoff = now.addingTimeInterval(-Double(windowDays) * 86_400).timeIntervalSince1970
        let candidates = discover(cutoff: cutoff)

        var seen = Set<String>()
        var lastProgress = Date.distantPast
        for (idx, c) in candidates.enumerated() {
            seen.insert(c.path)
            if let rec = cache.files[c.path], rec.size == c.size, rec.mtime == c.mtime { continue }
            if Date().timeIntervalSince(lastProgress) > 0.4 {
                progress("Indexing \(c.provider.title) logs… \(idx + 1)/\(candidates.count)")
                lastProgress = Date()
            }
            let parsed: AIFileRecord?
            switch c.provider {
            case .claude:
                let previous = cache.files[c.path]
                let canResume = previous.map { $0.parsedBytes > 0 && c.size >= $0.parsedBytes } ?? false
                parsed = parseClaude(path: c.path, resume: canResume ? previous : nil)
            case .codex:       parsed = parseCodex(path: c.path)
            case .antigravity: parsed = parseAntigravity(path: c.path, modelNames: &cache.antigravityModelNames, modelIDs: &cache.antigravityModelIDs)
            case .kiro:        parsed = parseKiro(path: c.path)
            case .opencode:    parsed = parseOpenCode(path: c.path, cutoff: cutoff)
            }
            var rec = parsed ?? AIFileRecord(provider: c.provider, size: 0, mtime: 0, models: [], projects: [], events: [], rateLimits: nil)
            rec.size = c.size
            rec.mtime = c.mtime
            rec.source = c.source
            cache.files[c.path] = rec
            cache.dirty = true
        }
        let changed = cache.files.count != seen.count || cache.dirty
        cache.files = cache.files.filter { seen.contains($0.key) }
        if changed { saveCache(cache) }

        var merged = cache
        var syncStatus: String?
        if let syncFolder {
            syncStatus = AIUsageSync.exchange(cache: cache, folder: syncFolder, now: now, into: &merged)
        }
        var summary = summarize(cache: merged, now: now)
        summary.syncStatus = syncStatus
        summary.scanSeconds = Date().timeIntervalSince(started)
        summary.filesIndexed = candidates.count
        return summary
    }

    /// Hands freed heap pages back to macOS so the app's footprint drops after a scan.
    static func releaseMemory() {
        malloc_zone_pressure_relief(nil, 0)
    }

    // MARK: Discovery

    private static func discover(cutoff: Double) -> [Candidate] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        var out: [Candidate] = []

        func walk(_ root: String, provider: AIProvider, source: String, ext: String, mustContain: String? = nil) {
            guard fm.fileExists(atPath: root) else { return }
            let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
            guard let en = fm.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: keys) else { return }
            for case let url as URL in en {
                guard url.pathExtension == ext else { continue }
                if let mustContain, !url.path.contains(mustContain) { continue }
                guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
                let mtime = v.contentModificationDate?.timeIntervalSince1970 ?? 0
                guard mtime >= cutoff else { continue }
                out.append(Candidate(path: url.path, provider: provider, source: source, size: Int64(v.fileSize ?? 0), mtime: mtime))
            }
        }

        // Claude Code (CLI and the Desktop app's Code tab both write here), plus Cowork sandboxes.
        // Any ~/.claude* dir with a projects folder counts, so accounts split with CLAUDE_CONFIG_DIR show separately.
        let homeEntries = (try? fm.contentsOfDirectory(atPath: home)) ?? []
        for name in homeEntries.sorted() where name.hasPrefix(".claude") {
            walk("\(home)/\(name)/projects", provider: .claude, source: "~/\(name)", ext: "jsonl")
        }
        walk("\(home)/.config/claude/projects", provider: .claude, source: "~/.config/claude", ext: "jsonl")
        for app in ["Claude", "Claude-3p"] {
            walk("\(home)/Library/Application Support/\(app)/local-agent-mode-sessions", provider: .claude,
                 source: app == "Claude" ? "Cowork" : "Cowork (3p)", ext: "jsonl", mustContain: "/.claude/projects/")
        }

        // Codex
        let codexHome = ProcessInfo.processInfo.environment["CODEX_HOME"] ?? "\(home)/.codex"
        walk("\(codexHome)/sessions", provider: .codex, source: "Codex", ext: "jsonl")
        walk("\(codexHome)/archived_sessions", provider: .codex, source: "Codex", ext: "jsonl")

        // Kiro CLI: one JSON file per session with per-turn credit metering.
        walk("\(home)/.kiro/sessions/cli", provider: .kiro, source: "Kiro CLI", ext: "json")

        // OpenCode: a single SQLite DB.
        let ocDB = "\(home)/.local/share/opencode/opencode.db"
        if fm.fileExists(atPath: ocDB) {
            var size: Int64 = 0
            var mtime: Double = 0
            for p in [ocDB, ocDB + "-wal"] {
                if let a = try? fm.attributesOfItem(atPath: p) {
                    size += (a[.size] as? NSNumber)?.int64Value ?? 0
                    mtime = max(mtime, (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)
                }
            }
            if mtime >= cutoff { out.append(Candidate(path: ocDB, provider: .opencode, source: "OpenCode", size: size, mtime: mtime)) }
        }

        // Antigravity: one SQLite DB per conversation. Writes land in the -wal file first.
        for dir in ["\(home)/.gemini/antigravity/conversations", "\(home)/.gemini/antigravity-ide/conversations"] {
            guard let names = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for name in names where name.hasSuffix(".db") {
                let path = "\(dir)/\(name)"
                var size: Int64 = 0
                var mtime: Double = 0
                for p in [path, path + "-wal"] {
                    if let a = try? fm.attributesOfItem(atPath: p) {
                        size += (a[.size] as? NSNumber)?.int64Value ?? 0
                        mtime = max(mtime, (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)
                    }
                }
                guard mtime >= cutoff else { continue }
                out.append(Candidate(path: path, provider: .antigravity, source: "Antigravity", size: size, mtime: mtime))
            }
        }
        return out
    }

    // MARK: Claude Code

    private static func parseClaude(path: String, resume: AIFileRecord?) -> AIFileRecord? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped) else { return nil }
        var rec = resume ?? AIFileRecord(provider: .claude, size: 0, mtime: 0, models: [], projects: [], events: [], rateLimits: nil)
        var modelIdx = Dictionary(rec.models.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        var projectIdx = Dictionary(rec.projects.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        var eventByKey = Dictionary(rec.events.enumerated().map { ($1.k, $0) }, uniquingKeysWith: { a, _ in a })
        var startByKey: [UInt64: Double] = [:]
        var lastInputTs = rec.lastInputTs

        let consumed = forEachLine(data, from: Int(rec.parsedBytes)) { line in
            let isAssistant = Bytes.contains(line, "\"usage\"") && Bytes.contains(line, "\"type\":\"assistant\"")
            if !isAssistant {
                // Prompts and tool results only matter for their timestamp; skip the (often huge) JSON parse.
                if Bytes.contains(line, "\"type\":\"user\""), let ts = Bytes.timestamp(in: line, last: true) {
                    lastInputTs = ts
                }
                return
            }
            guard let obj = Bytes.json(line) else { return }
            if obj["type"] as? String == "user" {
                if let ts = (obj["timestamp"] as? String).flatMap(parseISO8601) { lastInputTs = ts }
                return
            }
            guard obj["type"] as? String == "assistant",
                  let msg = obj["message"] as? [String: Any],
                  let usage = msg["usage"] as? [String: Any],
                  let ts = (obj["timestamp"] as? String).flatMap(parseISO8601) else { return }
            let model = msg["model"] as? String ?? "unknown"
            if model == "<synthetic>" { return }
            let key = fnv1a("\(msg["id"] as? String ?? ""):\(obj["requestId"] as? String ?? "")")
            let output = int64(usage["output_tokens"])
            let cw1h = int64((usage["cache_creation"] as? [String: Any])?["ephemeral_1h_input_tokens"])

            // A single response is streamed as several lines that repeat the usage block.
            if let existing = eventByKey[key] {
                rec.events[existing].o = max(rec.events[existing].o, output)
                if let start = startByKey[key] {
                    let d = ts - start
                    if d > 0 && d <= maxGenSeconds { rec.events[existing].d = d }
                }
                return
            }

            let m: Int
            if let idx = modelIdx[model] { m = idx } else { m = rec.models.count; rec.models.append(model); modelIdx[model] = m }
            var p = -1
            if let cwd = obj["cwd"] as? String, !cwd.isEmpty {
                let name = projectName(cwd)
                if let idx = projectIdx[name] { p = idx } else { p = rec.projects.count; rec.projects.append(name); projectIdx[name] = p }
            }
            var d: Double = 0
            if let start = lastInputTs {
                startByKey[key] = start
                let dd = ts - start
                if dd > 0 && dd <= maxGenSeconds { d = dd }
            }
            eventByKey[key] = rec.events.count
            rec.events.append(AIUsageEvent(
                t: ts, k: key, m: m, p: p,
                i: int64(usage["input_tokens"]),
                cr: int64(usage["cache_read_input_tokens"]),
                cw: int64(usage["cache_creation_input_tokens"]),
                o: output, d: d, cw1: cw1h > 0 ? cw1h : nil
            ))
        }
        rec.parsedBytes = Int64(consumed)
        rec.lastInputTs = lastInputTs
        return rec
    }

    // MARK: Codex

    private static func parseCodex(path: String) -> AIFileRecord? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped) else { return nil }
        var rec = AIFileRecord(provider: .codex, size: 0, mtime: 0, models: [], projects: [], events: [], rateLimits: nil)
        let fileKey = (path as NSString).lastPathComponent
        // Newer Codex builds write one token_usage_record per response. Older ones only have cumulative token_count events.
        let hasRecords = data.range(of: Data("\"token_usage_record\"".utf8)) != nil
        var model = "unknown"
        var p = -1
        var lastInputTs: Double?
        var prevTotal: [String: Int64]?
        var seenResponses = Set<String>()
        var modelIdx: [String: Int] = [:]

        func modelIndex(_ name: String) -> Int {
            if let idx = modelIdx[name] { return idx }
            let idx = rec.models.count
            rec.models.append(name)
            modelIdx[name] = idx
            return idx
        }
        func setProject(_ cwd: String?) {
            guard let cwd, !cwd.isEmpty else { return }
            let name = projectName(cwd)
            if let idx = rec.projects.firstIndex(of: name) { p = idx } else { p = rec.projects.count; rec.projects.append(name) }
        }
        func duration(_ ts: Double) -> Double {
            guard let start = lastInputTs else { return 0 }
            let d = ts - start
            return (d > 0 && d <= maxGenSeconds) ? d : 0
        }

        forEachLine(data, from: 0) { line in
            // Codex lines start with {"timestamp":...}. Inputs only matter for their time.
            let isInput = Bytes.contains(line, "\"function_call_output\"") || Bytes.contains(line, "\"custom_tool_call_output\"")
                || Bytes.contains(line, "\"user_message\"") || Bytes.contains(line, "\"task_started\"")
                || (Bytes.contains(line, "\"response_item\"") && Bytes.contains(line, "\"role\":\"user\""))
            let needsJSON = Bytes.contains(line, "\"token_usage_record\"") || Bytes.contains(line, "\"token_count\"")
                || Bytes.contains(line, "\"session_meta\"") || Bytes.contains(line, "\"turn_context\"")
            if isInput && !needsJSON {
                if let ts = Bytes.timestamp(in: line, last: false) { lastInputTs = ts }
                return
            }
            guard needsJSON, let obj = Bytes.json(line) else { return }
            guard let type = obj["type"] as? String else { return }
            let payload = obj["payload"] as? [String: Any] ?? [:]
            let ts = (obj["timestamp"] as? String).flatMap(parseISO8601)
            let ptype = payload["type"] as? String

            switch type {
            case "session_meta":
                setProject(payload["cwd"] as? String)
            case "turn_context":
                if let m = payload["model"] as? String { model = m }
                setProject(payload["cwd"] as? String)
            case "response_item":
                if ptype == "function_call_output" || ptype == "custom_tool_call_output"
                    || (ptype == "message" && payload["role"] as? String == "user") {
                    if let ts { lastInputTs = ts }
                }
            case "event_msg":
                if ptype == "user_message" || ptype == "task_started" {
                    if let ts { lastInputTs = ts }
                } else if ptype == "token_count", let ts {
                    if let rl = payload["rate_limits"] as? [String: Any] {
                        let limits = AIRateLimits(
                            capturedAt: Date(timeIntervalSince1970: ts),
                            primary: rateWindow(rl["primary"]),
                            secondary: rateWindow(rl["secondary"]),
                            plan: rl["plan_type"] as? String,
                            source: "Codex logs"
                        )
                        if limits.primary != nil || limits.secondary != nil { rec.rateLimits = limits }
                    }
                    if !hasRecords,
                       let info = payload["info"] as? [String: Any],
                       let total = info["total_token_usage"] as? [String: Any] {
                        let cur: [String: Int64] = [
                            "in": int64(total["input_tokens"]),
                            "cached": int64(total["cached_input_tokens"]),
                            "cw": int64(total["cache_write_input_tokens"]),
                            "out": int64(total["output_tokens"]),
                        ]
                        let prev = prevTotal ?? ["in": 0, "cached": 0, "cw": 0, "out": 0]
                        let dIn = cur["in"]! - prev["in"]!
                        let dOut = cur["out"]! - prev["out"]!
                        prevTotal = cur
                        guard dIn > 0 || dOut > 0 else { return }
                        let dCached = max(0, cur["cached"]! - prev["cached"]!)
                        rec.events.append(AIUsageEvent(
                            t: ts, k: fnv1a("\(fileKey):\(ts)"), m: modelIndex(model), p: p,
                            i: max(0, dIn - dCached), cr: dCached, cw: max(0, cur["cw"]! - prev["cw"]!),
                            o: max(0, dOut), d: duration(ts)
                        ))
                        lastInputTs = ts
                    }
                }
            case "token_usage_record":
                guard let ts, let usage = payload["usage"] as? [String: Any] else { return }
                let rid = payload["response_id"] as? String ?? "\(fileKey):\(ts)"
                guard seenResponses.insert(rid).inserted else { return }
                let input = int64(usage["input_tokens"])
                let cached = int64(usage["cached_input_tokens"])
                rec.events.append(AIUsageEvent(
                    t: ts, k: fnv1a(rid), m: modelIndex(payload["model"] as? String ?? model), p: p,
                    i: max(0, input - cached), cr: cached, cw: int64(usage["cache_write_input_tokens"]),
                    o: int64(usage["output_tokens"]), d: duration(ts)
                ))
                lastInputTs = ts
            default:
                break
            }
        }
        return rec
    }

    private static func rateWindow(_ any: Any?) -> AIRateWindow? {
        guard let d = any as? [String: Any], let pct = (d["used_percent"] as? NSNumber)?.doubleValue else { return nil }
        let resets = (d["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        return AIRateWindow(usedPercent: pct, windowMinutes: (d["window_minutes"] as? NSNumber)?.intValue ?? 0, resetsAt: resets)
    }

    // MARK: Antigravity

    /// Each `steps.metadata` blob is a protobuf message. Field layout observed in Antigravity 2.x:
    ///   1 {1: created secs, 2: nanos}, 6 {start}, 7 {end}, 9 {1: model enum, 2: input, 3: output, 5: cache read}
    private static func parseAntigravity(path: String, modelNames: inout [String: String], modelIDs: inout [String: String]) -> AIFileRecord? {
        var db: OpaquePointer?
        let uri = "file:\(path)?mode=ro"
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            return nil
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 250)

        var rec = AIFileRecord(provider: .antigravity, size: 0, mtime: 0, models: [], projects: [], events: [], rateLimits: nil)
        let fileKey = (path as NSString).lastPathComponent
        var modelIdx: [String: Int] = [:]

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT idx, metadata FROM steps WHERE metadata IS NOT NULL", -1, &stmt, nil) == SQLITE_OK else {
            sqlite3_finalize(stmt)
            return nil
        }
        while sqlite3_step(stmt) == SQLITE_ROW {
            let idx = sqlite3_column_int64(stmt, 0)
            guard let blob = sqlite3_column_blob(stmt, 1) else { continue }
            let len = Int(sqlite3_column_bytes(stmt, 1))
            let buf = UnsafeRawBufferPointer(start: blob, count: len)

            var created: Double?
            var start: Double?
            var end: Double?
            var usage: UnsafeRawBufferPointer?
            PB.forEach(buf) { field, _, _, bytes in
                switch field {
                case 1: if let bytes { created = PB.timestamp(bytes) }
                case 6: if let bytes { start = PB.timestamp(bytes) }
                case 7: if let bytes { end = PB.timestamp(bytes) }
                case 9: usage = bytes
                default: break
                }
            }
            guard let usage, let ts = created ?? end else { continue }
            var modelEnum: UInt64 = 0
            var input: Int64 = 0, output: Int64 = 0, cacheRead: Int64 = 0
            var responseID: String?
            PB.forEach(usage) { field, wire, value, bytes in
                if field == 7, let bytes { responseID = String(bytes: bytes, encoding: .utf8) }
                guard wire == 0 else { return }
                switch field {
                case 1: modelEnum = value
                case 2: input = Int64(value)
                case 3: output = Int64(value)
                case 5: cacheRead = Int64(value)
                default: break
                }
            }
            guard input + output + cacheRead > 0 else { continue }
            let model = "ag:\(modelEnum)"
            let m: Int
            if let i = modelIdx[model] { m = i } else { m = rec.models.count; rec.models.append(model); modelIdx[model] = m }
            var d: Double = 0
            if let start, let end, end > start, end - start <= maxGenSeconds { d = end - start }
            rec.events.append(AIUsageEvent(
                // Forked conversations can copy steps; the response ID is shared by the copies.
                t: ts, k: fnv1a(responseID.map { "ag:\($0)" } ?? "\(fileKey):\(idx)"), m: m, p: -1,
                i: input, cr: cacheRead, cw: 0, o: output, d: d
            ))
        }
        sqlite3_finalize(stmt)

        // Learn display names for model enums we haven't seen yet.
        let unknown = Set(rec.models.map { String($0.dropFirst(3)) }.filter { modelNames[$0] == nil })
        if !unknown.isEmpty {
            var gstmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT data FROM gen_metadata ORDER BY idx DESC LIMIT 12", -1, &gstmt, nil) == SQLITE_OK {
                while sqlite3_step(gstmt) == SQLITE_ROW {
                    guard let blob = sqlite3_column_blob(gstmt, 0) else { continue }
                    let buf = UnsafeRawBufferPointer(start: blob, count: Int(sqlite3_column_bytes(gstmt, 0)))
                    PB.forEach(buf) { field, _, _, bytes in
                        guard field == 1, let bytes else { return }
                        var enumValue: UInt64?
                        var display: String?
                        var modelID: String?
                        PB.forEach(bytes) { f, wire, value, b in
                            if f == 3 && wire == 0 { enumValue = value }
                            if f == 21, let b { display = String(bytes: b, encoding: .utf8) }
                            if f == 19, let b { modelID = String(bytes: b, encoding: .utf8) }
                        }
                        if let enumValue, let name = display ?? modelID, !name.isEmpty {
                            modelNames["\(enumValue)"] = name
                            if let modelID, !modelID.isEmpty { modelIDs["\(enumValue)"] = modelID }
                        }
                    }
                }
            }
            sqlite3_finalize(gstmt)
        }
        return rec
    }

    // MARK: Kiro

    /// Kiro reports usage as credits per user turn; token counts are usually zero.
    static let kiroUSDPerCredit = 0.02

    private static func parseKiro(path: String) -> AIFileRecord? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let state = root["session_state"] as? [String: Any],
              let meta = state["conversation_metadata"] as? [String: Any],
              let turns = meta["user_turn_metadatas"] as? [[String: Any]], !turns.isEmpty else { return nil }
        var rec = AIFileRecord(provider: .kiro, size: 0, mtime: 0, models: [], projects: [], events: [], rateLimits: nil)
        let sessionID = root["session_id"] as? String ?? (path as NSString).lastPathComponent
        let sessionModel = ((state["rts_model_state"] as? [String: Any])?["model_info"] as? [String: Any])?["model_id"] as? String
        if let cwd = root["cwd"] as? String, !cwd.isEmpty { rec.projects = [projectName(cwd)] }
        for (idx, u) in turns.enumerated() {
            guard let ts = (u["end_timestamp"] as? String).flatMap(parseISO8601) else { continue }
            let credits = (u["metering_usage"] as? [[String: Any]] ?? []).reduce(0.0) { $0 + ((($1["value"]) as? NSNumber)?.doubleValue ?? 0) }
            let model = (u["model"] as? String) ?? sessionModel ?? "auto"
            let m = rec.models.firstIndex(of: model) ?? { rec.models.append(model); return rec.models.count - 1 }()
            let turnID = ((u["result"] as? [String: Any])?["Ok"] as? [String: Any])?["id"] as? String ?? "\(idx)"
            rec.events.append(AIUsageEvent(
                t: ts, k: fnv1a("kiro:\(sessionID):\(turnID)"), m: m, p: rec.projects.isEmpty ? -1 : 0,
                i: int64(u["input_token_count"]), cr: int64(u["cache_read_input_token_count"]),
                cw: int64(u["cache_write_input_token_count"]), o: int64(u["output_token_count"]), d: 0,
                n: max(1, (u["total_request_count"] as? NSNumber)?.intValue ?? 1),
                c: credits, usd: credits * kiroUSDPerCredit
            ))
        }
        return rec
    }

    // MARK: OpenCode

    private static func parseOpenCode(path: String, cutoff: Double) -> AIFileRecord? {
        var db: OpaquePointer?
        guard sqlite3_open_v2("file:\(path)?mode=ro", &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            return nil
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 250)
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT id, data FROM message WHERE time_created >= ?", -1, &stmt, nil) == SQLITE_OK else {
            sqlite3_finalize(stmt)
            return nil
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, Int64(cutoff * 1000))
        var rec = AIFileRecord(provider: .opencode, size: 0, mtime: 0, models: [], projects: [], events: [], rateLimits: nil)
        var modelIdx: [String: Int] = [:]
        var projectIdx: [String: Int] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let idC = sqlite3_column_text(stmt, 0), let dataC = sqlite3_column_text(stmt, 1) else { continue }
            let len = Int(sqlite3_column_bytes(stmt, 1))
            let json = Data(bytes: dataC, count: len)
            guard let obj = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
                  obj["role"] as? String == "assistant",
                  let tokens = obj["tokens"] as? [String: Any],
                  let time = obj["time"] as? [String: Any],
                  let created = (time["created"] as? NSNumber)?.doubleValue else { continue }
            let cache = tokens["cache"] as? [String: Any] ?? [:]
            let output = int64(tokens["output"]) + int64(tokens["reasoning"])
            let input = int64(tokens["input"])
            guard input + output + int64(cache["read"]) > 0 else { continue }
            let model = obj["modelID"] as? String ?? "unknown"
            let m: Int
            if let i = modelIdx[model] { m = i } else { m = rec.models.count; rec.models.append(model); modelIdx[model] = m }
            var p = -1
            if let cwd = (obj["path"] as? [String: Any])?["cwd"] as? String, !cwd.isEmpty {
                let name = projectName(cwd)
                if let i = projectIdx[name] { p = i } else { p = rec.projects.count; rec.projects.append(name); projectIdx[name] = p }
            }
            var d: Double = 0
            if let completed = (time["completed"] as? NSNumber)?.doubleValue, completed > created {
                d = min(maxGenSeconds, (completed - created) / 1000)
            }
            let reported = (obj["cost"] as? NSNumber)?.doubleValue ?? 0
            rec.events.append(AIUsageEvent(
                t: created / 1000, k: fnv1a("opencode:\(String(cString: idC))"), m: m, p: p,
                i: input, cr: int64(cache["read"]), cw: int64(cache["write"]), o: output, d: d,
                usd: reported > 0 ? reported : nil
            ))
        }
        return rec
    }

    // MARK: Summary

    static func summarize(cache: AIUsageCache, now: Date) -> AIUsageSummary {
        let cal = Calendar.current
        let nowT = now.timeIntervalSince1970
        let todayStart = cal.startOfDay(for: now).timeIntervalSince1970
        let dayAgo = nowT - 86_400
        let weekAgo = nowT - 7 * 86_400
        let monthAgo = nowT - Double(windowDays) * 86_400
        let chartStart = cal.date(byAdding: .day, value: -13, to: cal.startOfDay(for: now))!.timeIntervalSince1970
        let hourStart = floor(nowT / 3600) * 3600 - 23 * 3600

        var providers: [AIProvider: AIProviderSummary] = [:]
        for p in AIProvider.allCases { providers[p] = AIProviderSummary(provider: p, hasData: false) }
        var modelTotals: [AIProvider: [String: AITokenTotals]] = [:]
        var projectTotals: [String: AIProjectStat] = [:]
        var daily: [AIProvider: [Int: (Int64, Int64, Double)]] = [:]
        var hourly: [AIProvider: [Int: AITokenTotals]] = [:]
        var lastCall: [AIProvider: (Double, Double?)] = [:]
        var seenKeys = Set<UInt64>()
        var sources: [String: AISourceStat] = [:]
        let localHost = AIUsageSync.hostName

        for (_, rec) in cache.files {
            let prov = rec.provider
            let host = rec.host ?? localHost
            let sourceName = rec.source ?? prov.title
            let sourceKey = "\(host)|\(prov.rawValue)|\(sourceName)"
            var src = sources[sourceKey] ?? AISourceStat(host: host, isLocal: rec.host == nil, provider: prov, source: sourceName)
            defer { sources[sourceKey] = src }
            var touchedToday = false
            var touchedWeek = false
            if let rl = rec.rateLimits, (providers[prov]!.limits?.capturedAt ?? .distantPast) < rl.capturedAt {
                providers[prov]!.limits = rl
            }
            for e in rec.events {
                guard e.t >= monthAgo, e.t <= nowT + 300 else { continue }
                // Resumed Claude sessions replay earlier messages into a new file.
                guard seenKeys.insert(e.k).inserted else { continue }
                let modelRaw = e.m < rec.models.count ? rec.models[e.m] : "unknown"
                let model = displayModel(modelRaw, provider: prov, names: cache.antigravityModelNames)
                let cost = AIPricing.cost(of: e, model: pricingModel(modelRaw, provider: prov, cache: cache) ?? model)
                var s = providers[prov]!
                s.hasData = true
                s.month.add(e, cost: cost)
                if e.t >= weekAgo { s.week.add(e, cost: cost); touchedWeek = true }
                if e.t >= dayAgo { s.last24h.add(e, cost: cost) }
                if e.t >= todayStart { s.today.add(e, cost: cost); touchedToday = true }
                if s.lastActive.map({ $0.timeIntervalSince1970 < e.t }) ?? true {
                    s.lastActive = Date(timeIntervalSince1970: e.t)
                }
                providers[prov] = s
                if e.t >= weekAgo { src.week.add(e, cost: cost) }
                if e.t >= todayStart { src.today.add(e, cost: cost) }
                if src.lastActive.map({ $0.timeIntervalSince1970 < e.t }) ?? true {
                    src.lastActive = Date(timeIntervalSince1970: e.t)
                }

                if rec.host == nil, e.n == nil, e.o > 0, e.d >= 0.3, (lastCall[prov]?.0 ?? 0) < e.t {
                    lastCall[prov] = (e.t, Double(e.o) / e.d)
                }

                if e.t >= weekAgo {
                    modelTotals[prov, default: [:]][model, default: AITokenTotals()].add(e, cost: cost)
                    if e.p >= 0, e.p < rec.projects.count {
                        let name = rec.projects[e.p]
                        let key = "\(prov.rawValue):\(name)"
                        var ps = projectTotals[key] ?? AIProjectStat(provider: prov, name: name, totals: AITokenTotals(), lastActive: .distantPast)
                        ps.totals.add(e, cost: cost)
                        if ps.lastActive.timeIntervalSince1970 < e.t { ps.lastActive = Date(timeIntervalSince1970: e.t) }
                        projectTotals[key] = ps
                    }
                }
                if e.t >= chartStart {
                    let day = Int(cal.startOfDay(for: Date(timeIntervalSince1970: e.t)).timeIntervalSince1970)
                    var v = daily[prov, default: [:]][day] ?? (0, 0, 0)
                    v.0 += e.i + e.cr + e.cw + e.o
                    v.1 += e.o
                    v.2 += cost ?? 0
                    daily[prov, default: [:]][day] = v
                }
                if e.t >= hourStart {
                    let h = Int(floor(e.t / 3600) * 3600)
                    hourly[prov, default: [:]][h, default: AITokenTotals()].add(e, cost: cost)
                }
            }
            // Synced machines only send hourly totals, so sessions are counted for this Mac only.
            if rec.host == nil {
                if touchedToday { providers[prov]!.sessionsToday += 1 }
                if touchedWeek { providers[prov]!.sessionsWeek += 1 }
            }
        }

        var dailyPoints: [AIDailyPoint] = []
        for p in AIProvider.allCases {
            var d = chartStart
            while d <= nowT {
                let v = daily[p]?[Int(d)] ?? (0, 0, 0)
                dailyPoints.append(AIDailyPoint(day: Date(timeIntervalSince1970: d), provider: p, tokens: v.0, output: v.1, cost: v.2))
                d = cal.date(byAdding: .day, value: 1, to: Date(timeIntervalSince1970: d))!.timeIntervalSince1970
            }
        }
        var hourlyPoints: [AIHourlyPoint] = []
        for p in AIProvider.allCases {
            for i in 0..<24 {
                let h = Int(hourStart) + i * 3600
                let t = hourly[p]?[h] ?? AITokenTotals()
                hourlyPoints.append(AIHourlyPoint(hour: Date(timeIntervalSince1970: Double(h)), provider: p, output: t.output, tokensPerSecond: t.tokensPerSecond))
            }
        }

        let list: [AIProviderSummary] = AIProvider.allCases.map { p in
            var s = providers[p]!
            s.lastCallTokensPerSecond = lastCall[p]?.1
            s.models = (modelTotals[p] ?? [:])
                .map { AIModelStat(model: $0.key, totals: $0.value) }
                .sorted { $0.totals.total > $1.totals.total }
            return s
        }

        return AIUsageSummary(
            generatedAt: now,
            providers: list,
            daily: dailyPoints,
            hourly: hourlyPoints,
            projects: projectTotals.values.sorted { $0.totals.total > $1.totals.total },
            sources: sources.values.sorted {
                if $0.isLocal != $1.isLocal { return $0.isLocal }
                return $0.week.total > $1.week.total
            },
            syncStatus: nil,
            scanSeconds: 0,
            filesIndexed: 0
        )
    }

    static func pricingModel(_ raw: String, provider: AIProvider, cache: AIUsageCache) -> String? {
        guard provider == .antigravity, raw.hasPrefix("ag:") else { return nil }
        return cache.antigravityModelIDs[String(raw.dropFirst(3))]
    }

    static func displayModel(_ raw: String, provider: AIProvider, names: [String: String]) -> String {
        if provider == .antigravity, raw.hasPrefix("ag:") {
            let num = String(raw.dropFirst(3))
            return names[num] ?? "Model #\(num)"
        }
        return raw
    }

    // MARK: Cache I/O

    /// Binary cache: "DPAI" + version + JSON metadata length + JSON metadata + raw event bytes for each file.
    /// Events are copied straight into arrays, so loading 150k calls costs one memcpy instead of a JSON decode.
    private struct FileMeta: Codable {
        var path: String
        var provider: AIProvider
        var source: String?
        var size: Int64
        var mtime: Double
        var models: [String]
        var projects: [String]
        var rateLimits: AIRateLimits?
        var parsedBytes: Int64
        var lastInputTs: Double?
        var eventCount: Int
    }

    private struct CacheMeta: Codable {
        var files: [FileMeta]
        var antigravityModelNames: [String: String]
        var antigravityModelIDs: [String: String]
    }

    private static let cacheMagic: UInt32 = 0x4941_5044 // "DPAI"

    private static func loadCache() -> AIUsageCache {
        guard let data = try? Data(contentsOf: cacheURL, options: .alwaysMapped), data.count > 16 else { return AIUsageCache() }
        return data.withUnsafeBytes { raw -> AIUsageCache in
            guard raw.loadUnaligned(fromByteOffset: 0, as: UInt32.self) == cacheMagic,
                  raw.loadUnaligned(fromByteOffset: 4, as: UInt32.self) == UInt32(AIUsageCache.currentVersion) else { return AIUsageCache() }
            let metaLen = Int(raw.loadUnaligned(fromByteOffset: 8, as: UInt64.self))
            guard 16 + metaLen <= raw.count,
                  let meta = try? JSONDecoder().decode(CacheMeta.self, from: Data(raw[16..<(16 + metaLen)])) else { return AIUsageCache() }
            var cache = AIUsageCache()
            cache.antigravityModelNames = meta.antigravityModelNames
            cache.antigravityModelIDs = meta.antigravityModelIDs
            let stride = MemoryLayout<AIUsageEvent>.stride
            var offset = 16 + metaLen
            for f in meta.files {
                let bytes = f.eventCount * stride
                guard offset + bytes <= raw.count else { return AIUsageCache() }
                let events = [AIUsageEvent](unsafeUninitializedCapacity: f.eventCount) { buf, count in
                    if bytes > 0 {
                        memcpy(buf.baseAddress!, raw.baseAddress!.advanced(by: offset), bytes)
                    }
                    count = f.eventCount
                }
                offset += bytes
                cache.files[f.path] = AIFileRecord(provider: f.provider, source: f.source, host: nil, size: f.size, mtime: f.mtime,
                                                   models: f.models, projects: f.projects, events: events, rateLimits: f.rateLimits,
                                                   parsedBytes: f.parsedBytes, lastInputTs: f.lastInputTs)
            }
            return cache
        }
    }

    private static func saveCache(_ cache: AIUsageCache) {
        let url = cacheURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let ordered = cache.files.sorted { $0.key < $1.key }
        let meta = CacheMeta(
            files: ordered.map { path, r in
                FileMeta(path: path, provider: r.provider, source: r.source, size: r.size, mtime: r.mtime, models: r.models,
                         projects: r.projects, rateLimits: r.rateLimits, parsedBytes: r.parsedBytes, lastInputTs: r.lastInputTs,
                         eventCount: r.events.count)
            },
            antigravityModelNames: cache.antigravityModelNames,
            antigravityModelIDs: cache.antigravityModelIDs
        )
        guard let metaData = try? JSONEncoder().encode(meta) else { return }
        var out = Data()
        out.reserveCapacity(16 + metaData.count + ordered.reduce(0) { $0 + $1.value.events.count } * MemoryLayout<AIUsageEvent>.stride)
        withUnsafeBytes(of: cacheMagic.littleEndian) { out.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt32(AIUsageCache.currentVersion).littleEndian) { out.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt64(metaData.count).littleEndian) { out.append(contentsOf: $0) }
        out.append(metaData)
        for (_, r) in ordered {
            r.events.withUnsafeBytes { out.append(contentsOf: $0) }
        }
        try? out.write(to: url, options: .atomic)
    }

    // MARK: Helpers

    /// Calls body for each complete line from `offset`. Returns the byte offset after the last newline seen,
    /// so a partially written final line is picked up on the next pass.
    @discardableResult
    private static func forEachLine(_ data: Data, from offset: Int, _ body: (UnsafeRawBufferPointer) -> Void) -> Int {
        data.withUnsafeBytes { raw -> Int in
            guard let base = raw.baseAddress, offset < raw.count else { return max(offset, 0) }
            var start = offset
            let n = raw.count
            while start < n {
                guard let nl = memchr(base + start, 0x0A, n - start) else { break }
                let end = base.distance(to: UnsafeRawPointer(nl))
                if end > start { body(UnsafeRawBufferPointer(start: base + start, count: end - start)) }
                start = end + 1
            }
            // A file that doesn't end in a newline (Codex, OpenCode exports) still gets its last line parsed.
            if start < n && n - start > 1 && raw[n - 1] == UInt8(ascii: "}") {
                body(UnsafeRawBufferPointer(start: base + start, count: n - start))
                return n
            }
            return start
        }
    }

    private static func int64(_ any: Any?) -> Int64 { (any as? NSNumber)?.int64Value ?? 0 }

    private static func projectName(_ cwd: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if cwd == home { return "~" }
        return (cwd as NSString).lastPathComponent
    }

    static func fnv1a(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 {
            h ^= UInt64(b)
            h = h &* 0x100000001b3
        }
        return h
    }

    /// Fast path for "2026-12-24T07:30:17.690Z"; falls back to ISO8601DateFormatter.
    static func parseISO8601(_ s: String) -> Double? {
        let u = Array(s.utf8)
        func num(_ a: Int, _ b: Int) -> Int? {
            guard b <= u.count else { return nil }
            var v = 0
            for i in a..<b {
                let c = Int(u[i]) - 48
                guard c >= 0 && c <= 9 else { return nil }
                v = v * 10 + c
            }
            return v
        }
        if u.count >= 20, u[4] == 45, u[7] == 45, u[10] == 84, u.last == 90,
           let y = num(0, 4), let mo = num(5, 7), let d = num(8, 10),
           let h = num(11, 13), let mi = num(14, 16), let se = num(17, 19) {
            var frac = 0.0
            if u[19] == 46 {
                var scale = 0.1
                var i = 20
                while i < u.count - 1 {
                    let c = Int(u[i]) - 48
                    guard c >= 0 && c <= 9 else { break }
                    frac += Double(c) * scale
                    scale /= 10
                    i += 1
                }
            }
            var t = tm()
            t.tm_year = Int32(y - 1900); t.tm_mon = Int32(mo - 1); t.tm_mday = Int32(d)
            t.tm_hour = Int32(h); t.tm_min = Int32(mi); t.tm_sec = Int32(se)
            return Double(timegm(&t)) + frac
        }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = f.date(from: s) { return date.timeIntervalSince1970 }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)?.timeIntervalSince1970
    }
}

// MARK: - Minimal protobuf wire reader

enum PB {
    /// Calls body(fieldNumber, wireType, varintValue, lengthDelimitedBytes) for each top-level field.
    static func forEach(_ buf: UnsafeRawBufferPointer, _ body: (Int, Int, UInt64, UnsafeRawBufferPointer?) -> Void) {
        var i = 0
        let n = buf.count
        func varint() -> UInt64? {
            var result: UInt64 = 0
            var shift: UInt64 = 0
            while i < n && shift < 64 {
                let b = buf[i]
                i += 1
                result |= UInt64(b & 0x7f) << shift
                if b & 0x80 == 0 { return result }
                shift += 7
            }
            return nil
        }
        while i < n {
            guard let tag = varint() else { return }
            let field = Int(tag >> 3)
            let wire = Int(tag & 7)
            switch wire {
            case 0:
                guard let v = varint() else { return }
                body(field, wire, v, nil)
            case 1:
                guard i + 8 <= n else { return }
                i += 8
            case 2:
                guard let len = varint(), len <= UInt64(n - i) else { return }
                let slice = UnsafeRawBufferPointer(rebasing: buf[i..<(i + Int(len))])
                i += Int(len)
                body(field, wire, 0, slice)
            case 5:
                guard i + 4 <= n else { return }
                i += 4
            default:
                return
            }
        }
    }

    /// google.protobuf.Timestamp {1: seconds, 2: nanos}
    static func timestamp(_ buf: UnsafeRawBufferPointer) -> Double? {
        var secs: UInt64?
        var nanos: UInt64 = 0
        forEach(buf) { f, w, v, _ in
            if w == 0 && f == 1 { secs = v }
            if w == 0 && f == 2 { nanos = v }
        }
        guard let secs, secs > 1_000_000_000 else { return nil }
        return Double(secs) + Double(nanos) / 1e9
    }
}

// MARK: - Multi-Mac sync

/// Each Mac writes hourly totals to `<folder>/ai-usage-<host>.json` and reads the files written by other Macs.
/// Point every Mac at the same synced folder (Google Drive, iCloud Drive, Dropbox).
enum AIUsageSync {
    static let hostName: String = {
        let name = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
        return name.isEmpty ? "This Mac" : name
    }()

    struct Export: Codable {
        var version: Int = 1
        var host: String
        var exportedAt: Date
        var records: [AIFileRecord]
    }

    private static func fileName(for host: String) -> String {
        let safe = host.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "-" }
        return "ai-usage-\(String(safe)).json"
    }

    static func exchange(cache: AIUsageCache, folder: URL, now: Date, into merged: inout AIUsageCache) -> String {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            return "Sync folder unavailable"
        }

        // 1. Collapse this Mac's events into hourly buckets per provider, source, model and project.
        struct BucketKey: Hashable { let provider: AIProvider; let source: String; let hour: Int; let model: String; let project: String }
        struct Bucket { var e = AIUsageEvent(t: 0, k: 0, m: 0, p: -1, i: 0, cr: 0, cw: 0, o: 0, d: 0, n: 0); var genOut: Int64 = 0; var genSec: Double = 0 }
        var buckets: [BucketKey: Bucket] = [:]
        for rec in cache.files.values {
            let source = rec.source ?? rec.provider.title
            for e in rec.events {
                let model = AIUsageScanner.displayModel(e.m < rec.models.count ? rec.models[e.m] : "unknown",
                                                        provider: rec.provider, names: cache.antigravityModelNames)
                let project = (e.p >= 0 && e.p < rec.projects.count) ? rec.projects[e.p] : ""
                let key = BucketKey(provider: rec.provider, source: source, hour: Int(e.t / 3600), model: model, project: project)
                var b = buckets[key] ?? Bucket()
                b.e.t = max(b.e.t, e.t)
                b.e.i += e.i; b.e.cr += e.cr; b.e.cw += e.cw; b.e.o += e.o
                b.e.n = (b.e.n ?? 0) + (e.n ?? 1)
                if let c = e.c { b.e.c = (b.e.c ?? 0) + c }
                let priceName = AIUsageScanner.pricingModel(e.m < rec.models.count ? rec.models[e.m] : "", provider: rec.provider, cache: cache) ?? model
                if let cost = AIPricing.cost(of: e, model: priceName) { b.e.usd = (b.e.usd ?? 0) + cost }
                if e.d >= 0.3 && e.o > 0 { b.genOut += e.o; b.genSec += e.d }
                buckets[key] = b
            }
        }
        var grouped: [String: AIFileRecord] = [:]
        for (key, b) in buckets {
            let gk = "\(key.provider.rawValue)|\(key.source)"
            var rec = grouped[gk] ?? AIFileRecord(provider: key.provider, source: key.source, host: hostName, size: 0, mtime: 0,
                                                   models: [], projects: [], events: [], rateLimits: nil)
            var e = b.e
            e.m = rec.models.firstIndex(of: key.model) ?? { rec.models.append(key.model); return rec.models.count - 1 }()
            if !key.project.isEmpty {
                e.p = rec.projects.firstIndex(of: key.project) ?? { rec.projects.append(key.project); return rec.projects.count - 1 }()
            }
            // Keep output/duration equal to the bucket's measured tokens per second.
            e.d = b.genOut > 0 ? b.genSec * Double(e.o) / Double(b.genOut) : 0
            e.k = AIUsageScanner.fnv1a("\(hostName)|\(gk)|\(key.hour)|\(key.model)|\(key.project)")
            rec.events.append(e)
            grouped[gk] = rec
        }
        for rec in cache.files.values where rec.rateLimits != nil {
            let gk = "\(rec.provider.rawValue)|\(rec.source ?? rec.provider.title)"
            if let rl = rec.rateLimits, (grouped[gk]?.rateLimits?.capturedAt ?? .distantPast) < rl.capturedAt {
                grouped[gk]?.rateLimits = rl
            }
        }

        let export = Export(host: hostName, exportedAt: now, records: Array(grouped.values))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(export) {
            try? data.write(to: folder.appendingPathComponent(fileName(for: hostName)), options: .atomic)
        }

        // 2. Merge other Macs' exports.
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var others: [String] = []
        let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for url in files where url.lastPathComponent.hasPrefix("ai-usage-") && url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url),
                  let other = try? decoder.decode(Export.self, from: data),
                  other.host != hostName else { continue }
            others.append("\(other.host) (\(ByteFmt.relativeAge(from: other.exportedAt, now: now)))")
            for (i, var rec) in other.records.enumerated() {
                rec.host = other.host
                // Rate limits belong to the other Mac's account; they're shown on that Mac only.
                rec.rateLimits = nil
                merged.files["sync:\(other.host):\(i)"] = rec
            }
        }
        return others.isEmpty ? "Sync on · no other Macs yet" : "Synced with " + others.sorted().joined(separator: ", ")
    }
}

// MARK: - Byte-level line helpers

enum Bytes {
    static func contains(_ line: UnsafeRawBufferPointer, _ needle: StaticString) -> Bool {
        guard let base = line.baseAddress else { return false }
        return memmem(base, line.count, needle.utf8Start, needle.utf8CodeUnitCount) != nil
    }

    /// Parses one line without copying it.
    static func json(_ line: UnsafeRawBufferPointer) -> [String: Any]? {
        guard let base = line.baseAddress else { return nil }
        return autoreleasepool {
            let data = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: base), count: line.count, deallocator: .none)
            return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        }
    }

    /// Value of the first (or last) `"timestamp":"..."` in the line.
    static func timestamp(in line: UnsafeRawBufferPointer, last: Bool) -> Double? {
        let key: StaticString = "\"timestamp\":\""
        guard let base = line.baseAddress else { return nil }
        var found: UnsafeRawPointer?
        var cursor = base
        var remaining = line.count
        while remaining > 0, let hit = memmem(cursor, remaining, key.utf8Start, key.utf8CodeUnitCount) {
            found = UnsafeRawPointer(hit)
            if !last { break }
            let advance = cursor.distance(to: UnsafeRawPointer(hit)) + key.utf8CodeUnitCount
            cursor = cursor.advanced(by: advance)
            remaining -= advance
        }
        guard let f = found else { return nil }
        let valueStart = f.advanced(by: key.utf8CodeUnitCount)
        let maxLen = min(40, base.advanced(by: line.count) - valueStart)
        guard maxLen > 0, let quote = memchr(valueStart, 0x22, maxLen) else { return nil }
        let len = valueStart.distance(to: UnsafeRawPointer(quote))
        let str = String(decoding: UnsafeRawBufferPointer(start: valueStart, count: len), as: UTF8.self)
        return AIUsageScanner.parseISO8601(str)
    }
}
