#!/usr/bin/env bash
# BinaryOS framework — mechanical test gate for /build, /quick-fix, and auto-build.sh.
# Part of the BinaryOS open-source build orchestration framework.
#
# Single source of truth for running contract, E2E, and visual test suites.
# Handles optional infrastructure health checks, server lifecycle, and test execution.
#
# Exit codes:
#   0 — all suites passed (or no test files found)
#   1 — test failure
#   2 — infrastructure not ready (containers not running)
#
# Usage:
#   bash run-final-tests.sh [--worktree <path>] [--check-only]
#
# Environment variables (optional):
#   BUILD_API_PORT    — API server port (auto-claimed via port-slots.sh if unset)
#   BUILD_PORTAL_PORT — Portal server port (auto-claimed via port-slots.sh if unset)
#
# Config-driven: reads app definitions, commands, and infrastructure checks from
# .binaryos/config.json. See config schema for full documentation.

set -euo pipefail

# --- Configuration -----------------------------------------------------------

SCRIPT_DIR_CFG="$(cd "$(dirname "$0")" && pwd)"
OWNED_PORT_SLOT=""

# Claim port slot if ports not already set
if [ -z "${BUILD_API_PORT:-}" ] || [ -z "${BUILD_PORTAL_PORT:-}" ]; then
  eval "$(bash "$SCRIPT_DIR_CFG/port-slots.sh" claim "run-final-tests" "$$")"
  OWNED_PORT_SLOT="${PORT_SLOT:-}"
fi

# --- Parse arguments ----------------------------------------------------------

REPO_ROOT=""
CHECK_ONLY=false
while [ $# -gt 0 ]; do
  case "$1" in
    --worktree)
      shift
      REPO_ROOT="${1:?--worktree requires a path}"
      shift
      ;;
    --check-only)
      CHECK_ONLY=true
      shift
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

if [ -z "$REPO_ROOT" ]; then
  # Default: script's repo root (two dirs up from .binaryos/scripts/)
  SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
  REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
fi

# Read config
BINARYOS_CONFIG="$REPO_ROOT/.binaryos/config.json"
SERVER_TIMEOUT=90
FRONTEND_DIR=""
RUN_FILTER_CMD="pnpm --filter"

if [ -f "$BINARYOS_CONFIG" ] && command -v jq >/dev/null 2>&1; then
  SERVER_TIMEOUT=$(jq -r '.timeouts.server_startup_seconds // 90' "$BINARYOS_CONFIG")
  FRONTEND_DIR="$REPO_ROOT/$(jq -r '.apps[] | select(.type == "frontend") | .path' "$BINARYOS_CONFIG" | head -1)"
  cfg_run_filter=$(jq -r '.commands.run_filter // empty' "$BINARYOS_CONFIG")
  [ -n "$cfg_run_filter" ] && RUN_FILTER_CMD="$cfg_run_filter"
fi

if [ -z "$FRONTEND_DIR" ] || [ "$FRONTEND_DIR" = "$REPO_ROOT/" ]; then
  echo "[run-final-tests] WARNING: No frontend app found in config. Test detection may be incomplete." >&2
  FRONTEND_DIR=""
fi

# Resolve app ports from port-slots output or environment
# Try config-driven port variable names, fall back to legacy BUILD_API_PORT/BUILD_PORTAL_PORT
_resolve_app_port() {
  local app_name="$1"
  local var_name
  var_name="BUILD_PORT_$(echo "$app_name" | tr '[:lower:]-' '[:upper:]_')"
  eval "echo \${$var_name:-}"
}

# Build app port maps from config
API_PORT=""
PORTAL_PORT=""
if [ -f "$BINARYOS_CONFIG" ] && command -v jq >/dev/null 2>&1; then
  while IFS=$'\t' read -r name atype; do
    port=$(_resolve_app_port "$name")
    if [ "$atype" = "backend" ] && [ -z "$API_PORT" ] && [ -n "$port" ]; then
      API_PORT="$port"
    elif [ "$atype" = "frontend" ] && [ -z "$PORTAL_PORT" ] && [ -n "$port" ]; then
      PORTAL_PORT="$port"
    fi
  done < <(jq -r '.apps[] | [.name, .type] | @tsv' "$BINARYOS_CONFIG")
