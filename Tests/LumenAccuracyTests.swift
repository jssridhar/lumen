import Foundation
import SQLite3

private final class TestRunner {
    private(set) var passed = 0
    private(set) var failed = 0

    func check(_ condition: Bool, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        if condition {
            passed += 1
        } else {
            failed += 1
            fputs("FAIL [\(line)]: \(message)\n", stderr)
        }
    }

    func approx(_ a: Double?, _ b: Double, tol: Double = 1e-6, _ message: String, line: UInt = #line) {
        guard let a else {
            failed += 1
            fputs("FAIL [\(line)]: \(message) (got nil, expected \(b))\n", stderr)
            return
        }
        check(abs(a - b) <= tol, "\(message) (got \(a), expected \(b))", line: line)
    }

    func finish() -> Never {
        print("LumenAccuracyTests: \(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}

@main
@MainActor
struct LumenAccuracyTests {
    static func main() {
        let t = TestRunner()
        let fm = FileManager.default
        let tmpRoot = fm.temporaryDirectory.appendingPathComponent("lumen-tests-\(UUID().uuidString)")
        try? fm.createDirectory(at: tmpRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpRoot) }

        testPricing(t)
        testISO8601(t)
        testClaudeParser(t, dir: tmpRoot)
        testCodexParser(t, dir: tmpRoot)
        testGeminiParser(t, dir: tmpRoot)
        testQwenParser(t, dir: tmpRoot)
        testGrokParser(t, dir: tmpRoot)
        testCommandCodeParser(t, dir: tmpRoot)
        testClineParser(t, dir: tmpRoot)
        testKiroParser(t, dir: tmpRoot)
        testSQLiteURIEncodingAndCutoffs(t, dir: tmpRoot)
        testPrivacyGuards(t)
        testScreenTimeFormat(t)
        testLocalIntelligenceFacts(t)

        t.finish()
    }

    private static func writeFile(_ url: URL, _ text: String) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! text.write(to: url, atomically: true, encoding: .utf8)
    }

    private static func execSQL(_ db: OpaquePointer?, _ sql: String) {
        var err: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &err)
        if rc != SQLITE_OK {
            let msg = err.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(err)
            fatalError("SQLite error (\(rc)): \(msg) in \(sql)")
        }
    }

    // MARK: - Pricing

