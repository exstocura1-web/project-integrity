#!/usr/bin/env bash
# Run ON VPS only. Reads tokens from .env; does not echo tokens.
set -euo pipefail
cd /opt/openclaw-taplio

MAIN_BOT="$(grep '^TELEGRAM_BOT_TOKEN=' .env | tail -1 | cut -d= -f2-)"
OPS_BOT="$(grep '^TELEGRAM_OPS_BOT_TOKEN=' .env | tail -1 | cut -d= -f2-)"

if [[ -z "${MAIN_BOT// }" || -z "${OPS_BOT// }" ]]; then
  echo "FAIL: empty TELEGRAM_BOT_TOKEN or TELEGRAM_OPS_BOT_TOKEN in .env"
  exit 1
fi

R1="$(curl -sS "https://api.telegram.org/bot${MAIN_BOT}/getMe")"
R2="$(curl -sS "https://api.telegram.org/bot${OPS_BOT}/getMe")"

if echo "$R1" | grep -q '"ok":true'; then echo "MAIN_OK=1"; else echo "MAIN_OK=0"; fi
echo "$R1" | sed -n 's/.*"username":"\([^"]*\)".*/MAIN_USERNAME=\1/p' || true

if echo "$R2" | grep -q '"ok":true'; then echo "OPS_OK=1"; else echo "OPS_OK=0"; fi
echo "$R2" | sed -n 's/.*"username":"\([^"]*\)".*/OPS_USERNAME=\1/p' || true

if ! echo "$R1" | grep -q '"ok":true' || ! echo "$R2" | grep -q '"ok":true'; then
  echo "STOP: getMe failed for one or both bots — get fresh /token from @BotFather"
  exit 2
fi

export MAIN_BOT OPS_BOT
python3 - <<'PY'
from pathlib import Path
import os, re

p = Path("/opt/openclaw-taplio/.env")
text = p.read_text()

vals = {
    "TELEGRAM_BOT_TOKEN": os.environ["MAIN_BOT"],
    "TELEGRAM_ALLOWED_CHAT_IDS": "7593150539",
    "TELEGRAM_OPS_BOT_TOKEN": os.environ["OPS_BOT"],
    "TELEGRAM_OPS_ALLOWED_CHAT_IDS": "7593150539",
}

for k, v in vals.items():
    if re.search(rf"^{k}=.*$", text, flags=re.M):
        text = re.sub(rf"^{k}=.*$", f"{k}={v}", text, flags=re.M)
    else:
        text += f"\n{k}={v}"

p.write_text(text if text.endswith("\n") else text + "\n")
print("PATCHED_OK")
PY
unset MAIN_BOT OPS_BOT

chmod 600 .env
bash finish-env-and-deploy.sh
sleep 30
docker compose ps
echo "--- openclaw 404 count (tail 40) ---"
docker compose logs openclaw --tail=40 2>&1 | grep -c '404: Not Found' || true
echo "--- openclaw_ops 404 count (tail 40) ---"
docker compose logs openclaw_ops --tail=40 2>&1 | grep -c '404: Not Found' || true
