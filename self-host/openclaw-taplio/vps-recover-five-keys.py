#!/usr/bin/env python3
"""On VPS: merge real values for five required keys from local backups/JSON into .env.
   Prints only key names and status — never secret values."""
from __future__ import annotations

import glob
import json
import os
import re
import sys

DIR = "/opt/openclaw-taplio"
KEYS = [
    "OPENAI_API_KEY",
    "TELEGRAM_BOT_TOKEN",
    "TELEGRAM_ALLOWED_CHAT_IDS",
    "TELEGRAM_OPS_BOT_TOKEN",
    "TELEGRAM_OPS_ALLOWED_CHAT_IDS",
]


def is_bad(v: str | None) -> bool:
    if v is None:
        return True
    s = v.strip()
    if not s:
        return True
    if "REPLACE_WITH" in s or "REPLACE_ME" in s:
        return True
    return False


def parse_env_file(path: str) -> dict[str, str]:
    out: dict[str, str] = {}
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                m = re.match(r"^([A-Z][A-Z0-9_]*)=(.*)$", line)
                if m:
                    out[m.group(1)] = m.group(2)
    except OSError:
        pass
    return out


def load_json_secrets(path: str) -> dict[str, str]:
    out: dict[str, str] = {}
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            j = json.load(f)
    except (OSError, json.JSONDecodeError):
        return out
    creds = j.get("credentials") or {}
    o = creds.get("openaiApiKey") or ""
    if not is_bad(str(o)):
        out["OPENAI_API_KEY"] = str(o)
    tg = j.get("telegram") or {}
    bt = tg.get("botToken") or ""
    if not is_bad(str(bt)):
        out["TELEGRAM_BOT_TOKEN"] = str(bt)
    ids = tg.get("allowedChatIds")
    if isinstance(ids, list) and ids:
        joined = ",".join(str(x) for x in ids)
        if not is_bad(joined):
            out["TELEGRAM_ALLOWED_CHAT_IDS"] = joined
    ops = j.get("opsAgent") or {}
    otg = ops.get("telegram") or {}
    obt = otg.get("botToken") or ""
    if not is_bad(str(obt)):
        out["TELEGRAM_OPS_BOT_TOKEN"] = str(obt)
    oids = otg.get("allowedChatIds")
    if isinstance(oids, list) and oids:
        ojoined = ",".join(str(x) for x in oids)
        if not is_bad(ojoined):
            out["TELEGRAM_OPS_ALLOWED_CHAT_IDS"] = ojoined
    return out


def collect_candidates() -> dict[str, str]:
    """Newest-first env backups, then other .env*, then JSON (only fill gaps)."""
    found: dict[str, str] = {}
    env_paths = sorted(
        glob.glob(os.path.join(DIR, ".env.bak.*")),
        key=os.path.getmtime,
        reverse=True,
    )
    for p in env_paths:
        for k, v in parse_env_file(p).items():
            if k in KEYS and k not in found and not is_bad(v):
                found[k] = v
    for p in sorted(glob.glob(os.path.join(DIR, ".env*"))):
        if p.endswith("/.env") or os.path.basename(p) == ".env":
            continue
        if not os.path.isfile(p):
            continue
        bn = os.path.basename(p)
        if bn == ".env" or not (bn.startswith(".env") or bn.endswith(".env")):
            pass
        if bn == ".env":
            continue
        for k, v in parse_env_file(p).items():
            if k in KEYS and k not in found and not is_bad(v):
                found[k] = v
    jp = os.path.join(DIR, "openclaw-agent.json")
    for k, v in load_json_secrets(jp).items():
        if k not in found and not is_bad(v):
            found[k] = v
    return found


def get_kv(env_lines: list[str], key: str) -> str | None:
    for line in reversed(env_lines):
        if line.startswith("#"):
            continue
        m = re.match(r"^([A-Z][A-Z0-9_]*)=(.*)$", line.rstrip("\n"))
        if m and m.group(1) == key:
            return m.group(2)
    return None


def set_kv(lines: list[str], key: str, val: str) -> list[str]:
    out: list[str] = []
    seen = False
    for line in lines:
        m = re.match(r"^([A-Z][A-Z0-9_]*)=", line)
        if m and m.group(1) == key:
            if not seen:
                out.append(f"{key}={val}\n")
                seen = True
            continue
        out.append(line if line.endswith("\n") else line + "\n")
    if not seen:
        out.append(f"{key}={val}\n")
    return out


def main() -> int:
    os.chdir(DIR)
    env_path = os.path.join(DIR, ".env")
    with open(env_path, encoding="utf-8", errors="replace") as f:
        lines = f.readlines()
    def snapshot_keys() -> dict[str, str | None]:
        text = [x.rstrip("\n") for x in lines]
        return {k: get_kv(text, k) for k in KEYS}

    cur = snapshot_keys()

    candidates = collect_candidates()
    patched: list[str] = []
    for k in KEYS:
        if not is_bad(cur.get(k)):
            continue
        if k in candidates and not is_bad(candidates[k]):
            lines = set_kv(lines, k, candidates[k])
            cur = snapshot_keys()
            patched.append(k)

    if patched:
        with open(env_path, "w", encoding="utf-8", newline="\n") as f:
            f.writelines(lines)
        os.chmod(env_path, 0o600)

    print("PATCHED_KEYS:" + ",".join(patched) if patched else "PATCHED_KEYS:")
    cur = snapshot_keys()
    missing = [k for k in KEYS if is_bad(cur.get(k))]
    if missing:
        print("STILL_MISSING:" + ",".join(missing))
        return 2
    print("STILL_MISSING:")
    return 0


if __name__ == "__main__":
    sys.exit(main())