    private static func testPricing(_ t: TestRunner) {
        let table = AIPricing.table
        t.check(table.count > 250, "Bundled price table should contain >250 models (got \(table.count))")
        t.check(table.keys.contains(where: { $0.contains("grok") }), "Price table includes Grok models")
        t.check(table.keys.contains(where: { $0.contains("qwen") }), "Price table includes Qwen models")
        t.check(table.keys.contains(where: { $0.contains("mistral") }), "Price table includes Mistral models")
        t.check(table.keys.contains(where: { $0.contains("deepseek") }), "Price table includes DeepSeek models")

        t.approx(AIPricing.price(for: "claude-sonnet-4-5")?.input, 3.0, "exact claude-sonnet-4-5 input price")
        t.approx(AIPricing.price(for: "claude-sonnet-4-5-20250929")?.input, 3.0, "dated claude-sonnet-4-5")
        t.approx(AIPricing.price(for: "claude-sonnet-4-5[1m]")?.input, 3.0, "context bracket suffix stripped")
        t.approx(AIPricing.price(for: "openrouter/anthropic/claude-sonnet-4-5")?.input, 3.0, "openrouter prefix stripped")
        t.approx(AIPricing.price(for: "us.anthropic.claude-sonnet-4-5-20250929-v1:0")?.input, 3.0, "Bedrock ID normalized")
        t.approx(AIPricing.price(for: "gpt-5-2025-08-07")?.input, 1.25, "ISO date suffix stripped")
        t.approx(AIPricing.price(for: "x-ai/grok-4.20")?.input, 1.25, "x-ai prefix stripped for grok-4.20")
        t.approx(AIPricing.price(for: "google/gemini-2.5-pro")?.input, 1.25, "google prefix stripped")
        t.approx(AIPricing.price(for: "qwen-coder")?.input, 0.3, "qwen-coder priced")
        t.approx(AIPricing.price(for: "mistral-5-0-flash")?.input, 0.21, "mistral-5-0-flash priced")
        t.check(AIPricing.price(for: "totally-unknown-model-xyz") == nil, "unknown model returns nil price")

        // 1-hour cache writes billed at $6/M instead of $3.75/M on claude-sonnet-4-5
        let ev1h = AIUsageEvent(t: 1000, k: 1, m: 0, p: -1, i: 1_000_000, cr: 1_000_000, cw: 1_000_000, o: 100_000, d: 5, cw1: 500_000)
        // 3.0 (in) + 0.3 (cr) + 0.5*3.75 (5m cw) + 0.5*6.0 (1h cw) + 0.1*15.0 (out) = 9.675
        t.approx(AIPricing.cost(of: ev1h, model: "claude-sonnet-4-5"), 9.675, "1h cache write billing")

        // Reported USD overrides calculated price when > 0
        let evUSD = AIUsageEvent(t: 1000, k: 2, m: 0, p: -1, i: 1_000_000, cr: 0, cw: 0, o: 100_000, d: 2, usd: 0.42)
        t.approx(AIPricing.cost(of: evUSD, model: "claude-sonnet-4-5"), 0.42, "positive reported USD overrides")

        // Reported USD == 0 falls back to price table
        let evZero = AIUsageEvent(t: 1000, k: 3, m: 0, p: -1, i: 1_000_000, cr: 0, cw: 0, o: 0, d: 2, usd: 0.0)
        t.approx(AIPricing.cost(of: evZero, model: "claude-sonnet-4-5"), 3.0, "$0 reported USD falls back to LiteLLM")

        // Stale partial override keeps all bundled models and uses newer bundled price on conflict
        let olderDate = Date(timeIntervalSince1970: 1_700_000_000)
        let newerDate = Date(timeIntervalSince1970: 1_800_000_000)
        let pOld = AIPricing.Price(input: 9.0, output: 18.0, cacheRead: nil, cacheWrite: nil, cacheWrite1h: nil)
        let pNew = AIPricing.Price(input: 3.0, output: 15.0, cacheRead: nil, cacheWrite: nil, cacheWrite1h: nil)
        let pExtra = AIPricing.Price(input: 1.25, output: 5.0, cacheRead: nil, cacheWrite: nil, cacheWrite1h: nil)
        let mergedStale = AIPricing.merge(
            bundled: ["shared": pNew, "grok-4.20": pExtra],
            bundledDate: newerDate,
            override: ["shared": pOld, "override-only": pOld],
            overrideDate: olderDate
        )
        t.check(mergedStale.count == 3, "stale override preserves bundled models and keeps unique override entries")
        t.approx(mergedStale["shared"]?.input, 3.0, "stale override does not shadow newer bundled price")
        t.approx(mergedStale["grok-4.20"]?.input, 1.25, "bundled-only model survives stale override")

        let mergedFresh = AIPricing.merge(
            bundled: ["shared": pOld, "grok-4.20": pExtra],
            bundledDate: olderDate,
            override: ["shared": pNew],
            overrideDate: newerDate
        )
        t.check(mergedFresh.count == 2, "newer partial override keeps bundled models")
        t.approx(mergedFresh["shared"]?.input, 3.0, "newer override wins on conflict")
    }

    // MARK: - ISO 8601

    private static func testISO8601(_ t: TestRunner) {
        let base = AIUsageScanner.parseISO8601("2026-12-24T07:30:17Z")
        let frac = AIUsageScanner.parseISO8601("2026-12-24T07:30:17.500Z")
        let plusColon = AIUsageScanner.parseISO8601("2026-12-24T13:00:17+05:30")
        let minusColon = AIUsageScanner.parseISO8601("2026-12-23T23:30:17-08:00")
        let plusCompact = AIUsageScanner.parseISO8601("2026-12-24T07:30:17+0000")
        let spaceSep = AIUsageScanner.parseISO8601("2026-12-24 07:30:17Z")

        t.check(base != nil, "Z timestamp parses")
        if let base {
            t.approx(frac, base + 0.5, "fractional seconds parsed")
            t.approx(plusColon, base, "+05:30 offset converts to UTC")
            t.approx(minusColon, base, "-08:00 offset converts to UTC")
            t.approx(plusCompact, base, "+0000 compact offset converts to UTC")
            t.approx(spaceSep, base, "space separator converts to UTC")
        }
        t.check(AIUsageScanner.parseISO8601("not-a-date") == nil, "malformed date returns nil")
        t.check(AIUsageScanner.parseISO8601("2026-13-40T99:00:00Z") == nil, "out-of-range date returns nil")
    }

