#!/usr/bin/env bash
# Run on VPS: restore valid openclaw.json, add config.yml brain (OpenAI), optional compose env.
set -euo pipefail
cd /opt/openclaw-taplio

docker compose exec -T openclaw cp -a /home/node/.openclaw/openclaw.json.bak.20260401234941 /home/node/.openclaw/openclaw.json

docker compose exec -T openclaw sh -lc 'cat > /home/node/.openclaw/config.yml <<EOF
brain:
  provider: openai
  model: gpt-4.1
EOF
chmod 600 /home/node/.openclaw/config.yml'

if ! grep -q 'OPENCLAW_CONFIG=' docker-compose.yml; then
  python3 - <<'PY'
from pathlib import Path
p = Path("/opt/openclaw-taplio/docker-compose.yml")
t = p.read_text()
needle = "      - OPENCLAW_PROVIDER=${OPENCLAW_PROVIDER}\n"
ins = needle + "      - OPENCLAW_CONFIG=/home/node/.openclaw/config.yml\n"
if ins in t:
    raise SystemExit(0)
if needle not in t:
    raise SystemExit("needle not found")
p.write_text(t.replace(needle, ins, 1))
print("patched docker-compose.yml OPENCLAW_CONFIG")
PY
fi

docker compose up -d --force-recreate openclaw
echo DONE