fi

# Fall back to legacy env vars if config-driven ports not available
API_PORT="${API_PORT:-${BUILD_API_PORT:-}}"
PORTAL_PORT="${PORTAL_PORT:-${BUILD_PORTAL_PORT:-}}"

# Propagate ports to downstream test frameworks
if [ -n "$API_PORT" ]; then
  export CONTRACT_API_URL="http://localhost:${API_PORT}"
fi
if [ -n "$PORTAL_PORT" ]; then
  export PLAYWRIGHT_BASE_URL="http://localhost:${PORTAL_PORT}"
fi

SCRIPT_STARTED_SERVERS=false
PID_FILE=""

# Load E2E credentials for Playwright suites (auth.setup.ts requires these)
if [ -n "$FRONTEND_DIR" ] && [ -f "$FRONTEND_DIR/.env.e2e" ]; then
  set -a
  . "$FRONTEND_DIR/.env.e2e"
  set +a
elif [ -n "$FRONTEND_DIR" ]; then
  echo "[run-final-tests] WARNING: $FRONTEND_DIR/.env.e2e not found — E2E tests requiring auth will fail." >&2
fi

# --- Cleanup trap -------------------------------------------------------------

cleanup() {
  if [ "$SCRIPT_STARTED_SERVERS" = "true" ]; then
    echo "[run-final-tests] Stopping servers..." >&2
    if [ -n "$PID_FILE" ] && [ -f "$PID_FILE" ]; then
      local pids
      pids=$(cat "$PID_FILE")
      local pid
      for pid in $pids; do
        kill "$pid" 2>/dev/null || true
      done
      sleep 2
      for pid in $pids; do
        kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null || true
      done
      rm -f "$PID_FILE"
    fi

    # Release port slot if we claimed one
    if [ -n "$OWNED_PORT_SLOT" ]; then
      bash "$SCRIPT_DIR_CFG/port-slots.sh" release "$OWNED_PORT_SLOT"
    fi

    # Port-based orphan cleanup
    local port
    for port in ${API_PORT:-} ${PORTAL_PORT:-}; do
      [ -z "$port" ] && continue
      local orphan_pids=""
      if command -v lsof >/dev/null 2>&1; then
        orphan_pids=$(lsof -ti ":$port" 2>/dev/null || true)
      elif command -v ss >/dev/null 2>&1; then
        # grep -oP is GNU-only, but ss is Linux-only too — safe pairing
        orphan_pids=$(ss -tlnpH "sport = :$port" 2>/dev/null | grep -oP 'pid=\K[0-9]+' || true)
      fi
      if [ -n "$orphan_pids" ]; then
        echo "$orphan_pids" | xargs kill 2>/dev/null || true
      fi
    done
  fi
}
trap cleanup EXIT INT TERM

# --- Helper: check if a TCP port is listening ---------------------------------

port_listening() {
  local port="$1"
  if command -v lsof >/dev/null 2>&1; then
    lsof -ti ":$port" >/dev/null 2>&1
  elif command -v ss >/dev/null 2>&1; then
    ss -tlnH "sport = :$port" 2>/dev/null | grep -q .
  else
    # /dev/tcp probe — bash built-in, works on both macOS and Linux
    (echo >/dev/tcp/127.0.0.1/"$port") 2>/dev/null
  fi
}

# --- Helper: check HTTP endpoint ----------------------------------------------

http_ready() {
  local url="$1"
  curl --connect-timeout 2 --silent --fail "$url" >/dev/null 2>&1
}

# --- Step 1: Infrastructure health check (config-driven) ---------------------

echo "[run-final-tests] Checking infrastructure..." >&2

infra_ok=true
infra_missing=""

# Read infrastructure checks from config: .infra_checks[] = { name, port }
if [ -f "$BINARYOS_CONFIG" ] && command -v jq >/dev/null 2>&1; then
  infra_count=$(jq -r '.infra_checks // [] | length' "$BINARYOS_CONFIG")
  if [ "$infra_count" -gt 0 ]; then
    while IFS=$'\t' read -r check_name check_port; do
      [ -z "$check_port" ] && continue
      if ! port_listening "$check_port"; then
        infra_ok=false
        infra_missing="${infra_missing}  - ${check_name} (port ${check_port})\n"
      fi
    done < <(jq -r '.infra_checks[] | [.name, .port] | @tsv' "$BINARYOS_CONFIG")
  fi
