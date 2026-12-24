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

    static var tableDate: Date? {
        let url = FileManager.default.fileExists(atPath: overrideURL.path) ? overrideURL : bundledURL
        return url.flatMap { (try? FileManager.default.attributesOfItem(atPath: $0.path))?[.modificationDate] as? Date }
    }

    private static var bundledURL: URL? {
        if let url = Bundle.main.url(forResource: "model-prices", withExtension: "json") { return url }
        // Command-line harnesses: look next to the source tree.
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let url = here.appendingPathComponent("Resources/model-prices.json")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private static func load() -> [String: Price] {
        for url in [overrideURL, bundledURL].compactMap({ $0 }) {
            guard let data = try? Data(contentsOf: url),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let models = root["models"] as? [String: [Any]] else { continue }
            var out: [String: Price] = [:]
            for (name, arr) in models where arr.count >= 2 {
                func num(_ i: Int) -> Double? { i < arr.count ? (arr[i] as? NSNumber)?.doubleValue : nil }
                guard let i = num(0), let o = num(1) else { continue }
                out[name] = Price(input: i, output: o, cacheRead: num(2), cacheWrite: num(3), cacheWrite1h: num(4))
            }
            if !out.isEmpty { return out }
        }
        return [:]
    }

    /// Finds a price for names like "claude-opus-5-6", "Claude Opus 5.5 (Medium)", "claude-opus-5.5", "gpt-6.3-astra".
    static func price(for model: String) -> Price? {
        lock.lock()
        if let cached = _resolved[model] { lock.unlock(); return cached }
        lock.unlock()
        let t = table
        var base = model.lowercased()
        if let paren = base.firstIndex(of: "(") { base = String(base[..<paren]) }
        base = base.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "-")
        if let r = base.range(of: #"-20\d{6}$"#, options: .regularExpression) { base.removeSubrange(r) }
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
        if let usd = e.usd { return usd }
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
        let (data, response) = try await URLSession.shared.data(from: sourceURL)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let src = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw URLError(.badServerResponse)
        }
        let providers: Set<String> = ["anthropic", "openai", "gemini", "vertex_ai-language-models", "xai", "deepseek", "mistral"]
        var models: [String: [Any]] = [:]
        for (raw, any) in src {
            let name = raw.hasPrefix("gemini/") ? String(raw.dropFirst("gemini/".count)) : raw
            if raw != name && models[name.lowercased()] != nil { continue }
            guard !name.contains("/"), let v = any as? [String: Any],
                  let mode = v["mode"] as? String, mode == "chat" || mode == "responses",
                  let prov = v["litellm_provider"] as? String, providers.contains(prov),
                  let i = (v["input_cost_per_token"] as? NSNumber)?.doubleValue, i > 0,
                  let o = (v["output_cost_per_token"] as? NSNumber)?.doubleValue, o > 0 else { continue }
            let cr = (v["cache_read_input_token_cost"] as? NSNumber)?.doubleValue
            let cw = (v["cache_creation_input_token_cost"] as? NSNumber)?.doubleValue
            let cw1 = (v["cache_creation_input_token_cost_above_1hr"] as? NSNumber)?.doubleValue
            models[name.lowercased()] = [i * 1e6, o * 1e6, cr.map { $0 * 1e6 } ?? NSNull(), cw.map { $0 * 1e6 } ?? NSNull(), cw1.map { $0 * 1e6 } ?? NSNull()]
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
