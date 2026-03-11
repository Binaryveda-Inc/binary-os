#!/usr/bin/env bash
# BinaryOS framework — wave-based scope scheduler with parallel execution.
# Part of the BinaryOS open-source build orchestration framework.
#
# Usage: bash .binaryos/scripts/auto-build.sh <pitch-name>
#
# Environment variables (all optional — override config.json values):
#   MAX_SESSIONS         — safety limit on total session count (default: 20)
#   BINARYOS_MAX_CONCURRENT — max parallel claude -p sessions (default: 2)
#   COVERAGE_THRESHOLD   — min line coverage % on changed files (default: 70)
#   MAX_TASK_FILES       — max changed files per task (default: 30)
#
# Project config (optional): .binaryos/config.json
#   Priority: env var > config.json > hardcoded default
#   See config.json _docs keys for full schema documentation.

set -euo pipefail

PITCH_NAME="${1:?Usage: auto-build.sh <pitch-name>}"
PITCH_NAME="${PITCH_NAME%.md}"
MAX_SESSIONS="${MAX_SESSIONS:-}"
BINARYOS_MAX_CONCURRENT="${BINARYOS_MAX_CONCURRENT:-}"
SESSION_COUNT=0

# Resolve repo root
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

# Read project config (wave_verification, escalation, concurrency, quality, timeouts, base_branch, commands)
BINARYOS_CONFIG="$REPO_ROOT/.binaryos/config.json"
WAVE_VERIFICATION="final"
MAX_SCOPE_RETRIES=2
SCOPE_TIMEOUT_S=1800
# Commands — defaults for projects that don't configure .commands in config.json
CMD_INSTALL="pnpm install --frozen-lockfile"
CMD_BUILD="pnpm build"
CMD_VERIFY="pnpm verify"
CMD_FORMAT_CHECK="pnpm format:check"
CMD_RUN_FILTER="pnpm --filter"

if [ -f "$BINARYOS_CONFIG" ]; then
  WAVE_VERIFICATION=$(jq -r '.wave_verification // "final"' "$BINARYOS_CONFIG")
  MAX_SCOPE_RETRIES=$(jq -r '.escalation.max_scope_retries // 2' "$BINARYOS_CONFIG")
  SCOPE_TIMEOUT_S=$(( $(jq -r '.escalation.scope_timeout_minutes // 30' "$BINARYOS_CONFIG") * 60 ))

  # Concurrency (env var overrides config.json, config.json overrides defaults)
  cfg_max_sessions=$(jq -r '.concurrency.max_sessions // 20' "$BINARYOS_CONFIG")
  MAX_SESSIONS="${MAX_SESSIONS:-$cfg_max_sessions}"
  cfg_max_concurrent=$(jq -r '.concurrency.max_parallel // 2' "$BINARYOS_CONFIG")
  BINARYOS_MAX_CONCURRENT="${BINARYOS_MAX_CONCURRENT:-$cfg_max_concurrent}"

  # Quality (exported so subagent-stop.sh inherits MAX_TASK_FILES)
  cfg_coverage=$(jq -r '.quality.coverage_threshold // 70' "$BINARYOS_CONFIG")
  COVERAGE_THRESHOLD="${COVERAGE_THRESHOLD:-$cfg_coverage}"
  cfg_max_files=$(jq -r '.quality.max_task_files // 30' "$BINARYOS_CONFIG")
  MAX_TASK_FILES="${MAX_TASK_FILES:-$cfg_max_files}"
  export MAX_TASK_FILES

  # Base branch and timeouts
  BASE_BRANCH=$(jq -r '.base_branch // "develop"' "$BINARYOS_CONFIG")
  GIT_MUTEX_TIMEOUT=$(jq -r '.timeouts.git_mutex_seconds // 120' "$BINARYOS_CONFIG")

  # Commands from config (override defaults)
  cfg_install=$(jq -r '.commands.install // empty' "$BINARYOS_CONFIG")
  cfg_build=$(jq -r '.commands.build // empty' "$BINARYOS_CONFIG")
  cfg_verify=$(jq -r '.commands.verify // empty' "$BINARYOS_CONFIG")
  cfg_format_check=$(jq -r '.commands.format_check // empty' "$BINARYOS_CONFIG")
  cfg_run_filter=$(jq -r '.commands.run_filter // empty' "$BINARYOS_CONFIG")
  [ -n "$cfg_install" ] && CMD_INSTALL="$cfg_install"
  [ -n "$cfg_build" ] && CMD_BUILD="$cfg_build"
  [ -n "$cfg_verify" ] && CMD_VERIFY="$cfg_verify"
  [ -n "$cfg_format_check" ] && CMD_FORMAT_CHECK="$cfg_format_check"
  [ -n "$cfg_run_filter" ] && CMD_RUN_FILTER="$cfg_run_filter"
else
  MAX_SESSIONS="${MAX_SESSIONS:-20}"
  BINARYOS_MAX_CONCURRENT="${BINARYOS_MAX_CONCURRENT:-2}"
  COVERAGE_THRESHOLD="${COVERAGE_THRESHOLD:-70}"
  MAX_TASK_FILES="${MAX_TASK_FILES:-30}"
  export MAX_TASK_FILES
  BASE_BRANCH="develop"
  GIT_MUTEX_TIMEOUT=120
fi

BUILD_STATE_DIR="$REPO_ROOT/.binaryos/build-state/$PITCH_NAME"
PROGRESS_FILE="$BUILD_STATE_DIR/progress.json"
SEMAPHORE_DIR="$REPO_ROOT/.binaryos/build-state/.semaphore"
PORT_SLOT_DIR="$REPO_ROOT/.binaryos/build-state/port-slots"
PITCH_WORKTREE="$REPO_ROOT/.claude/worktrees/${PITCH_NAME}"
# Global git mutex: serializes checkout+merge across concurrent pitches
MERGE_LOCK_DIR="$REPO_ROOT/.binaryos/build-state/.merge-lock"
# Per-pitch progress lock: isolates progress.json writes from sibling pitches
PROGRESS_LOCK_DIR="$BUILD_STATE_DIR/.progress-lock"
# Global active-pitch marker path
ACTIVE_PITCH_FILE="$REPO_ROOT/.binaryos/build-state/active-pitch.txt"

# Export for hooks and sub-processes
export BUILD_PITCH_NAME="$PITCH_NAME"
export CLAUDE_PROJECT_DIR="$REPO_ROOT"

# Track owned resources for cleanup
OWNED_PORT_SLOT=""
OWNED_SESSION_SLOTS=""
# gc.auto original value — must be script-level so cleanup_wave_worktrees can
# read it even when called on resume without prepare_wave_worktrees (set -u safe).
_orig_gc_auto=""

# ============================================================
# Utility: portable file mtime (macOS stat -f %m, Linux stat -c %Y)
# ============================================================
_file_mtime() {
  stat -f %m "$1" 2>/dev/null || stat -c %Y "$1" 2>/dev/null || echo 0
}

# ============================================================
# Trap handler: release port slots, session slots, merge lock
# ============================================================
cleanup() {
  local exit_code=$?
  # Release port slot
  if [ -n "$OWNED_PORT_SLOT" ] && [ -d "$PORT_SLOT_DIR/$OWNED_PORT_SLOT" ]; then
    rm -rf "$PORT_SLOT_DIR/$OWNED_PORT_SLOT"
  fi
  # Release session slots
  for slot in $OWNED_SESSION_SLOTS; do
    rm -rf "$SEMAPHORE_DIR/$slot" 2>/dev/null
  done
  # Release merge lock if we own it
  if [ -d "$MERGE_LOCK_DIR" ]; then
    local lock_owner
    lock_owner=$(cat "$MERGE_LOCK_DIR/owner" 2>/dev/null || echo "")
    if [ "$lock_owner" = "$PITCH_NAME" ]; then
      rm -rf "$MERGE_LOCK_DIR"
    fi
  fi
  # Remove active-pitch marker (only if we wrote it — parallel-safe: compare content)
  if [ -f "$ACTIVE_PITCH_FILE" ] && [ "$(cat "$ACTIVE_PITCH_FILE" 2>/dev/null)" = "$PITCH_NAME" ]; then
    rm -f "$ACTIVE_PITCH_FILE"
  fi
  # Stop test servers if we started them
  stop_test_servers 2>/dev/null || true
  exit $exit_code
}
trap cleanup EXIT INT TERM