fi

if [ "$infra_ok" = "false" ]; then
  echo "" >&2
  echo "================================================================" >&2
  echo "INFRASTRUCTURE NOT READY — containers not running." >&2
  echo "" >&2
  printf "Missing services:\n%b" "$infra_missing" >&2
  echo "" >&2
  echo "Start containers as documented in your project's local setup." >&2
  echo "================================================================" >&2
  exit 2
fi

echo "[run-final-tests] Infrastructure OK." >&2

# --check-only: exit after infrastructure health check (used by /auto-build Step 0)
if [ "$CHECK_ONLY" = "true" ]; then
  echo "[run-final-tests] Infrastructure check passed (--check-only mode)." >&2
  exit 0
fi

# --- Step 2: Detect mandated test suites --------------------------------------

contract_files=""
e2e_files=""
visual_files=""

if [ -n "$FRONTEND_DIR" ]; then
  # Contract tests
  if [ -d "$FRONTEND_DIR/tests/contract" ]; then
    contract_files=$(find "$FRONTEND_DIR/tests/contract" -name '*.spec.ts' -o -name '*.spec.tsx' 2>/dev/null || true)
  fi

  # E2E tests (exclude auth.setup.ts)
  if [ -d "$FRONTEND_DIR/e2e" ]; then
    e2e_files=$(find "$FRONTEND_DIR/e2e" -name '*.spec.ts' -o -name '*.spec.tsx' 2>/dev/null | grep -v 'auth\.setup\.ts' || true)
  fi

  # Visual tests
  if [ -d "$FRONTEND_DIR/visual" ]; then
    visual_files=$(find "$FRONTEND_DIR/visual" -name '*.spec.ts' -o -name '*.spec.tsx' 2>/dev/null || true)
  fi
fi

if [ -z "$contract_files" ] && [ -z "$e2e_files" ] && [ -z "$visual_files" ]; then
  echo "[run-final-tests] No contract, E2E, or visual test files found. Nothing to run." >&2
  exit 0
fi

echo "[run-final-tests] Detected test suites:" >&2
[ -n "$contract_files" ] && echo "  - Contract tests" >&2
[ -n "$e2e_files" ] && echo "  - E2E tests" >&2
[ -n "$visual_files" ] && echo "  - Visual tests" >&2

# --- Step 3: Port reuse detection / server start ------------------------------

api_running=false
portal_running=false

# Build health check URLs from config or use defaults
API_HEALTH_URL=""
PORTAL_HEALTH_URL=""
if [ -f "$BINARYOS_CONFIG" ] && command -v jq >/dev/null 2>&1; then
  API_HEALTH_URL=$(jq -r '.apps[] | select(.type == "backend") | .health_url // empty' "$BINARYOS_CONFIG" | head -1)
  PORTAL_HEALTH_URL=$(jq -r '.apps[] | select(.type == "frontend") | .health_url // empty' "$BINARYOS_CONFIG" | head -1)
fi
# Apply port to health URLs, or build defaults
if [ -n "$API_PORT" ]; then
  [ -z "$API_HEALTH_URL" ] && API_HEALTH_URL="http://localhost:${API_PORT}/api/v1/health"
  if http_ready "$API_HEALTH_URL"; then
    api_running=true
    echo "[run-final-tests] API server already running on port $API_PORT." >&2
  fi
fi

if [ -n "$PORTAL_PORT" ]; then
  [ -z "$PORTAL_HEALTH_URL" ] && PORTAL_HEALTH_URL="http://localhost:${PORTAL_PORT}"
  if http_ready "$PORTAL_HEALTH_URL"; then
    portal_running=true
    echo "[run-final-tests] Portal already running on port $PORTAL_PORT." >&2
  fi
fi

if [ "$api_running" = "true" ] && [ "$portal_running" = "true" ]; then
  echo "[run-final-tests] Reusing existing servers." >&2