    // MARK: - Claude Code

    private static func testClaudeParser(_ t: TestRunner, dir: URL) {
        let f = dir.appendingPathComponent("claude.jsonl")
        let part1 = [
            #"{"type": "user", "timestamp": "2026-12-24T10:00:00Z"}"#,
            #"{"type": "assistant", "requestId": "req1", "cwd": "/tmp/my-app", "timestamp": "2026-12-24T10:00:02Z", "message": {"id": "m1", "model": "claude-sonnet-4-5", "usage": {"input_tokens": 100, "cache_read_input_tokens": 500, "cache_creation_input_tokens": 200, "output_tokens": 50}}}"#,
            #"{"type":"assistant","cwd":"/tmp/my-app","timestamp":"2026-12-24T10:00:05Z","message":{"model":"<synthetic>","usage":{"input_tokens":999,"output_tokens":999}}}"#,
        ].joined(separator: "\n") + "\n"
        writeFile(f, part1)

        let r1 = AIUsageScanner.parseClaude(path: f.path, resume: nil)
        t.check(r1?.events.count == 1, "Claude skips <synthetic> and parses spaced JSON")
        t.check(r1?.events.first?.o == 50, "Claude chunk 1 output=50")
        t.approx(r1?.events.first?.d, 2.0, "Claude chunk 1 duration=2s")

        // Resume with grown streamed chunk + two distinct events missing requestId and message.id
        let part2 = part1 + [
            #"{"type":"assistant","requestId":"req1","cwd":"/tmp/my-app","timestamp":"2026-12-24T10:00:10Z","message":{"id":"m1","model":"claude-sonnet-4-5","usage":{"input_tokens":120,"cache_read_input_tokens":550,"cache_creation_input_tokens":220,"cache_creation":{"ephemeral_1h_input_tokens":100},"output_tokens":450}}}"#,
            #"{"type":"assistant","uuid":"u1","cwd":"/tmp/my-app","timestamp":"2026-12-24T10:00:12Z","message":{"model":"claude-sonnet-4-5","usage":{"input_tokens":10,"output_tokens":20}}}"#,
            #"{"type":"assistant","uuid":"u2","cwd":"/tmp/my-app","timestamp":"2026-12-24T10:00:14Z","message":{"model":"claude-sonnet-4-5","usage":{"input_tokens":15,"output_tokens":25}}}"#,
        ].joined(separator: "\n") + "\n"
        writeFile(f, part2)

        let r2 = AIUsageScanner.parseClaude(path: f.path, resume: r1)
        t.check(r2?.events.count == 3, "Claude merges streamed chunk and avoids collision on missing IDs (got \(r2?.events.count ?? -1))")
        if let e0 = r2?.events.first {
            t.check(e0.i == 120 && e0.cr == 550 && e0.cw == 220 && e0.o == 450 && e0.cw1 == 100, "Claude merges max of all token fields on resume")
            t.approx(e0.d, 10.0, "Claude recovers start time across resume (10s)")
        }
    }

    // MARK: - Codex

    private static func testCodexParser(_ t: TestRunner, dir: URL) {
        let f = dir.appendingPathComponent("codex-legacy.jsonl")
        let content = [
            #"{"timestamp":"2026-12-24T10:00:00Z","type":"session_meta","payload":{"cwd":"/tmp/proj"}}"#,
            #"{"timestamp":"2026-12-24T10:00:01Z","type":"turn_context","payload":{"model":"gpt-5"}}"#,
            #"{"timestamp":"2026-12-24T10:00:02Z","type":"event_msg","payload":{"type":"user_message"}}"#,
            #"{"timestamp":"2026-12-24T10:00:06Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1000,"cached_input_tokens":400,"output_tokens":200}}}}"#,
            #"{"timestamp":"2026-12-24T10:00:07Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1000,"cached_input_tokens":400,"output_tokens":200}}}}"#,
            #"{"timestamp":"2026-12-24T10:00:10Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":300,"cached_input_tokens":100,"output_tokens":50}}}}"#,
        ].joined(separator: "\n") + "\n"
        writeFile(f, content)
        let r = AIUsageScanner.parseCodex(path: f.path)
        t.check(r?.events.count == 2, "Codex skips exact duplicate and handles counter reset (got \(r?.events.count ?? -1))")
        if let events = r?.events, events.count == 2 {
            t.check(events[0].i == 600 && events[0].cr == 400 && events[0].o == 200, "Codex event 0 deltas correct")
            t.check(events[1].i == 200 && events[1].cr == 100 && events[1].o == 50, "Codex event 1 reset delta correct")
        }
    }