# ============================================================
# Utility: atomic JSON write with backup
# Uses per-pitch PROGRESS_LOCK_DIR to avoid cross-pitch starvation
# ============================================================
write_progress() {
  local expr="$1"
  local max_wait=30
  local waited=0
  while ! mkdir "$PROGRESS_LOCK_DIR" 2>/dev/null; do
    sleep 1
    waited=$((waited + 1))
    if [ "$waited" -ge "$max_wait" ]; then
      echo "[auto-build] ERROR: Could not acquire progress lock after ${max_wait}s" >&2
      return 1
    fi
  done
  cp "$PROGRESS_FILE" "$PROGRESS_FILE.bak"
  if jq "$expr" "$PROGRESS_FILE" > "$PROGRESS_FILE.tmp"; then
    mv "$PROGRESS_FILE.tmp" "$PROGRESS_FILE"
    rmdir "$PROGRESS_LOCK_DIR" 2>/dev/null
  else
    rm -f "$PROGRESS_FILE.tmp"
    rmdir "$PROGRESS_LOCK_DIR" 2>/dev/null
    return 1
  fi
}

# ============================================================
# Utility: read progress.json with corruption recovery
# ============================================================
read_progress() {
  if jq . "$PROGRESS_FILE" >/dev/null 2>&1; then
    cat "$PROGRESS_FILE"
    return 0
  fi
  echo "[auto-build] WARNING: progress.json corrupt, falling back to backup." >&2
  if [ -f "$PROGRESS_FILE.bak" ] && jq . "$PROGRESS_FILE.bak" >/dev/null 2>&1; then
    cp "$PROGRESS_FILE.bak" "$PROGRESS_FILE"
    cat "$PROGRESS_FILE"
    return 0
  fi
  echo "[auto-build] FATAL: Both progress.json and backup are corrupt. Human review required." >&2
  exit 1
}

# ============================================================
# Handoff JSON: structured failure context for scope retries
# Preserves what went wrong so replacement sessions start informed.
# ============================================================
write_handoff_json() {
  local scope="$1"
  local reason="$2"
  local handoff_dir="$BUILD_STATE_DIR/scope-${scope}"
  mkdir -p "$handoff_dir"
  local handoff_file="$handoff_dir/handoff.json"
  local scope_worktree="$REPO_ROOT/.claude/worktrees/${PITCH_NAME}-scope-${scope}"

  local files_touched="[]"
  local commits="[]"

  # Collect git info if scope worktree still exists with valid refs
  if [ -d "$scope_worktree" ] && ([ -d "$scope_worktree/.git" ] || [ -f "$scope_worktree/.git" ]); then
    local pitch_branch="build/${PITCH_NAME}"
    if git -C "$scope_worktree" rev-parse --verify "$pitch_branch" >/dev/null 2>&1; then
      files_touched=$(git -C "$scope_worktree" diff --name-only "$pitch_branch" 2>/dev/null | \
        jq -R -s 'split("\n") | map(select(. != ""))' 2>/dev/null || echo "[]")
      commits=$(git -C "$scope_worktree" log --format="%H" "${pitch_branch}..HEAD" 2>/dev/null | \
        jq -R -s 'split("\n") | map(select(. != ""))' 2>/dev/null || echo "[]")
    fi
  fi

  jq -n \
    --arg scope "$scope" \
    --arg reason "$reason" \
    --argjson files "$files_touched" \
    --argjson commits "$commits" \
    '{
      supersedes: ($scope + "-attempt-" + (now | floor | tostring)),
      reason: $reason,
      files_touched: $files,
      commits: $commits,
      handoff_at: (now | todate)
    }' > "$handoff_file"

  echo "[auto-build] Handoff context written: $handoff_file" >&2
}

# ============================================================
# Scope timeout: portable wrapper (GNU timeout on Linux, fallback on macOS)
# Returns 124 on timeout (matches GNU timeout convention).
# ============================================================
run_scope_with_timeout() {
  local timeout_s="$1"
  shift
  if command -v timeout >/dev/null 2>&1; then
    timeout --signal=TERM "$timeout_s" "$@"
    return $?
  fi
  # Portable fallback (macOS Bash 3.2): background command + watchdog timer
  "$@" &
  local cmd_pid=$!
  (sleep "$timeout_s" && kill "$cmd_pid" 2>/dev/null) &
  local timer_pid=$!
  wait "$cmd_pid" 2>/dev/null
  local exit_code=$?
  kill "$timer_pid" 2>/dev/null
  wait "$timer_pid" 2>/dev/null || true
  # SIGTERM (signal 15) -> exit code 143 (128+15)
  if [ "$exit_code" -eq 143 ]; then
    return 124
  fi
  return "$exit_code"
}

# ============================================================
# Scope timestamp tracking: record start/end in progress.json
# ============================================================
record_scope_start() {
  local scope="$1"
  local branch="$2"
  local worktree="$3"
  write_progress "(.scopes[] | select(.name == \"$scope\")) |= . + {started_at: \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\", branch: \"$branch\", worktree: \"$worktree\"}"
}

record_scope_end() {
  local scope="$1"
  local start_epoch="$2"
  local end_epoch
  end_epoch=$(date +%s)
  local duration_s=$((end_epoch - start_epoch))
  write_progress "(.scopes[] | select(.name == \"$scope\")) |= . + {completed_at: \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\", duration_s: $duration_s}"
}

# ============================================================
# Port slot claiming — delegates to shared port-slots.sh
# ============================================================
claim_port_slot() {
  eval "$(bash "$REPO_ROOT/.binaryos/scripts/port-slots.sh" claim "$PITCH_NAME" "$$")"
  OWNED_PORT_SLOT="$PORT_SLOT"
  echo "$PORT_SLOT"
}

release_port_slot() {
  if [ -n "$OWNED_PORT_SLOT" ]; then
    bash "$REPO_ROOT/.binaryos/scripts/port-slots.sh" release "$OWNED_PORT_SLOT"
    OWNED_PORT_SLOT=""
  fi
}

# ============================================================
# Cross-pitch overlap check: warn if two active pitches share affected dirs
# ============================================================
check_cross_pitch_overlap() {
  local our_pitch="$1"
  local build_state_root="$REPO_ROOT/.binaryos/build-state"
  local our_dirs=""

  # Read our pitch's affected dirs from progress.json
  if [ -f "$PROGRESS_FILE" ]; then
    our_dirs=$(jq -r '.scopes[].affected_dirs // empty' "$PROGRESS_FILE" 2>/dev/null | tr ':' '\n' | sort -u)
  fi
  [ -z "$our_dirs" ] && return 0

  # Compare against other active pitches
  local other_progress
  for other_progress in "$build_state_root"/*/progress.json; do
    [ -f "$other_progress" ] || continue
    local other_pitch_dir
    other_pitch_dir=$(dirname "$other_progress")
    local other_pitch_name
    other_pitch_name=$(basename "$other_pitch_dir")
    [ "$other_pitch_name" = "$our_pitch" ] && continue

    local other_dirs
    other_dirs=$(jq -r '.scopes[].affected_dirs // empty' "$other_progress" 2>/dev/null | tr ':' '\n' | sort -u)
    [ -z "$other_dirs" ] && continue

    # Find overlapping directories
    local overlaps
    overlaps=$(comm -12 <(echo "$our_dirs") <(echo "$other_dirs"))
    if [ -n "$overlaps" ]; then
      echo "[auto-build] WARNING: Pitch '$our_pitch' overlaps with active pitch '$other_pitch_name' on:" >&2
      echo "$overlaps" | sed 's/^/  /' >&2
    fi
  done
}

# ============================================================
# Session semaphore (POSIX-atomic mkdir)
# ============================================================
acquire_session_slot() {
  local slot_name="$1"
  mkdir -p "$SEMAPHORE_DIR"
  while true; do
    # Count active slots
    local count=0
    local entry
    for entry in "$SEMAPHORE_DIR"/*/; do
      [ -d "$entry" ] || continue
      count=$((count + 1))
      # Stale detection
      local slot_pid
      slot_pid=$(cat "${entry}pid" 2>/dev/null || echo "")
      if [ -n "$slot_pid" ] && ! kill -0 "$slot_pid" 2>/dev/null; then
        rm -rf "$entry"
        count=$((count - 1))
      fi
    done
    if [ "$count" -lt "$BINARYOS_MAX_CONCURRENT" ]; then
      if mkdir "$SEMAPHORE_DIR/$slot_name" 2>/dev/null; then
        echo "$PITCH_NAME" > "$SEMAPHORE_DIR/$slot_name/owner"
        echo "$$" > "$SEMAPHORE_DIR/$slot_name/pid"
        OWNED_SESSION_SLOTS="$OWNED_SESSION_SLOTS $slot_name"
        return 0
      fi
    fi
    sleep 2
  done
}

