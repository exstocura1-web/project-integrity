#!/usr/bin/env python3
"""Merge brain.provider/model into openclaw.json (inside container)."""
import json
import shutil
from datetime import datetime, timezone
from pathlib import Path

p = Path("/home/node/.openclaw/openclaw.json")
stamp = datetime.now(timezone.utc).strftime("%Y%m%d%H%M%S")
shutil.copy2(p, Path(f"/home/node/.openclaw/openclaw.json.bak.{stamp}"))
data = json.loads(p.read_text())
data["brain"] = {"provider": "openai", "model": "gpt-4.1"}
p.write_text(json.dumps(data, indent=2) + "\n")
print("merged brain openai/gpt-4.1")
