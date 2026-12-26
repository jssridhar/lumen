#!/usr/bin/env python3
"""Regenerate Resources/model-prices.json from LiteLLM's public price table (USD per 1M tokens)."""
import json, os, sys, urllib.request
URL = "https://raw.githubusercontent.com/BerriAI/litellm/main/model_prices_and_context_window.json"
src = json.load(open(sys.argv[1])) if len(sys.argv) > 1 else json.load(urllib.request.urlopen(URL))
PROVIDERS = ("anthropic", "openai", "gemini", "vertex_ai-language-models", "xai", "deepseek", "mistral", "dashscope")
PREFIXES = ("gemini/", "xai/", "deepseek/", "mistral/", "dashscope/")
out = {}
for pass_idx in (0, 1):
    for raw, v in src.items():
        if not isinstance(v, dict):
            continue
        name = raw
        had_prefix = False
        for pfx in PREFIXES:
            if raw.startswith(pfx):
                name = raw[len(pfx):]
                had_prefix = True
                break
        if (pass_idx == 0 and had_prefix) or (pass_idx == 1 and not had_prefix):
            continue
        key = name.lower()
        if had_prefix and key in out:
            continue
        if "/" in name or v.get("mode") not in ("chat", "responses"):
            continue
        if v.get("litellm_provider") not in PROVIDERS:
            continue
        ic, oc = v.get("input_cost_per_token"), v.get("output_cost_per_token")
        if not ic or not oc:
            continue
        m = lambda x: round(x * 1e6, 6) if x is not None else None
        out[key] = [m(ic), m(oc), m(v.get("cache_read_input_token_cost")), m(v.get("cache_creation_input_token_cost")),
                    m(v.get("cache_creation_input_token_cost_above_1hr"))]
path = os.path.join(os.path.dirname(__file__), "..", "Resources", "model-prices.json")
json.dump({"source": URL, "perMillion": ["input", "output", "cacheRead", "cacheWrite", "cacheWrite1h"], "models": dict(sorted(out.items()))},
          open(path, "w"), indent=0, separators=(",", ":"))
print(f"wrote {len(out)} models to {os.path.normpath(path)}")