    // MARK: - Gemini CLI

    private static func testGeminiParser(_ t: TestRunner, dir: URL) {
        let f = dir.appendingPathComponent("gemini-proj/chats/session-1.jsonl")
        let content = [
            #"{"type":"user","timestamp":"2026-12-24T10:00:00Z"}"#,
            #"{"type":"gemini","id":"g1","model":"gemini-2.5-pro","timestamp":"2026-12-24T10:00:01Z"}"#,
            #"{"$patch":{"id":"g1","timestamp":"2026-12-24T10:00:05Z","tokens":{"input":1000,"cached":300,"output":200,"thoughts":50}}}"#,
        ].joined(separator: "\n") + "\n"
        writeFile(f, content)
        let r = AIUsageScanner.parseGemini(path: f.path)
        t.check(r?.events.count == 1, "Gemini merges partial $patch without type field")
        if let e = r?.events.first {
            t.check(e.i == 700 && e.cr == 300 && e.o == 250, "Gemini token math (input-cached, output+thoughts)")
            t.check(r?.models.first == "gemini-2.5-pro", "Gemini preserves model from initial record")
            t.approx(e.d, 5.0, "Gemini duration from user message")
        }
    }

    // MARK: - Qwen Code

    private static func testQwenParser(_ t: TestRunner, dir: URL) {
        let f = dir.appendingPathComponent("qwen.jsonl")
        let content = [
            #"{"type":"user","timestamp":"2026-12-24T10:00:00Z"}"#,
            #"{"type":"assistant","uuid":"q1","model":"qwen-coder","cwd":"/tmp/qapp","timestamp":"2026-12-24T10:00:04Z","usageMetadata":{"promptTokenCount":1200,"cachedContentTokenCount":800,"candidatesTokenCount":100,"thoughtsTokenCount":40}}"#,
        ].joined(separator: "\n") + "\n"
        writeFile(f, content)
        let r = AIUsageScanner.parseQwen(path: f.path)
        t.check(r?.events.count == 1, "Qwen parses assistant usageMetadata")
        if let e = r?.events.first {
            t.check(e.i == 400 && e.cr == 800 && e.o == 140, "Qwen uncached input and thoughts output")
        }
    }

    // MARK: - Grok

    private static func testGrokParser(_ t: TestRunner, dir: URL) {
        let f = dir.appendingPathComponent("my%20app/s1/updates.jsonl")
        let content = [
            #"{"timestamp":"2026-12-24T10:00:00Z","params":{"sessionId":"s1","update":{"sessionUpdate":"turn_completed","prompt_id":"p1","usage":{"modelUsage":{"grok-4.20":{"inputTokens":1000,"cachedReadTokens":200,"outputTokens":100,"apiDurationMs":2000,"modelCalls":2,"costUsdTicks":250000000}}}}}}"#,
            #"{"timestamp":"2026-12-24T10:01:00Z","params":{"sessionId":"s1","update":{"sessionUpdate":"turn_completed","prompt_id":"p2","usage":{"modelUsage":{"grok-4.20":{"inputTokens":500,"cachedReadTokens":100,"outputTokens":50,"apiDurationMs":1000,"costUsdTicks":0}}}}}}"#,
        ].joined(separator: "\n") + "\n"
        writeFile(f, content)
        let r = AIUsageScanner.parseGrok(path: f.path)
        t.check(r?.events.count == 2, "Grok parses both turns")
        if let events = r?.events, events.count == 2 {
            t.approx(events[0].usd, 0.025, "Grok costUsdTicks converts to USD")
            t.check(events[0].i == 800 && events[0].cr == 200 && events[0].n == 2, "Grok event 0 tokens/calls")
            t.check(events[1].usd == nil, "Grok costUsdTicks==0 normalizes to nil for fallback pricing")
        }
    }

    // MARK: - Command Code

