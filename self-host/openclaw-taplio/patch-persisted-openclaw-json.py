#!/usr/bin/env python3
"""Persisted openclaw.json: OpenAI primary model + telegram allowlist (provider details from brain.yml)."""
import json
from pathlib import Path

p = Path("/home/node/.openclaw/openclaw.json")
d = json.loads(p.read_text())

# Drop invalid/partial models.providers if present (validated against strict schema)
if "models" in d and isinstance(d["models"], dict):
    prov = d["models"].get("providers")
    if isinstance(prov, dict) and "openai" in prov:
        o = prov.get("openai")
        if isinstance(o, dict) and ("baseUrl" not in o or "models" not in o):
            del prov["openai"]
            if not prov:
                del d["models"]
            elif not d["models"]:
                del d["models"]

ad = d.setdefault("agents", {}).setdefault("defaults", {})
ad.setdefault("model", {})["primary"] = "openai/gpt-4.1"
ad.setdefault("models", {})["openai/gpt-4.1"] = {"alias": "GPT"}

tg = d.setdefault("channels", {}).setdefault("telegram", {})
tg["enabled"] = True
tg["dmPolicy"] = "allowlist"
tg["allowFrom"] = ["tg:7593150539"]

p.write_text(json.dumps(d, indent=2) + "\n")
print("persisted_ok")
