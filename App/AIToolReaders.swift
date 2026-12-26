import Foundation
import SQLite3

/// Readers for more AI coding tools. Each one maps the tool's local log format onto AIUsageEvent.
/// Token conventions differ per tool: `i` is always uncached input, `cr` cache reads, `cw` cache writes.
extension AIUsageScanner {

    // MARK: Discovery

    static func discoverMoreTools(cutoff: Double) -> [Candidate] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let env = ProcessInfo.processInfo.environment
        var out: [Candidate] = []

        func add(_ path: String, _ provider: AIProvider, _ source: String, withWAL: Bool = false) {
            var size: Int64 = 0
            var mtime: Double = 0
            for p in withWAL ? [path, path + "-wal"] : [path] {
                guard let a = try? fm.attributesOfItem(atPath: p) else { continue }
                size += (a[.size] as? NSNumber)?.int64Value ?? 0
                mtime = max(mtime, (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)
            }
            guard size > 0, mtime >= cutoff else { return }
            out.append(Candidate(path: path, provider: provider, source: source, size: size, mtime: mtime))
        }

        func walk(_ root: String, depth: Int, _ match: (String) -> Bool, _ provider: AIProvider, _ source: String) {
            guard fm.fileExists(atPath: root),
                  let en = fm.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]) else { return }
            let rootDepth = URL(fileURLWithPath: root).pathComponents.count
            for case let url as URL in en {
                if url.pathComponents.count - rootDepth > depth { en.skipDescendants(); continue }
                guard match(url.lastPathComponent) else { continue }
                add(url.path, provider, source)
            }
        }

        // Devin CLI and Devin Desktop (formerly Windsurf) share one SQLite store.
        let xdgData = env["XDG_DATA_HOME"] ?? "\(home)/.local/share"
        for name in ["sessions.db", "cli_sessions.db"] {
            add("\(xdgData)/devin/cli/\(name)", .devin, "Devin", withWAL: true)
        }

        // Grok Build CLI: ~/.grok/sessions/<url-encoded cwd>/<id>/updates.jsonl
        walk("\(env["GROK_HOME"] ?? "\(home)/.grok")/sessions", depth: 3, { $0 == "updates.jsonl" }, .grok, "Grok")

        // GitHub Copilot CLI
        add("\(home)/.copilot/session-store.db", .copilot, "Copilot CLI", withWAL: true)

        // Gemini CLI: ~/.gemini/tmp/<project>/chats/session-*.jsonl (and legacy .json)
        let geminiRoot = "\(env["GEMINI_CLI_HOME"] ?? home)/.gemini/tmp"
        walk(geminiRoot, depth: 4, { $0.hasPrefix("session-") && ($0.hasSuffix(".jsonl") || $0.hasSuffix(".json")) }, .gemini, "Gemini CLI")

        // Qwen Code: ~/.qwen/projects/<cwd>/chats/<id>.jsonl
        walk("\(home)/.qwen/projects", depth: 3, { $0.hasSuffix(".jsonl") }, .qwen, "Qwen Code")

        // Command Code: ~/.commandcode/projects/<slug>/<id>.jsonl, skipping sidecar files
        walk("\(home)/.commandcode/projects", depth: 2, { name in
            name.hasSuffix(".jsonl") && !name.hasSuffix(".checkpoints.jsonl") && !name.hasSuffix(".prompts.jsonl")
        }, .commandCode, "Command Code")

        // Cline, Roo Code and Kilo Code in any VS Code–based editor
        let support = "\(home)/Library/Application Support"
        let editors = ["Code", "Code - Insiders", "Cursor", "Windsurf", "VSCodium", "Kiro", "Devin", "Trae", "Positron"]
        let extensions = [("saoudrizwan.claude-dev", "Cline"), ("rooveterinaryinc.roo-cline", "Roo Code"), ("kilocode.kilo-code", "Kilo Code")]
        for editor in editors {
            for (ext, label) in extensions {
                let tasks = "\(support)/\(editor)/User/globalStorage/\(ext)/tasks"
                guard let ids = try? fm.contentsOfDirectory(atPath: tasks) else { continue }
                for id in ids {
                    add("\(tasks)/\(id)/ui_messages.json", .cline, editor == "Code" ? label : "\(label) (\(editor))")
                }
            }
        }
        // Newer Kilo builds use an OpenCode-style database.
        add("\(xdgData)/kilo/kilo.db", .cline, "Kilo Code", withWAL: true)

        return out
    }

    static func parseMoreTools(_ c: Candidate, cutoff: Double) -> AIFileRecord? {
        switch c.provider {
        case .devin:       return parseDevin(path: c.path, cutoff: cutoff)
        case .grok:        return parseGrok(path: c.path)
        case .copilot:     return parseCopilot(path: c.path, cutoff: cutoff)
        case .gemini:      return parseGemini(path: c.path)
        case .qwen:        return parseQwen(path: c.path)
        case .commandCode: return parseCommandCode(path: c.path)
        case .cline:
            return c.path.hasSuffix(".db") ? parseOpenCode(path: c.path, cutoff: cutoff, provider: .cline) : parseClineTask(path: c.path)
        default:           return nil
        }
    }

    // MARK: Shared helpers

    private final class RecordBuilder {
        var rec: AIFileRecord
        private var modelIdx: [String: Int] = [:]
        private var projectIdx: [String: Int] = [:]
        private var seen = Set<UInt64>()

        init(_ provider: AIProvider) {
            rec = AIFileRecord(provider: provider, size: 0, mtime: 0, models: [], projects: [], events: [], rateLimits: nil)
        }

        func add(t: Double, key: String, model: String, project: String?, i: Int64, cr: Int64, cw: Int64, o: Int64,
                 d: Double = 0, n: Int? = nil, usd: Double? = nil) {
            let ci = max(0, i), ccr = max(0, cr), ccw = max(0, cw), co = max(0, o)
            let cleanUSD = usd.flatMap { $0 > 0 ? $0 : nil }
            guard ci + ccr + ccw + co > 0 || cleanUSD != nil else { return }
            let k = AIUsageScanner.fnv1a(key)
            guard seen.insert(k).inserted else { return }
            let m: Int
            if let x = modelIdx[model] { m = x } else { m = rec.models.count; rec.models.append(model); modelIdx[model] = m }
            var p = -1
            if let project, !project.isEmpty {
                if let x = projectIdx[project] { p = x } else { p = rec.projects.count; rec.projects.append(project); projectIdx[project] = p }
            }
            let dd = (d > 0 && d <= AIUsageScanner.maxGenSeconds) ? d : 0
            rec.events.append(AIUsageEvent(t: t, k: k, m: m, p: p, i: ci, cr: ccr, cw: ccw, o: co,
                                           d: dd, n: n, usd: cleanUSD))
        }
    }

    private static func openReadOnly(_ path: String) -> OpaquePointer? {
        var db: OpaquePointer?
        let uri = sqliteReadOnlyURI(for: path)
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            return nil
        }
        sqlite3_busy_timeout(db, 250)
        return db
    }

    private static func text(_ stmt: OpaquePointer?, _ col: Int32) -> String? {
        guard let c = sqlite3_column_text(stmt, col) else { return nil }
        return String(cString: c)
    }

    private static func double(_ any: Any?) -> Double? { (any as? NSNumber)?.doubleValue }

    /// Epoch seconds from an ISO string, epoch seconds or epoch milliseconds.
    private static func time(_ any: Any?) -> Double? {
        if let s = any as? String { return parseISO8601(s) ?? Double(s).map { $0 > 1e12 ? $0 / 1000 : $0 } }
        if let n = double(any) { return n > 1e12 ? n / 1000 : n }
        return nil
    }

    private static func lines(_ path: String, _ body: ([String: Any]) -> Void) {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped) else { return }
        forEachLine(data, from: 0) { line in
            if let obj = Bytes.json(line) { body(obj) }
        }
    }

    // MARK: Devin

    static func parseDevin(path: String, cutoff: Double = 0) -> AIFileRecord? {
        guard let db = openReadOnly(path) else { return nil }
        defer { sqlite3_close(db) }
        let b = RecordBuilder(.devin)
        var stmt: OpaquePointer?
        let sql = """
            SELECT m.chat_message, s.working_directory FROM message_nodes m JOIN sessions s ON s.id = m.session_id
            WHERE COALESCE(s.hidden, 0) = 0 AND m.chat_message LIKE '%"metrics"%'
            """
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { sqlite3_finalize(stmt); return nil }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let json = text(stmt, 0)?.data(using: .utf8),
                  let msg = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any],
                  let meta = msg["metadata"] as? [String: Any],
                  let metrics = meta["metrics"] as? [String: Any],
                  let t = time(meta["created_at"]),
                  t >= cutoff else { continue }
            let key = (meta["request_id"] as? String) ?? (msg["message_id"] as? String) ?? "\(t)"
            b.add(t: t, key: "devin:\(key)", model: meta["generation_model"] as? String ?? "devin",
                  project: text(stmt, 1).map(projectName),
                  i: int64(metrics["input_tokens"]), cr: int64(metrics["cache_read_tokens"]),
                  cw: int64(metrics["cache_creation_tokens"]), o: int64(metrics["output_tokens"]),
                  d: (double(metrics["total_time_ms"]) ?? 0) / 1000)
        }
        return b.rec
    }

    // MARK: Grok

    /// One event per model per turn, from `turn_completed` updates. Grok records exact cost in ticks (1 USD = 1e10).
    static func parseGrok(path: String) -> AIFileRecord? {
        let b = RecordBuilder(.grok)
        let dir = URL(fileURLWithPath: path).deletingLastPathComponent()
        let cwd = dir.deletingLastPathComponent().lastPathComponent.removingPercentEncoding
        lines(path) { obj in
            guard let params = obj["params"] as? [String: Any],
                  let update = params["update"] as? [String: Any],
                  update["sessionUpdate"] as? String == "turn_completed",
                  let usage = update["usage"] as? [String: Any],
                  let t = time(obj["timestamp"]) else { return }
            let prompt = update["prompt_id"] as? String ?? "\(t)"
            let session = params["sessionId"] as? String ?? dir.lastPathComponent
            var perModel = (usage["modelUsage"] as? [String: [String: Any]]) ?? [:]
            if perModel.isEmpty { perModel = ["grok": usage] }
            for (model, u) in perModel {
                let input = int64(u["inputTokens"]), cached = int64(u["cachedReadTokens"])
                let uncached = input >= cached ? input - cached : input
                let ticks = double(u["costUsdTicks"])
                b.add(t: t, key: "grok:\(session):\(prompt):\(model)", model: model, project: cwd.map(projectName),
                      i: uncached, cr: cached, cw: int64(u["cacheCreationTokens"]), o: int64(u["outputTokens"]),
                      d: (double(u["apiDurationMs"]) ?? double(usage["apiDurationMs"]) ?? 0) / 1000,
                      n: (u["modelCalls"] as? NSNumber)?.intValue, usd: ticks.map { $0 / 1e10 })
            }
        }
        return b.rec
    }

    // MARK: Copilot CLI

    static func parseCopilot(path: String, cutoff: Double = 0) -> AIFileRecord? {
        guard let db = openReadOnly(path) else { return nil }
        defer { sqlite3_close(db) }
        let b = RecordBuilder(.copilot)
        var stmt: OpaquePointer?
        let sql = """
            SELECT e.id, e.model, e.input_tokens, e.output_tokens, e.cache_read_tokens, e.cache_write_tokens,
                   e.duration_ms, e.created_at, s.cwd
            FROM assistant_usage_events e LEFT JOIN sessions s ON s.id = e.session_id
            """
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { sqlite3_finalize(stmt); return nil }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            let created: Any? = sqlite3_column_type(stmt, 7) == SQLITE_TEXT ? text(stmt, 7) : NSNumber(value: sqlite3_column_double(stmt, 7))
            guard let t = time(created), t >= cutoff else { continue }
            let input = sqlite3_column_int64(stmt, 2), cached = sqlite3_column_int64(stmt, 4)
            let uncached = input >= cached ? input - cached : input
            b.add(t: t, key: "copilot:\(text(stmt, 0) ?? "\(t)")", model: text(stmt, 1) ?? "copilot",
                  project: text(stmt, 8).map(projectName),
                  i: uncached, cr: cached, cw: sqlite3_column_int64(stmt, 5), o: sqlite3_column_int64(stmt, 3),
                  d: sqlite3_column_double(stmt, 6) / 1000)
        }
        return b.rec
    }

    // MARK: Gemini CLI

    /// A response is written twice (before and after its token counts), so the last record per id wins.
    static func parseGemini(path: String) -> AIFileRecord? {
        let project = URL(fileURLWithPath: path).deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
        var latest: [String: [String: Any]] = [:]
        var order: [String] = []
        var lastUser: [String: Double] = [:]
        var lastUserTs: Double?

        func take(_ m: [String: Any], isPatch: Bool = false) {
            let type = m["type"] as? String
            let ts = time(m["timestamp"])
            if type == "user" { lastUserTs = ts; return }
            if let id = m["id"] as? String {
                if var existing = latest[id], isPatch || type == nil {
                    for (k, v) in m { existing[k] = v }
                    latest[id] = existing
                    return
                }
                guard type == "gemini" else { return }
                if latest[id] == nil { order.append(id); lastUser[id] = lastUserTs ?? 0 }
                latest[id] = m
            }
        }

        if path.hasSuffix(".json") {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                  let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let messages = root["messages"] as? [[String: Any]] else { return nil }
            messages.forEach { take($0) }
        } else {
            lines(path) { obj in
                if let patch = obj["$patch"] as? [String: Any] {
                    take(patch, isPatch: true)
                } else {
                    take(obj)
                }
            }
        }

        let b = RecordBuilder(.gemini)
        for id in order {
            guard let m = latest[id], let tokens = m["tokens"] as? [String: Any], let t = time(m["timestamp"]) else { continue }
            let input = int64(tokens["input"]), cached = int64(tokens["cached"])
            let uncached = input >= cached ? input - cached : input
            let start = lastUser[id] ?? 0
            b.add(t: t, key: "gemini:\(id)", model: m["model"] as? String ?? "gemini", project: project,
                  i: uncached, cr: cached, cw: 0, o: int64(tokens["output"]) + int64(tokens["thoughts"]),
                  d: start > 0 ? t - start : 0)
        }
        return b.rec
    }

    // MARK: Qwen Code

    static func parseQwen(path: String) -> AIFileRecord? {
        let b = RecordBuilder(.qwen)
        var lastInput: Double?
        lines(path) { obj in
            let type = obj["type"] as? String
            let t = time(obj["timestamp"])
            if type == "user" || type == "tool_result" { lastInput = t; return }
            guard type == "assistant", let u = obj["usageMetadata"] as? [String: Any], let t else { return }
            let prompt = int64(u["promptTokenCount"]), cached = int64(u["cachedContentTokenCount"])
            let uncached = prompt >= cached ? prompt - cached : prompt
            b.add(t: t, key: "qwen:\(obj["uuid"] as? String ?? "\(t)")", model: obj["model"] as? String ?? "qwen",
                  project: (obj["cwd"] as? String).map(projectName),
                  i: uncached, cr: cached, cw: 0,
                  o: int64(u["candidatesTokenCount"]) + int64(u["thoughtsTokenCount"]),
                  d: lastInput.map { t - $0 } ?? 0)
            lastInput = t
        }
        return b.rec
    }

    // MARK: Command Code

    static func parseCommandCode(path: String) -> AIFileRecord? {
        let b = RecordBuilder(.commandCode)
        var cwd: String?
        var lastInput: Double?
        lines(path) { obj in
            let t = time(obj["timestamp"])
            if obj["type"] as? String == "session" { cwd = obj["cwd"] as? String; return }
            guard obj["type"] as? String == "message", let msg = obj["message"] as? [String: Any] else { return }
            if msg["role"] as? String == "user" { lastInput = t; return }
            guard let u = obj["usage"] as? [String: Any], let t else { return }
            let input = int64(u["inputTokens"]), cached = int64(u["cacheReadTokens"])
            let uncached = input >= cached ? input - cached : input
            let id = ((msg["meta"] as? [String: Any])?["messageId"] as? String) ?? (obj["id"] as? String) ?? "\(t)"
            b.add(t: t, key: "cmd:\(id)", model: obj["model"] as? String ?? "command-code", project: cwd.map(projectName),
                  i: uncached, cr: cached, cw: int64(u["cacheWriteTokens"]), o: int64(u["outputTokens"]),
                  d: lastInput.map { t - $0 } ?? 0, usd: double(u["costUsd"]))
            lastInput = t
        }
        return b.rec
    }

    // MARK: Cline / Roo Code / Kilo Code

    /// `api_req_started` entries carry a JSON string with tokens and cost for one request.
    static func parseClineTask(path: String) -> AIFileRecord? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let messages = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return nil }
        let dir = URL(fileURLWithPath: path).deletingLastPathComponent()
        let taskID = dir.lastPathComponent
        var model = "unknown"
        if let meta = try? Data(contentsOf: dir.appendingPathComponent("task_metadata.json")),
           let obj = (try? JSONSerialization.jsonObject(with: meta)) as? [String: Any],
           let usage = obj["model_usage"] as? [[String: Any]], let last = usage.last?["model_id"] as? String {
            model = last
        }
        let b = RecordBuilder(.cline)
        for (idx, m) in messages.enumerated() {
            guard m["say"] as? String == "api_req_started",
                  let textJSON = (m["text"] as? String)?.data(using: .utf8),
                  let info = (try? JSONSerialization.jsonObject(with: textJSON)) as? [String: Any],
                  let t = time(m["ts"]) else { continue }
            var input = int64(info["tokensIn"])
            let cached = int64(info["cacheReads"])
            if info["apiProtocol"] as? String == "openai" {
                input = input >= cached ? input - cached : input   // Roo: OpenAI-style counts include cache
            }
            let next = idx + 1 < messages.count ? time(messages[idx + 1]["ts"]) : nil
            b.add(t: t, key: "cline:\(taskID):\(t)", model: model, project: nil,
                  i: input, cr: cached, cw: int64(info["cacheWrites"]), o: int64(info["tokensOut"]),
                  d: next.map { $0 - t } ?? 0, usd: double(info["cost"]))
        }
        return b.rec
    }
}