else
  echo "[run-final-tests] Starting servers..." >&2
  SCRIPT_STARTED_SERVERS=true
  PID_FILE="${TMPDIR:-/tmp}/run-final-tests-pids-$$.txt"

  pids=""

  # Start each app that has a dev_command in config
  if [ -f "$BINARYOS_CONFIG" ] && command -v jq >/dev/null 2>&1; then
    while IFS=$'\t' read -r app_name app_path app_type dev_cmd; do
      [ "$dev_cmd" = "null" ] && continue
      [ -z "$dev_cmd" ] && continue

      app_port=$(_resolve_app_port "$app_name")

      # Skip if already running
      if [ "$app_type" = "backend" ] && [ "$api_running" = "true" ]; then
        continue
      fi
      if [ "$app_type" = "frontend" ] && [ "$portal_running" = "true" ]; then
        continue
      fi

      # Build the run command using run_filter
      if [ -n "$app_port" ]; then
        (cd "$REPO_ROOT" && PORT=$app_port $RUN_FILTER_CMD "$app_name" "$dev_cmd" > /dev/null 2>&1) &
      else
        (cd "$REPO_ROOT" && $RUN_FILTER_CMD "$app_name" "$dev_cmd" > /dev/null 2>&1) &
      fi
      pids="$pids $!"
    done < <(jq -r '.apps[] | [.name, .path, .type, (.dev_command // "null")] | @tsv' "$BINARYOS_CONFIG")
  fi

  echo "$pids" > "$PID_FILE"

  # Wait for servers to be ready
  waited=0
  while [ "$waited" -lt "$SERVER_TIMEOUT" ]; do
    local_api_ready=false
    local_portal_ready=false

    if [ "$api_running" = "true" ] || [ -z "$API_PORT" ] || http_ready "${API_HEALTH_URL:-http://localhost:${API_PORT}/api/v1/health}"; then
      local_api_ready=true
    fi
    if [ "$portal_running" = "true" ] || [ -z "$PORTAL_PORT" ] || http_ready "${PORTAL_HEALTH_URL:-http://localhost:${PORTAL_PORT}}"; then
      local_portal_ready=true
    fi

    if [ "$local_api_ready" = "true" ] && [ "$local_portal_ready" = "true" ]; then
      echo "[run-final-tests] Servers ready (${waited}s)." >&2
      break
    fi

    sleep 2
    waited=$((waited + 2))
  done

  if [ "$waited" -ge "$SERVER_TIMEOUT" ]; then
    echo "[run-final-tests] FATAL: Servers not ready after ${SERVER_TIMEOUT}s." >&2
    exit 1
  fi
fi

# --- Step 4: Run test suites --------------------------------------------------
# Run all mandated suites even if one fails (collect all failures for diagnostics).

failures=0

if [ -n "$contract_files" ] && [ -n "$FRONTEND_DIR" ]; then
  echo "" >&2
  echo "[run-final-tests] Running contract tests..." >&2
  if (cd "$FRONTEND_DIR" && pnpm test:contract); then
    echo "[run-final-tests] Contract tests PASSED." >&2
  else
    echo "[run-final-tests] Contract tests FAILED." >&2
    failures=$((failures + 1))
  fi
fi

if [ -n "$e2e_files" ] && [ -n "$FRONTEND_DIR" ]; then
  echo "" >&2
  echo "[run-final-tests] Running E2E tests..." >&2
  if (cd "$FRONTEND_DIR" && pnpm test:e2e); then
    echo "[run-final-tests] E2E tests PASSED." >&2
  else
    echo "[run-final-tests] E2E tests FAILED." >&2
    failures=$((failures + 1))
  fi
fi

if [ -n "$visual_files" ] && [ -n "$FRONTEND_DIR" ]; then
  echo "" >&2
  echo "[run-final-tests] Running visual tests..." >&2
  if (cd "$FRONTEND_DIR" && pnpm test:visual); then
    echo "[run-final-tests] Visual tests PASSED." >&2
  else
    echo "[run-final-tests] Visual tests FAILED." >&2
    failures=$((failures + 1))
  fi
fi

# --- Step 5: Report ----------------------------------------------------------

echo "" >&2
if [ "$failures" -gt 0 ]; then
  echo "[run-final-tests] FAILED — $failures suite(s) failed." >&2
  exit 1
else
  echo "[run-final-tests] ALL SUITES PASSED." >&2
  exit 0
fi