release_session_slot() {
  local slot_name="$1"
  rm -rf "$SEMAPHORE_DIR/$slot_name" 2>/dev/null
  OWNED_SESSION_SLOTS=$(echo "$OWNED_SESSION_SLOTS" | sed "s/ $slot_name//")
}

# ============================================================
# Parse pending scopes from progress.json
# ============================================================
parse_pending_scopes() {
  jq -r '.scopes[] | select(.status == "Pending" or .status == "InProgress") | .name' "$PROGRESS_FILE"
}

# ============================================================
# Wave scheduler: compute_waves()
# Delegates to compute-waves.sh (shared with /auto-build skill)
# and writes result to progress.json.
# ============================================================
compute_waves() {
  local pitch_file="$1"
  local waves_json
  waves_json=$(bash "$SCRIPT_DIR/compute-waves.sh" "$pitch_file" "$PROGRESS_FILE")
  write_progress ".waves = $waves_json"
}

# ============================================================
# Helper: resolve app port from BUILD_PORT_{APP_NAME} env vars
# ============================================================
_resolve_app_port() {
  local app_name="$1"
  local var_name
  var_name="BUILD_PORT_$(echo "$app_name" | tr '[:lower:]-' '[:upper:]_')"
  eval "echo \${$var_name:-}"
}

# ============================================================
# Test server lifecycle (config-driven)
# ============================================================
start_test_servers() {
  local log_dir="$BUILD_STATE_DIR"

  # Collect all app ports for pre-cleanup
  local all_ports=""
  if [ -f "$BINARYOS_CONFIG" ] && command -v jq >/dev/null 2>&1; then
    while IFS=$'\t' read -r app_name _rest; do
      local p
      p=$(_resolve_app_port "$app_name")
      [ -n "$p" ] && all_ports="$all_ports $p"
    done < <(jq -r '.apps[] | select(.dev_command != null) | [.name] | @tsv' "$BINARYOS_CONFIG" 2>/dev/null)
  fi

  # Pre-cleanup: kill stale orphans from crashed builds
  local port
  for port in $all_ports; do
    local stale_pids=""
    if command -v lsof >/dev/null 2>&1; then
      stale_pids=$(lsof -ti ":$port" 2>/dev/null || true)
    elif command -v ss >/dev/null 2>&1; then
      stale_pids=$(ss -tlnpH "sport = :$port" 2>/dev/null | grep -oP 'pid=\K[0-9]+' || true)
    fi
    if [ -n "$stale_pids" ]; then
      echo "[auto-build] Killing stale process(es) on port $port before binding." >&2
      echo "$stale_pids" | xargs kill 2>/dev/null || true
      sleep 1
    fi
  done

  echo "[auto-build] Starting test servers..." >&2

  local pids=""
  local health_checks=""

  # Start each app with a dev_command from config
  if [ -f "$BINARYOS_CONFIG" ] && command -v jq >/dev/null 2>&1; then
    while IFS=$'\t' read -r app_name app_path app_type dev_cmd health_url; do
      [ "$dev_cmd" = "null" ] && continue
      [ -z "$dev_cmd" ] && continue

      local app_port
      app_port=$(_resolve_app_port "$app_name")

      # Build port env vars for the command
      local port_env=""
      [ -n "$app_port" ] && port_env="PORT=$app_port"

      (cd "$PITCH_WORKTREE" && eval "$port_env $CMD_RUN_FILTER $app_name $dev_cmd" > "$log_dir/${app_name}-server.log" 2>&1) &
      pids="$pids $!"

      # Collect health check info
      if [ "$health_url" = "null" ] || [ -z "$health_url" ]; then
        if [ -n "$app_port" ]; then
          health_url="http://localhost:${app_port}"
        fi
      fi
      [ -n "$health_url" ] && health_checks="$health_checks $health_url"
    done < <(jq -r '.apps[] | select(.dev_command != null) | [.name, .path, .type, .dev_command, (.health_url // "null")] | @tsv' "$BINARYOS_CONFIG" 2>/dev/null)
  fi

  echo "$pids" > "$log_dir/test-server-pids.txt"

  # Wait for servers to be ready (max 90s)
  local waited=0
  while [ "$waited" -lt 90 ]; do
    local all_ready=true
    for url in $health_checks; do
      if ! curl --connect-timeout 2 --silent --fail "$url" >/dev/null 2>&1; then
        all_ready=false
        break
      fi
    done
    if [ "$all_ready" = "true" ]; then
      echo "[auto-build] Test servers ready." >&2
      return 0
    fi
    sleep 2
    waited=$((waited + 2))
  done

  echo "[auto-build] WARNING: Test servers not ready after 90s." >&2
  return 1
}

stop_test_servers() {
  local pid_file="$BUILD_STATE_DIR/test-server-pids.txt"
  if [ -f "$pid_file" ]; then
    local pids
    pids=$(cat "$pid_file")
    local pid
    for pid in $pids; do
      # Send SIGTERM first
      kill "$pid" 2>/dev/null || true
    done
    # Wait up to 3 seconds for graceful shutdown, then SIGKILL stragglers
    sleep 3
    for pid in $pids; do
      kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null || true
    done
    rm -f "$pid_file"
  fi

  # Port-based orphan cleanup — collect ports from config
  local all_ports=""
  if [ -f "$BINARYOS_CONFIG" ] && command -v jq >/dev/null 2>&1; then
    while IFS=$'\t' read -r app_name _rest; do
      local p
      p=$(_resolve_app_port "$app_name")
      [ -n "$p" ] && all_ports="$all_ports $p"
    done < <(jq -r '.apps[] | select(.dev_command != null) | [.name] | @tsv' "$BINARYOS_CONFIG" 2>/dev/null)
  fi

  local port
  for port in $all_ports; do
    local orphan_pids=""
    if command -v lsof >/dev/null 2>&1; then
      orphan_pids=$(lsof -ti ":$port" 2>/dev/null || true)
    elif command -v ss >/dev/null 2>&1; then
      orphan_pids=$(ss -tlnpH "sport = :$port" 2>/dev/null | grep -oP 'pid=\K[0-9]+' || true)
    fi
    if [ -n "$orphan_pids" ]; then
      echo "$orphan_pids" | xargs kill 2>/dev/null || true
    fi
  done
}

# ============================================================
# Post-wave test validation (contract + E2E + visual)
# ============================================================
run_post_wave_e2e() {
  local wave_idx="$1"

  if ! start_test_servers; then
    echo "FATAL: Test servers failed to start." >&2
    return 1
  fi

  echo "[auto-build] Running post-wave tests (E2E + contract + visual)..." >&2
  local test_log="$BUILD_STATE_DIR/wave-${wave_idx}-e2e-failure.log"

  # run-final-tests.sh detects running servers (port reuse), runs all 3 suites,
  # collects all failures. Exit 2 (infra not ready) hits the same failure path —
  # if infra is down, the build should fail loudly.
  if (bash "$REPO_ROOT/.binaryos/scripts/run-final-tests.sh" --worktree "$PITCH_WORKTREE" 2>&1 | tee "$test_log" >&2); then
    rm -f "$test_log"
    stop_test_servers
    return 0
  fi

  stop_test_servers
  return 1
}

