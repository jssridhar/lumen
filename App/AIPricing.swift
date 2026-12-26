import Foundation

/// API list prices (USD per 1M tokens) used to estimate what your token usage would cost at pay-as-you-go rates.
/// Bundled from LiteLLM's public price table (`scripts/update_prices.py`); "Update Prices" in the app refreshes it.
enum AIPricing {
    struct Price: Sendable {
        let input: Double
        let output: Double
        let cacheRead: Double?
        let cacheWrite: Double?
        let cacheWrite1h: Double?
    }

    static let sourceURL = URL(string: "https://raw.githubusercontent.com/BerriAI/litellm/main/model_prices_and_context_window.json")!

    static var overrideURL: URL {
        AIUsageScanner.cacheURL.deletingLastPathComponent().appendingPathComponent("model-prices.json")
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var _table: [String: Price]?
    nonisolated(unsafe) private static var _resolved: [String: Price?] = [:]

    static var table: [String: Price] {
        lock.lock(); defer { lock.unlock() }
        if let t = _table { return t }
        let t = load()
        _table = t
        return t
    }

    private static func modDate(of url: URL?) -> Date? {
        guard let url else { return nil }
        return (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    static var tableDate: Date? {
        let dates = [modDate(of: overrideURL), modDate(of: bundledURL)].compactMap { $0 }
        return dates.max()
    }

    private static var bundledURL: URL? {
        if let url = Bundle.main.url(forResource: "model-prices", withExtension: "json") { return url }
        // Command-line harnesses: look next to the source tree.
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let url = here.appendingPathComponent("Resources/model-prices.json")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private static func parseTable(at url: URL) -> [String: Price] {
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = root["models"] as? [String: [Any]] else { return [:] }
        var out: [String: Price] = [:]
        for (name, arr) in models where arr.count >= 2 {
            func num(_ i: Int) -> Double? { i < arr.count ? (arr[i] as? NSNumber)?.doubleValue : nil }
            guard let i = num(0), let o = num(1) else { continue }
            out[name] = Price(input: i, output: o, cacheRead: num(2), cacheWrite: num(3), cacheWrite1h: num(4))
        }
        return out
    }

    /// Combines bundled and cached price tables so new bundled models are never shadowed by an older override.
    static func merge(
        bundled: [String: Price],
        bundledDate: Date?,
        override: [String: Price],
        overrideDate: Date?
    ) -> [String: Price] {
        if override.isEmpty { return bundled }
        if bundled.isEmpty { return override }
        var out = bundled
        if (overrideDate ?? .distantPast) > (bundledDate ?? .distantPast) {
            out.merge(override) { _, new in new }
        } else {
            out.merge(override) { existing, _ in existing }
        }
        return out
    }

    private static func load() -> [String: Price] {
        let bundled = bundledURL.map { parseTable(at: $0) } ?? [:]
        let override = parseTable(at: overrideURL)
        return merge(
            bundled: bundled,
            bundledDate: modDate(of: bundledURL),
            override: override,
            overrideDate: modDate(of: overrideURL)
        )
    }

    /// Finds a price for names like "claude-opus-5-6", "Claude Opus 5.5 (Medium)", "claude-sonnet-4-5[1m]",
    /// "openrouter/anthropic/claude-sonnet-4-5", "us.anthropic.claude-sonnet-4-5-20250929-v1:0", "x-ai/grok-4".
    static func price(for model: String) -> Price? {
        lock.lock()
        if let cached = _resolved[model] { lock.unlock(); return cached }
        lock.unlock()
        let t = table
        var base = model.lowercased()
        if let paren = base.firstIndex(of: "(") { base = String(base[..<paren]) }
        if let bracket = base.firstIndex(of: "[") { base = String(base[..<bracket]) }
        base = base.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "-")
        if let slash = base.lastIndex(of: "/") {
            base = String(base[base.index(after: slash)...])
        }
        let bedrockPrefixes = ["us.", "eu.", "ap.", "global.", "anthropic.", "amazon.", "meta."]
        var stripped = true
        while stripped {
            stripped = false
            for pfx in bedrockPrefixes where base.hasPrefix(pfx) {
                base = String(base.dropFirst(pfx.count))
                stripped = true
                break
            }
        }
        if let r = base.range(of: #"-v\d+:\d+$"#, options: .regularExpression) { base.removeSubrange(r) }
        if let r = base.range(of: #":\d+$"#, options: .regularExpression) { base.removeSubrange(r) }
        if let r = base.range(of: #"-20\d{6}$"#, options: .regularExpression) { base.removeSubrange(r) }
        if let r = base.range(of: #"-\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) { base.removeSubrange(r) }
        let candidates = [base, base.replacingOccurrences(of: ".", with: "-")]
        var found: Price?
        for c in candidates { if let p = t[c] { found = p; break } }
        if found == nil {
            // Longest known name that prefixes this one, e.g. "claude-opus-5-6-thinking" -> "claude-opus-5-6".
            var bestLen = 0
            for c in candidates {
                for (name, p) in t where name.count > bestLen && c.hasPrefix(name) && c.dropFirst(name.count).first.map({ $0 == "-" }) ?? true {
                    found = p
                    bestLen = name.count
                }
            }
        }
        lock.lock(); _resolved[model] = found; lock.unlock()
        return found
    }

    private static func resetCache() {
        lock.lock(); _table = nil; _resolved = [:]; lock.unlock()
    }

    /// USD for one event. Returns nil when the model has no known price.
    static func cost(of e: AIUsageEvent, model: String) -> Double? {
        if let usd = e.usd, usd > 0 { return usd }
        guard let p = price(for: model) else { return e.c != nil ? 0 : nil }
        let cr = p.cacheRead ?? p.input * 0.1
        let cw = p.cacheWrite ?? p.input * 1.25
        // Anthropic bills 1-hour cache writes at 2x input instead of 1.25x.
        let cw1h = p.cacheWrite1h ?? p.input * 2
        let long = min(e.cw, e.cw1 ?? 0)
        return (Double(e.i) * p.input + Double(e.cr) * cr + Double(e.cw - long) * cw + Double(long) * cw1h
                + Double(e.o) * p.output) / 1_000_000
    }

    /// Downloads the latest LiteLLM table and stores a trimmed copy in Application Support.
    static func update() async throws -> Int {
        let req = URLRequest(url: sourceURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let src = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw URLError(.badServerResponse)
        }
        let providers: Set<String> = ["anthropic", "openai", "gemini", "vertex_ai-language-models", "xai", "deepseek", "mistral", "dashscope"]
        let prefixes = ["gemini/", "xai/", "deepseek/", "mistral/", "dashscope/"]
        var models: [String: [Any]] = [:]
        // Prefer unprefixed canonical entries over prefixed duplicates across two passes.
        for pass in 0...1 {
            for (raw, any) in src {
                var name = raw
                var hadPrefix = false
                for pfx in prefixes where raw.hasPrefix(pfx) {
                    name = String(raw.dropFirst(pfx.count))
                    hadPrefix = true
                    break
                }
                if (pass == 0 && hadPrefix) || (pass == 1 && !hadPrefix) { continue }
                let key = name.lowercased()
                if hadPrefix && models[key] != nil { continue }
                guard !name.contains("/"), let v = any as? [String: Any],
                      let mode = v["mode"] as? String, mode == "chat" || mode == "responses",
                      let prov = v["litellm_provider"] as? String, providers.contains(prov),
                      let i = (v["input_cost_per_token"] as? NSNumber)?.doubleValue, i > 0,
                      let o = (v["output_cost_per_token"] as? NSNumber)?.doubleValue, o > 0 else { continue }
                let cr = (v["cache_read_input_token_cost"] as? NSNumber)?.doubleValue
                let cw = (v["cache_creation_input_token_cost"] as? NSNumber)?.doubleValue
                let cw1 = (v["cache_creation_input_token_cost_above_1hr"] as? NSNumber)?.doubleValue
                models[key] = [i * 1e6, o * 1e6, cr.map { $0 * 1e6 } ?? NSNull(), cw.map { $0 * 1e6 } ?? NSNull(), cw1.map { $0 * 1e6 } ?? NSNull()]
            }
        }
        guard models.count > 20 else { throw URLError(.cannotParseResponse) }
        let out: [String: Any] = ["source": sourceURL.absoluteString, "perMillion": ["input", "output", "cacheRead", "cacheWrite", "cacheWrite1h"], "models": models]
        let json = try JSONSerialization.data(withJSONObject: out, options: [.sortedKeys])
        try FileManager.default.createDirectory(at: overrideURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try json.write(to: overrideURL, options: .atomic)
        resetCache()
        return models.count
    }
}
