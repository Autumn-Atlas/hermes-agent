#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="${1:-.}"
GATEWAY_CONTAINER="${GATEWAY_CONTAINER:-hermes}"
DASHBOARD_CONTAINER="${DASHBOARD_CONTAINER:-hermes-dashboard}"
REQUIRE_DASHBOARD="${REQUIRE_DASHBOARD:-1}"
REQUIRE_TELEGRAM_ACK="${REQUIRE_TELEGRAM_ACK:-1}"
TELEGRAM_PING_OK="${TELEGRAM_PING_OK:-0}"
TELEGRAM_BOT_TOKEN="${TELEGRAM_BOT_TOKEN:-}"
TELEGRAM_TEST_CHAT_ID="${TELEGRAM_TEST_CHAT_ID:-}"
TELEGRAM_TEXT="${TELEGRAM_TEXT:-[healthcheck] $(date -u +%Y-%m-%dT%H:%M:%SZ)}"

fail() {
  echo "[FAIL] $*" >&2
  exit 1
}

pass() {
  echo "[PASS] $*"
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || fail "missing command: $1"
}

require_cmd docker
require_cmd python3

cd "$REPO_DIR"

echo "[INFO] validating compose model"
docker compose config -q
pass "compose config valid"

echo "[INFO] current compose status"
docker compose ps

inspect_state() {
  local container="$1"
  docker inspect "$container" --format '{{.State.Running}} {{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}} {{.RestartCount}}' 2>/dev/null
}

read -r gw_running gw_health gw_restarts < <(inspect_state "$GATEWAY_CONTAINER") || fail "cannot inspect $GATEWAY_CONTAINER"
[[ "$gw_running" == "true" ]] || fail "$GATEWAY_CONTAINER not running"
[[ "$gw_health" == "healthy" || "$gw_health" == "none" ]] || fail "$GATEWAY_CONTAINER health=$gw_health"
pass "$GATEWAY_CONTAINER running (health=$gw_health restart_count=$gw_restarts)"

if [[ "$REQUIRE_DASHBOARD" == "1" ]]; then
  read -r db_running db_health db_restarts < <(inspect_state "$DASHBOARD_CONTAINER") || fail "cannot inspect $DASHBOARD_CONTAINER"
  [[ "$db_running" == "true" ]] || fail "$DASHBOARD_CONTAINER not running"
  [[ "$db_health" == "healthy" || "$db_health" == "none" ]] || fail "$DASHBOARD_CONTAINER health=$db_health"
  pass "$DASHBOARD_CONTAINER running (health=$db_health restart_count=$db_restarts)"
fi

echo "[INFO] checking real gateway process"
docker exec "$GATEWAY_CONTAINER" sh -lc 'pgrep -fa "/opt/hermes/.venv/bin/hermes gateway run" >/dev/null' || fail "gateway process missing"
pass "gateway process exists"

echo "[INFO] checking app-native status"
status_output="$(docker exec "$GATEWAY_CONTAINER" sh -lc '/opt/hermes/.venv/bin/hermes status' 2>/dev/null || true)"
echo "$status_output" | grep -q 'Gateway Service' || fail "hermes status missing Gateway section"
echo "$status_output" | grep -Eq 'Gateway Service[[:space:]]*$|Gateway Service.*running|Status:[[:space:]]*✓[[:space:]]*running' || fail "hermes status does not report gateway running"
pass "hermes status reports gateway running"

echo "[INFO] checking startup logs for fatal errors"
if docker logs --since 2m "$GATEWAY_CONTAINER" 2>&1 | grep -Eiq 'Traceback|ModuleNotFoundError|permission denied|no space left on device'; then
  fail "fatal-like errors found in recent logs"
fi
pass "no fatal-like errors in recent logs"

echo "[INFO] Telegram gate"
telegram_auto_ok=0
if [[ -n "$TELEGRAM_BOT_TOKEN" && -n "$TELEGRAM_TEST_CHAT_ID" ]]; then
  require_cmd curl
  response="$(curl -sS -X POST "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
    -d "chat_id=${TELEGRAM_TEST_CHAT_ID}" \
    --data-urlencode "text=${TELEGRAM_TEXT}")" || fail "telegram sendMessage request failed"

  python3 - <<'PY' "$response" || fail "telegram response is not ok"
import json, sys
obj = json.loads(sys.argv[1])
if not obj.get("ok"):
    raise SystemExit(1)
print("[PASS] telegram sendMessage ok=true")
PY
  telegram_auto_ok=1
fi

if [[ "$REQUIRE_TELEGRAM_ACK" == "1" ]]; then
  if [[ "$TELEGRAM_PING_OK" == "1" ]]; then
    pass "manual Telegram ping ack received"
  elif [[ "$telegram_auto_ok" == "1" ]]; then
    pass "automated Telegram outbound check completed"
  else
    fail "telegram gate incomplete. Set TELEGRAM_PING_OK=1 after confirmed ping/response, or provide TELEGRAM_BOT_TOKEN + TELEGRAM_TEST_CHAT_ID"
  fi
fi

pass "deployment verification complete"