# ============================================================
# Wave verification policy (configurable via .binaryos/config.json)
# ============================================================
should_run_wave_verification() {
  local wave_idx="$1"
  if [ "$WAVE_VERIFICATION" = "every" ]; then
    return 0
  fi
  local last_wave=$((WAVE_COUNT - 1))
  if [ "$wave_idx" -eq "$last_wave" ]; then
    return 0
  fi
  echo "[auto-build] Skipping wave verification for wave $((wave_idx + 1)) (not final wave). Set wave_verification: \"every\" in .binaryos/config.json to override." >&2
  return 1
}

# ============================================================
# Type bridge: config-driven pipeline
# ============================================================
wave_needs_type_bridge() {
  local wave_idx="$1"
  local progress
  progress=$(read_progress)

  local wave_scopes
  wave_scopes=$(echo "$progress" | jq -r ".waves.groups[$wave_idx][]")

  # Check if any scope in this wave is backend-led
  local has_backend=false
  local scope
  for scope in $wave_scopes; do
    local classification
    classification=$(echo "$progress" | jq -r ".scopes[] | select(.name == \"$scope\") | .classification" 2>/dev/null || echo "")
    if [ "$classification" = "backend-led" ]; then
      has_backend=true
      break
    fi
  done

  # Check if any LATER wave has frontend-behavior-led or design-led scopes
  if [ "$has_backend" = "true" ]; then
    local total_waves
    total_waves=$(echo "$progress" | jq '.waves.groups | length')
    local next_idx=$((wave_idx + 1))
    while [ "$next_idx" -lt "$total_waves" ]; do
      local next_scopes
      next_scopes=$(echo "$progress" | jq -r ".waves.groups[$next_idx][]")
      for scope in $next_scopes; do
        local cls
        cls=$(echo "$progress" | jq -r ".scopes[] | select(.name == \"$scope\") | .classification" 2>/dev/null || echo "")
        case "$cls" in
          frontend-behavior-led|design-led)
            return 0  # Need type bridge
            ;;
        esac
      done
      next_idx=$((next_idx + 1))
    done
  fi

  return 1
}

run_type_bridge() {
  echo "[auto-build] Running type bridge pipeline..." >&2
  while IFS=$'\t' read -r filter cmd; do
    [ -z "$filter" ] && continue
    (cd "$PITCH_WORKTREE" && $CMD_RUN_FILTER "$filter" run "$cmd") || {
      echo "[auto-build] WARNING: $filter $cmd failed." >&2
      return 1
    }
  done < <(jq -r '.type_bridge[] | [.filter, .command] | @tsv' "$BINARYOS_CONFIG")
  echo "[auto-build] Type bridge complete." >&2
}

# ============================================================
# Wave worktree management
# ============================================================
prepare_wave_worktrees() {
  local pitch_name="$1"
  shift
  local scopes="$*"

  # Disable git gc during parallel worktree operations
  _orig_gc_auto=$(git -C "$REPO_ROOT" config gc.auto 2>/dev/null || echo "")
  git -C "$REPO_ROOT" config gc.auto 0

  local scope
  for scope in $scopes; do
    local branch_name="build/${pitch_name}--scope-${scope}"
    local worktree_path="$REPO_ROOT/.claude/worktrees/${pitch_name}-scope-${scope}"

    # Clean stale worktrees
    if [ -d "$worktree_path" ]; then
      git -C "$REPO_ROOT" worktree remove --force "$worktree_path" 2>/dev/null || rm -rf "$worktree_path"
    fi
    git -C "$REPO_ROOT" branch -D "$branch_name" 2>/dev/null || true

    # Create branch + worktree
    git -C "$REPO_ROOT" worktree add -b "$branch_name" "$worktree_path" "build/${pitch_name}"
    # Install dependencies
    (cd "$worktree_path" && eval "$CMD_INSTALL") >/dev/null 2>&1

    # Symlink env files into scope worktree (reads apps[].path + env_files from config.json)
    while IFS= read -r env_file; do
      [ -z "$env_file" ] && continue
      [ -f "$REPO_ROOT/$env_file" ] && ln -sf "$REPO_ROOT/$env_file" "$worktree_path/$env_file"
    done < <(jq -r '.apps[] | .path as $p | .env_files[] | "\($p)/\(.)"' "$BINARYOS_CONFIG")

    # Write worktree path for scope state
    local scope_state_dir="$BUILD_STATE_DIR/scope-${scope}"
    mkdir -p "$scope_state_dir"
    echo "$worktree_path" > "$scope_state_dir/worktree-path.txt"
  done
}

cleanup_wave_worktrees() {
  local pitch_name="$1"
  shift
  local scopes="$*"

  local scope
  for scope in $scopes; do
    local branch_name="build/${pitch_name}--scope-${scope}"
    local worktree_path="$REPO_ROOT/.claude/worktrees/${pitch_name}-scope-${scope}"

    if [ -d "$worktree_path" ]; then
      git -C "$REPO_ROOT" worktree remove --force "$worktree_path" 2>/dev/null || rm -rf "$worktree_path"
    fi
    git -C "$REPO_ROOT" branch -D "$branch_name" 2>/dev/null || true
    rm -rf "$BUILD_STATE_DIR/scope-${scope}"
  done

  # Re-enable git gc
  if [ -n "$_orig_gc_auto" ]; then
    git -C "$REPO_ROOT" config gc.auto "$_orig_gc_auto"
  else
    git -C "$REPO_ROOT" config --unset gc.auto 2>/dev/null || true
  fi
}

# ============================================================
# Wave merge protocol (within-pitch scope merge)
# Merges scope branches into the pitch worktree (no checkout on main repo).
# Acquires global git mutex to serialize merge across concurrent pitches
# ============================================================
merge_wave_branches() {
  local pitch_name="$1"
  shift
  local scopes="$*"

  # Acquire global git mutex to serialize checkout+merge across concurrent pitches.
  local git_waited=0
  while ! mkdir "$MERGE_LOCK_DIR" 2>/dev/null; do
    sleep 1
    git_waited=$((git_waited + 1))
    if [ "$git_waited" -ge "$GIT_MUTEX_TIMEOUT" ]; then
      echo "[auto-build] FATAL: Could not acquire git merge lock after ${GIT_MUTEX_TIMEOUT}s" >&2
      return 1
    fi
  done
  echo "$PITCH_NAME" > "$MERGE_LOCK_DIR/owner"

  local scope
  for scope in $(echo "$scopes" | tr ' ' '\n' | sort); do
    local scope_branch="build/${pitch_name}--scope-${scope}"
    local scope_status
    scope_status=$(jq -r ".scopes[] | select(.name == \"$scope\") | .status" "$PROGRESS_FILE")

    if [ "$scope_status" != "Done" ]; then
      echo "[auto-build] Skipping scope $scope (status: $scope_status)." >&2
      continue
    fi

    if ! git -C "$PITCH_WORKTREE" merge --no-ff "$scope_branch" -m "merge: scope ${scope} into pitch branch"; then
      echo "[auto-build] FATAL: Merge conflict merging scope $scope. This indicates a wave scheduler bug." >&2
      echo "Scopes in the same wave should have disjoint file sets." >&2
      git -C "$PITCH_WORKTREE" merge --abort 2>/dev/null || true
      rmdir "$MERGE_LOCK_DIR" 2>/dev/null || true
      exit 1
    fi
    git -C "$REPO_ROOT" branch -D "$scope_branch" 2>/dev/null || true
  done

  # Post-merge static validation (install first — merged scope may have modified lockfile)
  (cd "$PITCH_WORKTREE" && eval "$CMD_INSTALL --silent" && eval "$CMD_VERIFY --output-logs=errors-only") || {
    echo "[auto-build] WARNING: Post-merge static validation failed." >&2
  }

  rmdir "$MERGE_LOCK_DIR" 2>/dev/null || true
}

