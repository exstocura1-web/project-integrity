#!/usr/bin/env python3
"""Merge Telegram DM allowlist into persisted openclaw.json (both agents)."""
import json
from pathlib import Path

p = Path("/home/node/.openclaw/openclaw.json")
d = json.loads(p.read_text())
tg = d.setdefault("channels", {}).setdefault("telegram", {})
tg["enabled"] = True
tg["dmPolicy"] = "allowlist"
tg["allowFrom"] = ["tg:7593150539"]
p.write_text(json.dumps(d, indent=2) + "\n")
print("telegram_allowlist_ok")