    private static func testCommandCodeParser(_ t: TestRunner, dir: URL) {
        let f = dir.appendingPathComponent("cmd.jsonl")
        let content = [
            #"{"type":"session","cwd":"/tmp/cc-app"}"#,
            #"{"type":"message","timestamp":"2026-12-24T10:00:00Z","message":{"role":"user"}}"#,
            #"{"type":"message","id":"c1","model":"claude-sonnet-4-5","timestamp":"2026-12-24T10:00:04Z","message":{"role":"assistant"},"usage":{"inputTokens":1000,"cacheReadTokens":400,"cacheWriteTokens":100,"outputTokens":80,"costUsd":0}}"#,
            #"{"type":"message","id":"c2","model":"claude-sonnet-4-5","timestamp":"2026-12-24T10:00:08Z","message":{"role":"assistant"},"usage":{"inputTokens":200,"cacheReadTokens":900,"cacheWriteTokens":0,"outputTokens":40,"costUsd":0.12}}"#,
        ].joined(separator: "\n") + "\n"
        writeFile(f, content)
        let r = AIUsageScanner.parseCommandCode(path: f.path)
        t.check(r?.events.count == 2, "Command Code parses both messages")
        if let events = r?.events, events.count == 2 {
            t.check(events[0].i == 600 && events[0].usd == nil, "Command Code subtracts cache when inclusive and clears $0")
            t.check(events[1].i == 200 && events[1].usd == 0.12, "Command Code keeps uncached input when input < cached")
        }
    }

    // MARK: - Cline / Roo Code

    private static func testClineParser(_ t: TestRunner, dir: URL) {
        let taskDir = dir.appendingPathComponent("cline-task-1")
        let meta = #"{"model_usage":[{"model_id":"claude-sonnet-4-5"}]}"#
        let msgs = #"[{"ts":1766570400000,"say":"api_req_started","text":"{\"tokensIn\":1000,\"cacheReads\":300,\"cacheWrites\":50,\"tokensOut\":100,\"apiProtocol\":\"openai\",\"cost\":0}"},{"ts":1766570403000,"say":"text"},{"ts":1766570410000,"say":"api_req_started","text":"{\"tokensIn\":200,\"cacheReads\":900,\"cacheWrites\":0,\"tokensOut\":80,\"apiProtocol\":\"anthropic\",\"cost\":0.05}"},{"ts":1766570414000,"say":"text"}]"#
        writeFile(taskDir.appendingPathComponent("task_metadata.json"), meta)
        let ui = taskDir.appendingPathComponent("ui_messages.json")
        writeFile(ui, msgs)
        let r = AIUsageScanner.parseClineTask(path: ui.path)
        t.check(r?.events.count == 2, "Cline parses 2 api_req_started entries")
        if let events = r?.events, events.count == 2 {
            t.check(events[0].i == 700 && events[0].usd == nil, "Roo openai subtracts cache and clears $0")
            t.check(events[1].i == 200 && events[1].usd == 0.05, "Cline anthropic keeps uncached input and positive cost")
        }
    }

    // MARK: - Kiro CLI

    private static func testKiroParser(_ t: TestRunner, dir: URL) {
        let f = dir.appendingPathComponent("kiro.json")
        let json = #"{"session_id":"k1","cwd":"/tmp/kapp","session_state":{"rts_model_state":{"model_info":{"model_id":"auto"}},"conversation_metadata":{"user_turn_metadatas":[{"end_timestamp":"2026-12-24T10:00:00Z","metering_usage":[{"value":2.5}],"total_request_count":3,"result":{"Ok":{"id":"t1"}}}]}}}"#
        writeFile(f, json)
        let r = AIUsageScanner.parseKiro(path: f.path)
        t.check(r?.events.count == 1, "Kiro parses user_turn_metadatas")
        if let e = r?.events.first {
            t.approx(e.c, 2.5, tol: 1e-4, "Kiro credits")
            t.approx(e.usd, 2.5 * AIUsageScanner.kiroUSDPerCredit, tol: 1e-5, "Kiro USD conversion")
            t.check(e.n == 3, "Kiro total_request_count preserved")
        }
    }

    // MARK: - SQLite URI percent-encoding + cutoffs