# ============================================================
# Merge scope statuses into progress.json
# ============================================================
merge_scope_statuses() {
  local scopes="$*"
  local scope
  for scope in $scopes; do
    local status_file="$BUILD_STATE_DIR/scope-${scope}/status.json"
    if [ -f "$status_file" ]; then
      local scope_status
      scope_status=$(jq -r '.status' "$status_file" 2>/dev/null || echo "Done")
      write_progress "(.scopes[] | select(.name == \"$scope\")).status = \"$scope_status\""
    fi
  done
}

# ============================================================
# Update wave status in progress.json
# ============================================================
update_wave_status() {
  local wave_idx="$1"
  local status="$2"
  write_progress ".waves.wave_status[$wave_idx] = \"$status\""
}

increment_e2e_attempts() {
  local wave_idx="$1"
  local current
  current=$(jq ".waves.e2e_attempts[$wave_idx]" "$PROGRESS_FILE")
  write_progress ".waves.e2e_attempts[$wave_idx] = $((current + 1))"
}

# ============================================================
# Per-scope quality gates: Gates 13-15 (acceptance, regression, coverage)
# Called after scope work is merged into the pitch branch.
# Gate 16 (E2E) is handled separately by run_post_wave_e2e.
# ============================================================
run_scope_quality_gates() {
  local scope="$1"
  local work_dir="$PITCH_WORKTREE"
  local gate_failed=false

  # Gate 13: Acceptance tests must pass (blocking)
  echo "[auto-build] Gate 13: Running acceptance tests for scope $scope..." >&2
  local g13_failed=false

  local app_dir
  while IFS= read -r app_dir; do
    [ -z "$app_dir" ] && continue
    [ -d "$work_dir/$app_dir" ] || continue
    if find "$work_dir/$app_dir" -type f -name '*.acceptance.spec.ts' 2>/dev/null | grep -q .; then
      if ! (cd "$work_dir/$app_dir" && npx jest --testPathPattern='acceptance\.spec' 2>&1); then
        echo "[auto-build] GATE 13 FAILURE (scope $scope): Backend acceptance tests failed in $app_dir" >&2
        g13_failed=true
      fi
    fi
  done < <(jq -r '.apps[] | select(.type == "backend") | .path' "$BINARYOS_CONFIG")

  local frontend_dir
  frontend_dir=$(jq -r '.apps[] | select(.type == "frontend") | .path' "$BINARYOS_CONFIG" | head -1)
  if find "$work_dir/$frontend_dir" -type f \( -name '*.acceptance.test.ts' -o -name '*.acceptance.test.tsx' \) 2>/dev/null | grep -q .; then
    if ! (cd "$work_dir/$frontend_dir" && npx vitest run --config vitest.unit.config.ts --testPathPattern='acceptance\.(test|spec)' 2>&1); then
      echo "[auto-build] GATE 13 FAILURE (scope $scope): Frontend acceptance tests failed in $frontend_dir" >&2
      g13_failed=true
    fi
  fi

  if [ "$g13_failed" = "true" ]; then
    gate_failed=true
  else
    echo "[auto-build] Gate 13: Acceptance tests passed." >&2
  fi

  # Gate 14: Regression tests (warning only — never blocks)
  local regression_failures=0
  while IFS= read -r app_dir; do
    [ -z "$app_dir" ] && continue
    [ -d "$work_dir/$app_dir" ] || continue
    if find "$work_dir/$app_dir" -type f -name '*.spec.ts' 2>/dev/null | grep -q .; then
      if ! (cd "$work_dir/$app_dir" && npx jest --testPathIgnorePatterns='acceptance' 2>&1); then
        regression_failures=$((regression_failures + 1))
      fi
    fi
  done < <(jq -r '.apps[] | select(.type == "backend") | .path' "$BINARYOS_CONFIG")
  if find "$work_dir/$frontend_dir/tests" -type f \( -name '*.spec.ts' -o -name '*.spec.tsx' \) 2>/dev/null | grep -q .; then
    if ! (cd "$work_dir/$frontend_dir" && npx vitest run --config vitest.unit.config.ts --testPathIgnorePatterns='acceptance' 2>&1); then
      regression_failures=$((regression_failures + 1))
    fi
  fi
  if [ "$regression_failures" -gt 0 ]; then
    echo "[auto-build] WARNING: Gate 14: ${regression_failures} non-acceptance test suite(s) failed. Logged for MR review." >&2
  fi

  # Gate 15: Coverage on files changed since pitch branch diverged from base branch (blocking)
  local coverage_threshold="${COVERAGE_THRESHOLD:-70}"
  local base_sha
  base_sha=$(git -C "$work_dir" merge-base "$BASE_BRANCH" HEAD 2>/dev/null || echo "")
  if [ -n "$base_sha" ]; then
    local changed_src_files
    changed_src_files=$(git -C "$work_dir" diff --name-only "$base_sha..HEAD" -- '*.ts' '*.tsx' 2>/dev/null | \
      grep -E '^apps/.*/src/' | grep -v '\.spec\.' | grep -v '\.test\.' | grep -v '\.d\.ts$' || true)

    if [ -n "$changed_src_files" ]; then
      local coverage_failed=false

      # Frontend (Vitest)
      local fe_dir
      fe_dir=$(jq -r '.apps[] | select(.type == "frontend") | .path' "$BINARYOS_CONFIG" | head -1)
      local fe_files
      fe_files=$(echo "$changed_src_files" | grep "^${fe_dir}/" || true)
      if [ -n "$fe_files" ]; then
        local include_pattern
        include_pattern=$(echo "$fe_files" | sed "s|^${fe_dir}/||" | tr '\n' ',' | sed 's/,$//')
        (cd "$work_dir/$fe_dir" && npx vitest run --config vitest.unit.config.ts --coverage --coverage.include="$include_pattern" 2>&1) || true
        local coverage_json="$work_dir/$fe_dir/coverage/coverage-summary.json"
        if [ -f "$coverage_json" ] && command -v jq >/dev/null 2>&1; then
          local low_coverage
          low_coverage=$(jq -r --argjson threshold "$coverage_threshold" \
            'to_entries[] | select(.key != "total") | select(.value.lines.pct < $threshold) | .key' \
            "$coverage_json" 2>/dev/null || true)
          if [ -n "$low_coverage" ]; then
            echo "[auto-build] GATE 15 FAILURE (scope $scope): Files below ${coverage_threshold}% coverage in $fe_dir:" >&2
            echo "$low_coverage" >&2
            coverage_failed=true
          fi
        fi
      fi

      # Backend (Jest)
      while IFS= read -r app_dir; do
        [ -z "$app_dir" ] && continue
        local app_files
        app_files=$(echo "$changed_src_files" | grep "^${app_dir}/" || true)
        if [ -n "$app_files" ]; then
          local collect_from
          collect_from=$(echo "$app_files" | sed "s|^${app_dir}/||" | tr '\n' ',' | sed 's/,$//')
          (cd "$work_dir/$app_dir" && npx jest --coverage --collectCoverageFrom="$collect_from" 2>&1) || true
          local coverage_json="$work_dir/${app_dir}/coverage/coverage-summary.json"
          if [ -f "$coverage_json" ] && command -v jq >/dev/null 2>&1; then
            local low_coverage
            low_coverage=$(jq -r --argjson threshold "$coverage_threshold" \
              'to_entries[] | select(.key != "total") | select(.value.lines.pct < $threshold) | .key' \
              "$coverage_json" 2>/dev/null || true)
            if [ -n "$low_coverage" ]; then
              echo "[auto-build] GATE 15 FAILURE (scope $scope): Files below ${coverage_threshold}% coverage in $app_dir:" >&2
              echo "$low_coverage" >&2
              coverage_failed=true
            fi
          fi
        fi
      done < <(jq -r '.apps[] | select(.type == "backend") | .path' "$BINARYOS_CONFIG")

      if [ "$coverage_failed" = "true" ]; then
        gate_failed=true
      fi
    fi
  fi

  if [ "$gate_failed" = "true" ]; then
    return 1
  fi
  echo "[auto-build] Scope $scope quality gates (13-15) passed." >&2
  return 0
}

