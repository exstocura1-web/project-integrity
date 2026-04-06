#!/usr/bin/env python3
"""Run inside openclaw container: fix stale anthropic/claude -> openai/gpt-4.1."""
import json
from pathlib import Path

p = Path("/home/node/.openclaw/openclaw.json")
data = json.loads(p.read_text())


def walk(x):
    if isinstance(x, dict):
        for k, v in list(x.items()):
            kl = k.lower()
            if kl == "provider" and isinstance(v, str) and "anthropic" in v.lower():
                x[k] = "openai"
            elif kl == "model" and isinstance(v, str):
                vl = v.lower()
                if "claude" in vl or "anthropic" in vl:
                    x[k] = "gpt-4.1"
            else:
                walk(v)
    elif isinstance(x, list):
        for i in x:
            walk(i)


walk(data)
p.write_text(json.dumps(data, indent=2) + "\n")
print("patched openclaw.json")
