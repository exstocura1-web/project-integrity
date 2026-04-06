#!/usr/bin/env bash
# Run ON THE VPS: cd /opt/openclaw-taplio && bash finish-env-and-deploy.sh
# Merges required keys from newest .env.bak.* when current values are empty/placeholder;
# generates BROWSERLESS_TOKEN if needed; syncs BROWSER_WS_ENDPOINT; ensures ops block.
# Stops before docker up if TELEGRAM_OPS_* cannot be resolved from any on-host file.
set -euo pipefail
cd /opt/openclaw-taplio
export LC_ALL=C

REQ=(
  OPENAI_API_KEY TELEGRAM_BOT_TOKEN TELEGRAM_ALLOWED_CHAT_IDS
  TELEGRAM_OPS_BOT_TOKEN TELEGRAM_OPS_ALLOWED_CHAT_IDS
  BROWSERLESS_TOKEN BROWSER_WS_ENDPOINT
)

is_bad() {
  local v="${1-}"
  [[ -z "${v// }" ]] && return 0
  [[ "$v" == *REPLACE_WITH* || "$v" == *REPLACE_ME* ]] && return 0
  return 1
}

parse_env_to_tmp() {
  local src="$1" tmp="$2"
  : >"$tmp"
  [[ -f "$src" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ "$line" =~ ^[[:space:]]*# ]] && continue
    [[ "$line" =~ ^[A-Z][A-Z0-9_]*= ]] || continue
    local k="${line%%=*}"
    local val="${line#*=}"
    printf '%s\n' "$k=$val" >>"$tmp"
  done <"$src"
}

get_kv() {
  local k="$1" file="$2"
  grep "^${k}=" "$file" 2>/dev/null | tail -1 | cut -d= -f2- || true
}

stamp="$(date +%Y%m%d%H%M%S)"
cp -a .env ".env.bak.${stamp}.pre-finish" 2>/dev/null || { echo "FAIL: no .env"; exit 1; }

cur="/tmp/ocw-cur-$$.env"
parse_env_to_tmp .env "$cur"

merged="/tmp/ocw-merged-$$.env"
cp "$cur" "$merged"

for k in "${REQ[@]}"; do
  v="$(get_kv "$k" "$merged")"
  if is_bad "$v"; then
    found=""
    while IFS= read -r bak; do
      [[ -f "$bak" ]] || continue
      bv="$(get_kv "$k" "$bak")"
      if ! is_bad "$bv"; then
        if grep -q "^${k}=" "$merged" 2>/dev/null; then
          sed -i "/^${k}=/d" "$merged"
        fi
        printf '%s\n' "${k}=${bv}" >>"$merged"
        found=1
        break
      fi
    done < <(ls -t .env.bak.* 2>/dev/null || true)
    [[ -n "$found" ]] || true
  fi
done

# Browserless: generate if still bad
bt="$(get_kv BROWSERLESS_TOKEN "$merged")"
if is_bad "$bt"; then
  hex="$(openssl rand -hex 32)"
  sed -i '/^BROWSERLESS_TOKEN=/d' "$merged" 2>/dev/null || true
  printf '%s\n' "BROWSERLESS_TOKEN=$hex" >>"$merged"
  bt="$hex"
fi
sed -i '/^BROWSER_WS_ENDPOINT=/d' "$merged" 2>/dev/null || true
printf '%s\n' "BROWSER_WS_ENDPOINT=ws://browser:3000?token=${bt}" >>"$merged"

# Ops port
if ! grep -q '^OPENCLAW_OPS_PORT=' "$merged"; then
  printf '%s\n' 'OPENCLAW_OPS_PORT=3330' >>"$merged"
else
  sed -i 's/^OPENCLAW_OPS_PORT=.*/OPENCLAW_OPS_PORT=3330/' "$merged"
fi

# DRY_RUN
if grep -q '^DRY_RUN=' "$merged"; then
  sed -i 's/^DRY_RUN=.*/DRY_RUN=true/' "$merged"
else
  printf '%s\n' 'DRY_RUN=true' >>"$merged"
fi

# Rebuild .env: keep original line order where possible, replace known keys from merged
awk -v MERGED="$merged" '
function loadmerged(f,   line,k,v) {
  while ((getline line < f) > 0) {
    k = line; sub(/=.*/, "", k); v = line; sub(/^[^=]*=/, "", v)
    m[k] = v
  }
  close(f)
}
BEGIN {
  loadmerged(MERGED)
}
/^[A-Z][A-Z0-9_]*=/ {
  k = $0; sub(/=.*/, "", k)
  if (k in m) { print k "=" m[k]; next }
}
{ print }
' .env >".env.new.$$"
mv ".env.new.$$" .env
chmod 600 .env

# Append any merged keys missing from original file
while IFS= read -r line; do
  k="${line%%=*}"
  grep -q "^${k}=" .env || printf '%s\n' "$line" >>.env
done <"$merged"

# Fail if template markers remain in values
if grep -qE 'REPLACE_WITH|REPLACE_ME' .env; then
  echo "FAIL: template markers still in .env — fix on host or restore backups"
  exit 1
fi

missing=()
for k in "${REQ[@]}"; do
  v="$(get_kv "$k" .env)"
  if is_bad "$v"; then missing+=("$k"); fi
done
if ((${#missing[@]})); then
  echo "STOP: missing or placeholder required keys:"
  printf ' %s\n' "${missing[@]}"
  exit 2
fi

env_token="$(get_kv BROWSERLESS_TOKEN .env)"
ws_token="$(get_kv BROWSER_WS_ENDPOINT .env | sed 's#.*token=##')"
if [[ "$env_token" != "$ws_token" ]]; then
  echo "FAIL: BROWSERLESS_TOKEN vs BROWSER_WS_ENDPOINT mismatch"
  exit 1
fi

echo "OK: .env validated (values not shown)"

docker compose config >/dev/null
docker compose --profile ops up -d --force-recreate
docker compose ps
docker compose logs openclaw_ops --tail=40
docker compose logs openclaw --tail=20

rm -f "$cur" "$merged"
echo "Done. If TELEGRAM_OPS appeared in missing list, add tokens on host only and re-run."