    private static func testSQLiteURIEncodingAndCutoffs(_ t: TestRunner, dir: URL) {
        let encoded = AIUsageScanner.sqliteReadOnlyURI(for: "/tmp/a #b?c%d/test.db")
        t.check(encoded == "file:/tmp/a %23b%3Fc%25d/test.db?mode=ro", "SQLite URI escapes %, ?, #")

        let trickyDir = dir.appendingPathComponent("dir #1 %test?q")
        try! FileManager.default.createDirectory(at: trickyDir, withIntermediateDirectories: true)
        let now = 1_766_570_400.0
        let oldTs = now - 60 * 86_400
        let recentTs = now - 86_400
        let cutoff = now - 30 * 86_400

        // Devin SQLite fixture
        let devinDB = trickyDir.appendingPathComponent("sessions.db")
        var db: OpaquePointer?
        t.check(sqlite3_open(devinDB.path, &db) == SQLITE_OK, "create temp Devin SQLite DB")
        execSQL(db, "CREATE TABLE sessions (id TEXT, working_directory TEXT, hidden INT);")
        execSQL(db, "CREATE TABLE message_nodes (session_id TEXT, chat_message TEXT);")
        execSQL(db, "INSERT INTO sessions VALUES ('s1', '/tmp/devproj', 0);")
        let oldMsg = #"{"metadata":{"request_id":"old","created_at":\#(Int64(oldTs)),"generation_model":"claude-sonnet-4-5","metrics":{"input_tokens":100,"output_tokens":10}}}"#
        let newMsg = #"{"metadata":{"request_id":"new","created_at":\#(Int64(recentTs)),"generation_model":"claude-sonnet-4-5","metrics":{"input_tokens":200,"output_tokens":20,"total_time_ms":2000}}}"#
        execSQL(db, "INSERT INTO message_nodes VALUES ('s1', '\(oldMsg)');")
        execSQL(db, "INSERT INTO message_nodes VALUES ('s1', '\(newMsg)');")
        sqlite3_close(db)

        let devinRec = AIUsageScanner.parseDevin(path: devinDB.path, cutoff: cutoff)
        t.check(devinRec?.events.count == 1 && devinRec?.events.first?.i == 200, "Devin opens tricky URI path and applies cutoff")

        // Copilot SQLite fixture
        let copilotDB = trickyDir.appendingPathComponent("session-store.db")
        var cdb: OpaquePointer?
        t.check(sqlite3_open(copilotDB.path, &cdb) == SQLITE_OK, "create temp Copilot SQLite DB")
        execSQL(cdb, "CREATE TABLE sessions (id TEXT, cwd TEXT);")
        execSQL(cdb, "CREATE TABLE assistant_usage_events (id TEXT, session_id TEXT, model TEXT, input_tokens INT, output_tokens INT, cache_read_tokens INT, cache_write_tokens INT, duration_ms REAL, created_at REAL);")
        execSQL(cdb, "INSERT INTO sessions VALUES ('cs1', '/tmp/copproj');")
        execSQL(cdb, "INSERT INTO assistant_usage_events VALUES ('old','cs1','gpt-5',500,50,100,0,1000,\(oldTs));")
        execSQL(cdb, "INSERT INTO assistant_usage_events VALUES ('new','cs1','gpt-5',300,60,900,0,1500,\(recentTs));")
        sqlite3_close(cdb)

        let copRec = AIUsageScanner.parseCopilot(path: copilotDB.path, cutoff: cutoff)
        t.check(copRec?.events.count == 1 && copRec?.events.first?.i == 300, "Copilot opens tricky URI path, applies cutoff, keeps uncached input")

        // OpenCode SQLite fixture
        let ocDB = trickyDir.appendingPathComponent("opencode.db")
        var odb: OpaquePointer?
        t.check(sqlite3_open(ocDB.path, &odb) == SQLITE_OK, "create temp OpenCode SQLite DB")
        execSQL(odb, "CREATE TABLE message (id TEXT, time_created INT, data TEXT);")
        let ocNew = #"{"role":"assistant","modelID":"claude-sonnet-4-5","tokens":{"input":100,"output":25,"reasoning":5,"cache":{"read":50,"write":0}},"time":{"created":\#(Int64(recentTs * 1000)),"completed":\#(Int64(recentTs * 1000 + 2000))},"path":{"cwd":"/tmp/oc"},"cost":0}"#
        execSQL(odb, "INSERT INTO message VALUES ('old', \(Int64(oldTs * 1000)), '\(ocNew)');")
        execSQL(odb, "INSERT INTO message VALUES ('new', \(Int64(recentTs * 1000)), '\(ocNew)');")
        sqlite3_close(odb)

        let ocRec = AIUsageScanner.parseOpenCode(path: ocDB.path, cutoff: cutoff)
        t.check(ocRec?.events.count == 1 && ocRec?.events.first?.o == 30 && ocRec?.events.first?.usd == nil, "OpenCode opens tricky URI path, applies cutoff, clears $0")
    }

    // MARK: - Privacy guards & formatting