# ============================================================
# Main execution
# ============================================================
echo "[auto-build] Pitch: $PITCH_NAME"
echo "[auto-build] Max sessions: $MAX_SESSIONS | Max concurrent: $BINARYOS_MAX_CONCURRENT"
echo ""

# Resolve pitch file early — needed by init_build_state and wave computation
PITCH_FILE=""
for candidate in "$REPO_ROOT/.binaryos/pitches/"*"${PITCH_NAME}"*.md; do
  if [ -f "$candidate" ]; then
    PITCH_FILE="$candidate"
    break
  fi
done
if [ -z "$PITCH_FILE" ]; then
  echo "[auto-build] FATAL: Pitch file not found for $PITCH_NAME" >&2
  exit 1
fi

# Infrastructure pre-check: fail fast if Docker containers aren't running.
# Avoids creating build state + worktrees only to discover tests can't run.
if ! bash "$REPO_ROOT/.binaryos/scripts/run-final-tests.sh" --check-only 2>&1; then
  echo "[auto-build] FATAL: Infrastructure not ready. Start containers as documented in your project setup." >&2
  exit 2
fi

# Self-initialize build state if progress.json doesn't exist yet.
# Replicates SKILL.md Step 0 state setup: branch, pitch worktree, progress.json,
# Gate 11 baseline, delegation symlink. Phase change + Build Log scaffold are
# handled in the post-init/resume idempotent block (after PITCH_FILE redirect).
init_build_state() {
  echo "[auto-build] Initializing build state for $PITCH_NAME..."

  # 1. State directory
  mkdir -p "$BUILD_STATE_DIR"

  # 2. progress.json from pitch scope headings (SKILL.md Step 0 pipeline)
  jq -n \
    --argjson scopes "$(awk '/^### Scope [0-9]/' "$PITCH_FILE" | \
      sed 's/### Scope \([0-9]*\): .*/\1/' | \
      jq -R -s 'split("\n") | map(select(. != "")) | map({
        name: ., status: "Pending", classification: "", hill: 0, tasks: [],
        started_at: null, completed_at: null, duration_s: null, branch: null, worktree: null
      })')" \
    --arg pitch "$PITCH_NAME" \
    '{
      pitch: $pitch,
      created: (now | todate),
      scopes: $scopes,
      waves: {computed: false, groups: [], current_wave: 0, wave_status: [], e2e_attempts: []}
    }' > "$PROGRESS_FILE"

  # 3. Pitch-level git branch (merge target for merge_wave_branches)
  if ! git -C "$REPO_ROOT" rev-parse --verify "build/${PITCH_NAME}" >/dev/null 2>&1; then
    git -C "$REPO_ROOT" branch "build/${PITCH_NAME}" "$BASE_BRANCH"
  fi

  # 4. Create pitch worktree (merge target — main repo stays on base branch)
  if [ -d "$PITCH_WORKTREE" ]; then
    git -C "$REPO_ROOT" worktree remove --force "$PITCH_WORKTREE" 2>/dev/null || rm -rf "$PITCH_WORKTREE"
  fi
  git -C "$REPO_ROOT" worktree add "$PITCH_WORKTREE" "build/${PITCH_NAME}"
  (cd "$PITCH_WORKTREE" && eval "$CMD_INSTALL") >/dev/null 2>&1

  # Symlink env files into pitch worktree (reads apps[].path + env_files from config.json)
  while IFS= read -r env_file; do
    [ -z "$env_file" ] && continue
    [ -f "$REPO_ROOT/$env_file" ] && ln -sf "$REPO_ROOT/$env_file" "$PITCH_WORKTREE/$env_file"
  done < <(jq -r '.apps[] | .path as $p | .env_files[] | "\($p)/\(.)"' "$BINARYOS_CONFIG")

  # 5. Gate 11 baseline
  git -C "$REPO_ROOT" diff --name-only 2>/dev/null | \
    grep -v '\.claude/' | grep -v '\.binaryos/' | sort \
    > "$BUILD_STATE_DIR/main-repo-baseline-dirty.txt" 2>/dev/null || true

  # 6. Delegation template symlink
  ln -sf "$REPO_ROOT/.claude/skills/build/delegation-template.md" \
    "$BUILD_STATE_DIR/delegation-template.md"

  local scope_count
  scope_count=$(jq '.scopes | length' "$PROGRESS_FILE")
  echo "[auto-build] Build state initialized. $scope_count scopes found."
}

if [ ! -f "$PROGRESS_FILE" ]; then
  init_build_state
fi

# Ensure pitch worktree exists (may be missing after interrupted session)
if [ ! -d "$PITCH_WORKTREE" ]; then
  git -C "$REPO_ROOT" worktree add "$PITCH_WORKTREE" "build/${PITCH_NAME}"
  (cd "$PITCH_WORKTREE" && eval "$CMD_INSTALL") >/dev/null 2>&1
  while IFS= read -r env_file; do
    [ -z "$env_file" ] && continue
    [ -f "$REPO_ROOT/$env_file" ] && ln -sf "$REPO_ROOT/$env_file" "$PITCH_WORKTREE/$env_file"
  done < <(jq -r '.apps[] | .path as $p | .env_files[] | "\($p)/\(.)"' "$BINARYOS_CONFIG")
fi

# Redirect PITCH_FILE to pitch worktree copy (all subsequent reads/writes use worktree)
PITCH_FILE="$PITCH_WORKTREE/${PITCH_FILE#$REPO_ROOT/}"

# Phase change + Build Log scaffold (idempotent — safe on both init and resume)
sed -i '' 's/^\*\*Phase:\*\* Scoped/**Phase:** Building/' "$PITCH_FILE"
if ! grep -q '^## Build Log' "$PITCH_FILE"; then
  today=$(date +%Y-%m-%d)
  cat >> "$PITCH_FILE" << BUILDLOG

## Build Log

