#!/usr/bin/env python3
"""Merge OpenAI primary model + provider key ref into persisted openclaw.json."""
import json
from pathlib import Path

p = Path("/home/node/.openclaw/openclaw.json")
d = json.loads(p.read_text())
ad = d.setdefault("agents", {}).setdefault("defaults", {})
ad.setdefault("model", {})["primary"] = "openai/gpt-4.1"
ad.setdefault("models", {})["openai/gpt-4.1"] = {"alias": "GPT"}
d.setdefault("models", {}).setdefault("providers", {})["openai"] = {
    "apiKey": {"source": "env", "provider": "default", "id": "OPENAI_API_KEY"}
}
p.write_text(json.dumps(d, indent=2) + "\n")
print("ok")