    private static func testPrivacyGuards(_ t: TestRunner) {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let protected = [
            "Desktop", "Documents/work", "Downloads", "Pictures", "Movies", "Music", ".Trash",
            "Library/CloudStorage", "Library/Mobile Documents", "Library/Mail", "Library/Safari",
            "Library/Messages", "Library/Application Support/MobileSync",
        ]
        for rel in protected {
            t.check(PermissionChecker.isPrivacyProtected("\(home)/\(rel)"), "isPrivacyProtected blocks ~/\(rel)")
        }
        t.check(!PermissionChecker.isPrivacyProtected("\(home)/Library/Caches"), "Library/Caches remains readable without FDA")
    }

    private static func testScreenTimeFormat(_ t: TestRunner) {
        t.check(ScreenTimeTracker.format(20) == "<1m", "20s formats as <1m")
        t.check(ScreenTimeTracker.format(900) == "15m", "900s formats as 15m")
        t.check(ScreenTimeTracker.format(3600) == "1h", "3600s formats as 1h")
        t.check(ScreenTimeTracker.format(5400) == "1h 30m", "5400s formats as 1h 30m")
    }

    // MARK: - Local Intelligence (FoundationModels gating & deterministic facts)

    private static func testLocalIntelligenceFacts(_ t: TestRunner) {
        let detected = LocalIntelligence.detectStatus()
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            t.check(detected != .unsupportedOS, "macOS 26+ SDK reports live FoundationModels status (got \(detected))")
        } else {
            t.check(detected == .unsupportedOS, "macOS <26 reports .unsupportedOS")
        }
        #else
        t.check(detected == .unsupportedOS, "SDK without FoundationModels reports .unsupportedOS")
        #endif
        t.check(!LocalModelStatus.unsupportedOS.shouldShowSettingsSection, "unsupportedOS hides Settings section")
        t.check(!LocalModelStatus.deviceNotEligible.shouldShowSettingsSection, "deviceNotEligible hides Settings section")
        t.check(LocalModelStatus.appleIntelligenceDisabled.shouldShowSettingsSection, "appleIntelligenceDisabled shows Settings section")
        t.check(LocalModelStatus.downloading.shouldShowSettingsSection, "downloading shows Settings section")
        t.check(LocalModelStatus.available.isAvailable, "available reports isAvailable == true")

        let now = Date()
        let cal = Calendar.current
        let healthySys = SystemMonitorSnapshot(
            cpuPercent: 18, loadAverage: (1.2, 1.1, 1.0), coreCount: 10,
            memoryUsedBytes: 12_000_000_000, memoryTotalBytes: 32_000_000_000,
            appMemoryBytes: 7_000_000_000, wiredBytes: 3_000_000_000, compressedBytes: 2_000_000_000,
            swapUsedBytes: 0, swapTotalBytes: 0, pressure: .normal, topApps: [], aiApps: []
        )
        let healthyDisk = StorageSnapshot(
            scannedAt: now, volumeName: "Macintosh HD",
            totalBytes: 500_000_000_000, usedBytes: 300_000_000_000, freeBytes: 200_000_000_000,
            purgeableBytes: 5_000_000_000, vmSwapBytes: 0,
            categories: [], topHogs: [], reclaimables: [], totalReclaimableBytes: 0,
            permissionWarnings: [], scanDurationSeconds: 1.0
        )
        t.check(LumenFacts.detectAnomalies(ai: nil, sys: healthySys, disk: healthyDisk, history: []).isEmpty, "healthy baseline produces zero anomalies")