**Branch:** \`build/${PITCH_NAME}\`
**Started:** ${today}
**Phase:** Building

### Progress

| Scope | Name | Status | Hill | Tasks | Notes |
| ----- | ---- | ------ | ---- | ----- | ----- |

### Decisions

| # | Scope | Decision | Rationale | Alternative Considered |
| - | ----- | -------- | --------- | ---------------------- |

### Cuts Made

| # | Scope | Item | Classification | Rationale |
| - | ----- | ---- | -------------- | --------- |

### Learnings

BUILDLOG
fi

# Claim a port slot to avoid collisions with parallel pitches
PORT_SLOT=$(claim_port_slot)
PORT_OFFSET=$((PORT_SLOT - 3100))

# Export per-app ports from the port-slots output (BUILD_PORT_{APP_NAME} variables)
# Also export legacy PORT/VITE_DEV_PORT for backward compatibility with hooks
if [ -f "$BINARYOS_CONFIG" ] && command -v jq >/dev/null 2>&1; then
  _first_backend_port=""
  _first_frontend_port=""
  while IFS=$'\t' read -r app_name app_type app_port; do
    [ -z "$app_port" ] || [ "$app_port" = "null" ] && continue
    actual_port=$((app_port + PORT_OFFSET))
    var_name="BUILD_PORT_$(echo "$app_name" | tr '[:lower:]-' '[:upper:]_')"
    eval "export $var_name=$actual_port"
    if [ "$app_type" = "backend" ] && [ -z "$_first_backend_port" ]; then
      _first_backend_port="$actual_port"
    fi
    if [ "$app_type" = "frontend" ] && [ -z "$_first_frontend_port" ]; then
      _first_frontend_port="$actual_port"
    fi
  done < <(jq -r '.apps[] | select(.port != null) | [.name, .type, (.port | tostring)] | @tsv' "$BINARYOS_CONFIG")
  # Legacy exports for hooks
  [ -n "$_first_backend_port" ] && export PORT="$_first_backend_port" BUILD_API_PORT="$_first_backend_port"
  [ -n "$_first_frontend_port" ] && export VITE_DEV_PORT="$_first_frontend_port" BUILD_PORTAL_PORT="$_first_frontend_port"
fi

echo "[auto-build] Claimed port slot $PORT_SLOT (offset: $PORT_OFFSET)"

# Write global active-pitch marker so orchestrator-edit-guard knows a build is active.
# For parallel builds, the file contains the pitch name of whoever wrote it last —
# only the last writer removes it on EXIT (guard checks existence, not content).
echo "$PITCH_NAME" > "$ACTIVE_PITCH_FILE"

# Warn if this pitch overlaps with other active pitches
check_cross_pitch_overlap "$PITCH_NAME"

# Compute waves if not already computed
WAVES_COMPUTED=$(jq -r '.waves.computed // false' "$PROGRESS_FILE")
if [ "$WAVES_COMPUTED" != "true" ]; then
  compute_waves "$PITCH_FILE"
fi

# Wave execution loop
WAVE_COUNT=$(jq '.waves.groups | length' "$PROGRESS_FILE")

# --- State machine functions (one per state, avoid Bash 4+ ;;&) ---

do_wave_pending() {
  # $1=wave_idx, uses WAVE_SCOPES, SCOPE_COUNT globals
  local wave_idx="$1"
  if [ "$SCOPE_COUNT" -eq 1 ]; then
    # Single-scope wave: synchronous execution with per-scope worktree
    # (consistent with multi-scope path — merge_wave_branches needs a scope branch)
    local the_scope
    the_scope=$(echo "$WAVE_SCOPES" | tr -d '[:space:]')
    SESSION_COUNT=$((SESSION_COUNT + 1))
    if [ "$SESSION_COUNT" -gt "$MAX_SESSIONS" ]; then
      echo "[auto-build] FATAL: Exceeded max sessions ($MAX_SESSIONS)." >&2
      exit 1
    fi
    echo "[auto-build] Session $SESSION_COUNT: building scope $the_scope"
    export BUILD_SCOPE_NUM="$the_scope"

    # Create per-scope worktree (consistent with multi-scope path)
    prepare_wave_worktrees "$PITCH_NAME" "$the_scope"

    # Per-scope task dir (isolates task files)
    local scope_task_dir="$BUILD_STATE_DIR/scope-${the_scope}"
    mkdir -p "$scope_task_dir"
    export BUILD_SCOPE_TASK_DIR="$scope_task_dir"

    rm -f "$scope_task_dir"/task-*-spec.md "$scope_task_dir"/task-*-report.json 2>/dev/null || true

    # Each scope runs as a single claude -p session (one task per scope).
    # If multi-task scopes are added later, this must be incremented per iteration.
    export TASK_NUMBER="1"

    local _scope_branch="build/${PITCH_NAME}--scope-${the_scope}"
    local _scope_worktree="$REPO_ROOT/.claude/worktrees/${PITCH_NAME}-scope-${the_scope}"
    record_scope_start "$the_scope" "$_scope_branch" "$_scope_worktree"
    local _scope_start_epoch
    _scope_start_epoch=$(date +%s)

    set +e
    run_scope_with_timeout "$SCOPE_TIMEOUT_S" \
      claude -p --dangerously-skip-permissions "/build $PITCH_NAME --scope $the_scope"
    local exit_code=$?
    set -e

    record_scope_end "$the_scope" "$_scope_start_epoch"
    echo "[auto-build] Session $SESSION_COUNT exited (code $exit_code)"

    # Detect timeout (exit 124 = GNU timeout convention)
    if [ "$exit_code" -eq 124 ]; then
      echo "[auto-build] Scope $the_scope timed out after $((SCOPE_TIMEOUT_S / 60)) minutes." >&2
      write_handoff_json "$the_scope" "Scope timed out after $((SCOPE_TIMEOUT_S / 60)) minutes"
      write_progress "(.scopes[] | select(.name == \"$the_scope\")).status = \"Failed\""
      echo "[auto-build] FATAL: Scope $the_scope timed out. Human review required." >&2
      exit 1
    fi

    local _scope_status="Done"; [ "$exit_code" -ne 0 ] && _scope_status="Failed"
    printf '{"status": "%s", "exit_code": %d}\n' "$_scope_status" "$exit_code" \
      > "$scope_task_dir/status.json"

    # Write handoff context on scope failure (non-timeout)
    if [ "$exit_code" -ne 0 ]; then
      write_handoff_json "$the_scope" "Scope-builder exited with code $exit_code"
    fi

    merge_scope_statuses "$the_scope"
    merge_wave_branches "$PITCH_NAME" "$the_scope"

    if ! run_scope_quality_gates "$the_scope"; then
      write_handoff_json "$the_scope" "Quality gates (13-15) failed after merge"
      echo "[auto-build] FATAL: Scope $the_scope failed quality gates. Human review required." >&2
      exit 1
    fi
    if should_run_wave_verification "$wave_idx"; then
      if ! run_post_wave_e2e "$wave_idx"; then
        update_wave_status "$wave_idx" "E2E-Failed"
        do_wave_e2e_failed "$wave_idx"
        return
      fi
    fi
    update_wave_status "$wave_idx" "Validated"
  else
    # Multi-scope wave: parallel execution with interleaved acquire+launch
    # to prevent deadlock when wave has more scopes than BINARYOS_MAX_CONCURRENT
    prepare_wave_worktrees "$PITCH_NAME" $WAVE_SCOPES

    local bg_pids=""
    local scope
    for scope in $WAVE_SCOPES; do
      SESSION_COUNT=$((SESSION_COUNT + 1))
      if [ "$SESSION_COUNT" -gt "$MAX_SESSIONS" ]; then
        echo "[auto-build] FATAL: Exceeded max sessions ($MAX_SESSIONS)." >&2
        exit 1
      fi

      # Acquire slot then immediately launch — when early jobs finish and
      # free slots, later scopes can acquire them without deadlock.
      acquire_session_slot "scope-${scope}-$$"
      echo "[auto-build] Session $SESSION_COUNT: building scope $scope (parallel)"
      export BUILD_SCOPE_NUM="$scope"

      # Task state dir: per-scope subdir to isolate task-{N} files from sibling scopes
      local scope_task_dir="$BUILD_STATE_DIR/scope-${scope}"
      mkdir -p "$scope_task_dir"
      export BUILD_SCOPE_TASK_DIR="$scope_task_dir"

      # Clean up task spec/report files from any previous scope to prevent Gate 12 confusion
      rm -f "$BUILD_STATE_DIR/scope-${scope}"/task-*-spec.md "$BUILD_STATE_DIR/scope-${scope}"/task-*-report.json 2>/dev/null || true

      (
        export TASK_NUMBER="1"
        _sc_branch="build/${PITCH_NAME}--scope-${scope}"
        _sc_worktree="$REPO_ROOT/.claude/worktrees/${PITCH_NAME}-scope-${scope}"
        record_scope_start "$scope" "$_sc_branch" "$_sc_worktree"
        _sc_start_epoch=$(date +%s)

        set +e
        run_scope_with_timeout "$SCOPE_TIMEOUT_S" \
          claude -p --dangerously-skip-permissions "/build $PITCH_NAME --scope $scope"
        _sc_exit=$?
        set -e

        record_scope_end "$scope" "$_sc_start_epoch"

        # Detect timeout
        if [ "$_sc_exit" -eq 124 ]; then
          echo "[auto-build] Scope $scope timed out after $((SCOPE_TIMEOUT_S / 60)) minutes." >&2
          write_handoff_json "$scope" "Scope timed out after $((SCOPE_TIMEOUT_S / 60)) minutes"
          _sc_exit=1
        fi

        # Write status.json so parent's merge_scope_statuses can read it
        _sc_status="Done"; [ "$_sc_exit" -ne 0 ] && _sc_status="Failed"
        printf '{"status": "%s", "exit_code": %d}\n' "$_sc_status" "$_sc_exit" \
          > "$BUILD_STATE_DIR/scope-${scope}/status.json"

        # Write handoff context on scope failure
        if [ "$_sc_exit" -ne 0 ] && [ "$_sc_exit" -ne 124 ]; then
          write_handoff_json "$scope" "Scope-builder exited with code $_sc_exit"
        fi

        # NOTE: release_session_slot updates OWNED_SESSION_SLOTS in this subshell only.
        # Parent's cleanup trap may attempt double-release, which is harmless (rm -rf on non-existent dir).
        release_session_slot "scope-${scope}-$$"
      ) &
      bg_pids="$bg_pids $!"
    done

    # Wait for all parallel sessions
    local pid
    for pid in $bg_pids; do
      wait "$pid" || true
    done
    unset BUILD_SCOPE_NUM

    update_wave_status "$wave_idx" "Executing"
    # Fall through to Executing
    do_wave_executing "$wave_idx"
  fi
}

do_wave_executing() {
  local wave_idx="$1"
  merge_scope_statuses $WAVE_SCOPES
  merge_wave_branches "$PITCH_NAME" $WAVE_SCOPES
  update_wave_status "$wave_idx" "Merged"
  # Fall through to Merged
  do_wave_merged "$wave_idx"
}

do_wave_merged() {
  local wave_idx="$1"
  # Static validation
  (cd "$PITCH_WORKTREE" && eval "$CMD_VERIFY") || {
    echo "[auto-build] WARNING: Static validation failed after merge." >&2
  }

  # Run per-scope quality gates (13-15) on the merged state
  local scope
  for scope in $WAVE_SCOPES; do
    if ! run_scope_quality_gates "$scope"; then
      write_handoff_json "$scope" "Quality gates (13-15) failed after wave merge"
      echo "[auto-build] FATAL: Quality gates failed after wave merge. Human review required." >&2
      exit 1
    fi
  done

  if should_run_wave_verification "$wave_idx"; then
    if ! run_post_wave_e2e "$wave_idx"; then
      update_wave_status "$wave_idx" "E2E-Failed"
      do_wave_e2e_failed "$wave_idx"
      return
    fi
  fi
  update_wave_status "$wave_idx" "Validated"
}

do_wave_e2e_failed() {
  local wave_idx="$1"

  # Re-check infrastructure before wasting a fix session on infra issues
  if ! bash "$REPO_ROOT/.binaryos/scripts/run-final-tests.sh" --check-only >/dev/null 2>&1; then
    echo "[auto-build] FATAL: Infrastructure went down during build. Cannot run E2E tests." >&2
    echo "  Restart containers as documented in your project setup." >&2
    echo "  Then resume:  bash .binaryos/scripts/auto-build.sh $PITCH_NAME" >&2
    exit 2
  fi

  local e2e_attempts
  e2e_attempts=$(jq ".waves.e2e_attempts[$wave_idx]" "$PROGRESS_FILE")
  # N fix attempts means N+1 total E2E runs (original + N retries)
  if [ "$e2e_attempts" -ge "$MAX_SCOPE_RETRIES" ]; then
    echo "[auto-build] FATAL: E2E failed after $MAX_SCOPE_RETRIES fix attempts. Human review required." >&2
    echo "See: $BUILD_STATE_DIR/wave-${wave_idx}-e2e-failure.log" >&2
    exit 1
  fi
  increment_e2e_attempts "$wave_idx"

  echo "[auto-build] Launching E2E fix session (attempt $((e2e_attempts + 1)))..."
  SESSION_COUNT=$((SESSION_COUNT + 1))
  local failure_log="$BUILD_STATE_DIR/wave-${wave_idx}-e2e-failure.log"
  local failure_context=""
  if [ -f "$failure_log" ]; then
    failure_context=$(tail -50 "$failure_log")
  fi

  # Construct combined boundary from all scopes in this wave.
  # Prefer the scope's persisted boundary.txt from build-state; fall back to
  # extracting the Boundary block from the pitch file.
  local combined_boundary
  combined_boundary="$(mktemp "${TMPDIR:-/tmp}/binaryos_e2e_boundary.XXXXXX")"
  local scope_list=""
  local scope
  for scope in $WAVE_SCOPES; do
    scope_list="${scope_list:+$scope_list,}$scope"
    local scope_boundary_file="$BUILD_STATE_DIR/scope-${scope}/boundary.txt"
    if [ -f "$scope_boundary_file" ]; then
      cat "$scope_boundary_file" >> "$combined_boundary"
    else
      # Fall back: extract Boundary block from pitch file scope section
      awk "
        /^### Scope ${scope}:/ { found=1; next }
        found && /^### Scope [0-9]/ { exit }
        found && /\*\*Boundary:\*\*/ { boundary=1; next }
        boundary && /^\\\`\\\`\\\`/ { if (inside) exit; inside=1; next }
        boundary && inside { print }
      " "$PITCH_FILE" >> "$combined_boundary"
    fi
  done
  # Add orchestration meta-paths
  echo ".binaryos/build-state/${PITCH_NAME}/" >> "$combined_boundary"
  echo ".binaryos/pitches/" >> "$combined_boundary"
  # Deduplicate
  sort -u "$combined_boundary" -o "$combined_boundary"
  # Write combined boundary to the canonical location that enforce-boundary.sh reads.
  # This replaces the single-scope boundary.txt for the duration of the E2E fix session.
  cp "$combined_boundary" "$BUILD_STATE_DIR/boundary.txt"
  rm -f "$combined_boundary"
  export BUILD_SCOPE_NUM="e2e-fix"

  set +e
  (cd "$PITCH_WORKTREE" && claude -p --dangerously-skip-permissions "Fix the following E2E failures. The tests are correct, the implementation is wrong.

BOUNDARY: You may ONLY edit files listed in the combined scope boundary. Do not modify files outside those boundaries.

Failures:
$failure_context")
  set -e
  export BUILD_SCOPE_NUM="$scope_list"

  update_wave_status "$wave_idx" "Merged"
  # Retry: re-run merged state
  do_wave_merged "$wave_idx"
}

do_wave_finalize() {
  local wave_idx="$1"
  if wave_needs_type_bridge "$wave_idx"; then
    run_type_bridge
  fi
  cleanup_wave_worktrees "$PITCH_NAME" $WAVE_SCOPES
  update_wave_status "$wave_idx" "Done"
}

# --- Main wave execution loop ---
for wave_idx in $(seq 0 $((WAVE_COUNT - 1))); do
  WAVE_STATUS=$(jq -r ".waves.wave_status[$wave_idx]" "$PROGRESS_FILE")
  WAVE_SCOPES=$(jq -r ".waves.groups[$wave_idx][]" "$PROGRESS_FILE")
  SCOPE_COUNT=$(echo "$WAVE_SCOPES" | wc -w | tr -d ' ')

  echo "[auto-build] === Wave $((wave_idx + 1))/$WAVE_COUNT (scopes: $WAVE_SCOPES, status: $WAVE_STATUS) ==="

  case "$WAVE_STATUS" in
    Done)
      echo "[auto-build] Wave already done. Skipping."
      continue
      ;;
    Validated)
      do_wave_finalize "$wave_idx"
      continue
      ;;
    Pending)
      do_wave_pending "$wave_idx"
      ;;
    Executing)
      do_wave_executing "$wave_idx"
      ;;
    Merged)
      do_wave_merged "$wave_idx"
      ;;
    E2E-Failed)
      do_wave_e2e_failed "$wave_idx"
      ;;
  esac

  # After state machine, finalize if we reached Validated
  FINAL_STATUS=$(jq -r ".waves.wave_status[$wave_idx]" "$PROGRESS_FILE")
  if [ "$FINAL_STATUS" = "Validated" ]; then
    do_wave_finalize "$wave_idx"
  fi
done

# All waves done — final verification
echo ""
echo "[auto-build] All waves complete. Running final verification..."
(cd "$PITCH_WORKTREE" && eval "$CMD_VERIFY" && eval "$CMD_FORMAT_CHECK") || {
  echo "[auto-build] WARNING: Final static verification has failures." >&2
}

echo "[auto-build] Build complete. Total sessions: $SESSION_COUNT"
echo "[auto-build] Ready for /build Step 5 (Ship)."