        var claude = AIProviderSummary(provider: .claude, hasData: true)
        claude.today.cost = 18.0
        claude.week.cost = 21.0 // $3/day avg -> 6x spike today
        claude.limits = AIRateLimits(
            capturedAt: now,
            primary: AIRateWindow(usedPercent: 92, windowMinutes: 300, resetsAt: nil),
            secondary: nil,
            plan: "max",
            source: "test"
        )
        let d0 = cal.startOfDay(for: now)
        let d1 = cal.date(byAdding: .day, value: -1, to: d0)!
        let d2 = cal.date(byAdding: .day, value: -2, to: d0)!
        let spikeSummary = AIUsageSummary(
            generatedAt: now,
            providers: [claude],
            daily: [
                AIDailyPoint(day: d0, provider: .claude, tokens: 500_000, output: 10_000, cost: 18.0),
                AIDailyPoint(day: d1, provider: .claude, tokens: 100_000, output: 3_000, cost: 4.0),
                AIDailyPoint(day: d2, provider: .claude, tokens: 100_000, output: 3_000, cost: 4.0),
            ],
            hourly: [],
            projects: [],
            sources: [],
            scanSeconds: 0.1,
            filesIndexed: 2
        )
        let stressedSys = SystemMonitorSnapshot(
            cpuPercent: 92, loadAverage: (8.5, 6.2, 4.1), coreCount: 10,
            memoryUsedBytes: 30_000_000_000, memoryTotalBytes: 32_000_000_000,
            appMemoryBytes: 18_000_000_000, wiredBytes: 4_000_000_000, compressedBytes: 8_000_000_000,
            swapUsedBytes: 8_000_000_000, swapTotalBytes: 10_000_000_000, pressure: .warning,
            topApps: [AppResourceSample(name: "Xcode", cpuPercent: 45, memoryBytes: 9_000_000_000, processCount: 4, aiProvider: nil)],
            aiApps: []
        )
        var lowDisk = healthyDisk
        lowDisk.freeBytes = 12_000_000_000
        let anomalies = LumenFacts.detectAnomalies(ai: spikeSummary, sys: stressedSys, disk: lowDisk, history: [])
        let ids = Set(anomalies.map(\.id))
        t.check(ids.contains("memory-pressure"), "detects memory pressure / high swap anomaly")
        t.check(ids.contains("low-disk"), "detects low free disk anomaly")
        t.check(ids.contains("limit-claude"), "detects 92% rate limit anomaly")
        t.check(ids.contains("spend-spike-today"), "detects today AI spend spike anomaly")

        let spike = LumenFacts.findSpendSpike(in: spikeSummary)
        t.check(spike != nil && spike?.topProvider == .claude, "findSpendSpike detects 4.5x peak day on Claude")

        let steadySummary = AIUsageSummary(
            generatedAt: now,
            providers: [claude],
            daily: [
                AIDailyPoint(day: d0, provider: .claude, tokens: 100_000, output: 3_000, cost: 5.0),
                AIDailyPoint(day: d1, provider: .claude, tokens: 100_000, output: 3_000, cost: 5.5),
            ],
            hourly: [],
            projects: [],
            sources: [],
            scanSeconds: 0.1,
            filesIndexed: 2
        )
        t.check(LumenFacts.findSpendSpike(in: steadySummary) == nil, "findSpendSpike returns nil for steady spend")

        let parsed = LumenFacts.parseGoalCleanupSelection(
            "IDS: xcode-dd, fake-id, npm-cache\nNOTE: Frees 14.2 GB without touching Docker.",
            validIDs: Set(["xcode-dd", "npm-cache", "docker"])
        )
        t.check(parsed.ids == ["xcode-dd", "npm-cache"], "parseGoalCleanupSelection filters out hallucinated IDs")
        t.check(parsed.note.contains("Docker"), "parseGoalCleanupSelection preserves note")

        t.check(LumenFacts.parseCommandFast("why is my mac slow?")?.action == .diagnoseSystem, "fast command routes slow query to diagnoseSystem")
        t.check(LumenFacts.parseCommandFast("show safe caches")?.hogFilterRaw == "Safe Cache", "fast command routes safe caches filter")
        t.check(LumenFacts.parseCommandFast("draft standup")?.action == .draftStandup, "fast command routes standup draft")
        t.check(LumenFacts.parseCommandFast("what did i spend on claude?")?.isQuestion == true, "fast command marks spend question for Q&A")

        let hog = FolderItem(
            name: "Caches",
            path: "/tmp/Caches",
            bytes: 4_000_000_000,
            category: .caches,
            topChildren: [FolderChild(name: "CoreSimulator", path: "/tmp/Caches/CoreSimulator", bytes: 3_000_000_000, isDirectory: true)]
        )
        let folderPrompt = LumenFacts.folderExplainPrompt(item: hog)
        t.check(folderPrompt.contains("CoreSimulator") && folderPrompt.contains("4.0 GB"), "folderExplainPrompt includes metadata and child names")

        let ctx = LumenFacts.qaContext(ai: spikeSummary, sys: stressedSys, screenTimeToday: [], screenTimeWeek: [], disk: lowDisk, history: [])
        t.check(ctx.count <= LumenFacts.maxQAContextChars && ctx.contains("Claude"), "qaContext stays within 4K-safe character budget")
    }
}
