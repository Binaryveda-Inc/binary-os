#!/usr/bin/env bash
# BinaryOS framework — pre-build gate: merged Gate 1 (Red) + Gate 2 (Traceability).
# Part of the BinaryOS open-source build orchestration framework.
#
# Invoked by orchestrator before builder runs, after test-architect scaffold commit.
#
# Arguments:
#   $1 = pitch file path (relative to repo root or absolute)
#   $2 = scope number (e.g., "001")
#   $3 = affected directories (colon-separated, e.g., apps/platform-api:apps/platform-portal)
#
# Exit codes:
#   0 = Both gates pass
#   2 = Gate failure (blocks build)

set -euo pipefail

PITCH_FILE="${1:?Usage: pre-build-gate.sh <pitch-file> <scope-number> <affected-dirs>}"
SCOPE_NUM="${2:?Usage: pre-build-gate.sh <pitch-file> <scope-number> <affected-dirs>}"
AFFECTED_DIRS="${3:?Usage: pre-build-gate.sh <pitch-file> <scope-number> <affected-dirs>}"

# Resolve pitch file to absolute path before cd changes cwd
PITCH_FILE="$(cd "$(dirname "$PITCH_FILE")" && pwd)/$(basename "$PITCH_FILE")"

# Source shared library (cross-directory: .binaryos/scripts/ -> .claude/hooks/)
source "${CLAUDE_PROJECT_DIR:-.}/.claude/hooks/_resolve-pitch.sh"
cd "$WORK_DIR"

# Read config for app type classification
BINARYOS_CONFIG="${CLAUDE_PROJECT_DIR:-.}/.binaryos/config.json"

# --- Helper: split colon-separated dirs into array ---
_split_dirs() {
  _DIR_ARRAY=()
  _remaining="$1"
  while [ -n "$_remaining" ]; do
    case "$_remaining" in
      *:*) _DIR_ARRAY+=("${_remaining%%:*}"); _remaining="${_remaining#*:}" ;;
      *)   _DIR_ARRAY+=("$_remaining"); _remaining="" ;;
    esac
  done
}

# ============================================================
# Gate 1: Red Gate — all acceptance tests must FAIL
# Note: .guard.test.ts files (regression guards, @regression tag)
# are intentionally excluded — they must pass before AND after build.
# ============================================================
gate_1_red() {
  local pitch_file="$1" scope_num="$2" affected_dirs="$3"
  _split_dirs "$affected_dirs"

  # Collect acceptance test files from affected directories
  local acceptance_files=()
  local dir
  for dir in ${_DIR_ARRAY[@]+"${_DIR_ARRAY[@]}"}; do
    while IFS= read -r -d '' file; do
      acceptance_files+=("$file")
    done < <(find "$dir" -type f \( -name '*.acceptance.spec.ts' -o -name '*.acceptance.spec.tsx' -o -name '*.acceptance.test.ts' -o -name '*.acceptance.test.tsx' -o -name '*.acceptance.e2e.ts' \) -print0 2>/dev/null)
  done

  if [ ${#acceptance_files[@]} -eq 0 ]; then
    echo "GATE 1 FAILURE: No acceptance test files found in affected directories." >&2
    echo "Test-architect must write .acceptance.spec.ts or .acceptance.test.tsx files." >&2
    return 1
  fi

  local total_tests_run=0
  local total_tests_passed=0

  for dir in ${_DIR_ARRAY[@]+"${_DIR_ARRAY[@]}"}; do
    # Find acceptance files in this directory
    local dir_files=()
    local f
    for f in ${acceptance_files[@]+"${acceptance_files[@]}"}; do
      case "$f" in "$dir"*) dir_files+=("$f") ;; esac
    done
    [ -z "${dir_files[@]+x}" ] && continue

    local num_run=0
    local num_passed=0
    local tmp_json

    # Determine app type from config (frontend -> Vitest, backend -> Jest)
    local app_type="backend"
    if [ -f "$BINARYOS_CONFIG" ] && command -v jq >/dev/null 2>&1; then
      app_type=$(jq -r --arg path "$dir" '.apps[] | select(.path == $path) | .type // "backend"' "$BINARYOS_CONFIG")
      [ -z "$app_type" ] && app_type="backend"
    fi

    if [ "$app_type" = "frontend" ]; then
      # Vitest for frontend — use integration as default. Only switch if ALL files
      # are under the same test category (contract or unit).
      local vitest_config="vitest.integration.config.ts"
      local all_contract=true all_unit=true
      local _cf
      for _cf in ${dir_files[@]+"${dir_files[@]}"}; do
        case "$_cf" in */contract/*) ;; *) all_contract=false ;; esac
        case "$_cf" in */unit/*)     ;; *) all_unit=false     ;; esac
      done
      if [ "$all_contract" = "true" ]; then
        vitest_config="vitest.contract.config.ts"
      elif [ "$all_unit" = "true" ]; then
        vitest_config="vitest.unit.config.ts"
      fi
      tmp_json="${TMPDIR:-/tmp}/gate1-vitest-$$.json"

      # Resolve the app path from config to strip from file paths
      local app_path="$dir"
      if [ -f "$BINARYOS_CONFIG" ] && command -v jq >/dev/null 2>&1; then
        local cfg_path
        cfg_path=$(jq -r --arg path "$dir" '.apps[] | select(.path == $path) | .path // empty' "$BINARYOS_CONFIG")
        [ -n "$cfg_path" ] && app_path="$cfg_path"
      fi

      # Strip app prefix from file paths for vitest
      local stripped_files=()
      for f in ${dir_files[@]+"${dir_files[@]}"}; do
        stripped_files+=("${f#${app_path}/}")
      done
      (cd "$app_path" && npx vitest run --reporter=json --config "$vitest_config" ${stripped_files[@]+"${stripped_files[@]}"} > "$tmp_json" 2>/dev/null) || true
      num_run=$(grep -o '"numTotalTests"[[:space:]]*:[[:space:]]*[0-9]*' "$tmp_json" 2>/dev/null | head -1 | grep -o '[0-9]*' || echo "0")
      num_passed=$(grep -o '"numPassedTests"[[:space:]]*:[[:space:]]*[0-9]*' "$tmp_json" 2>/dev/null | head -1 | grep -o '[0-9]*' || echo "0")
      rm -f "$tmp_json"
    else
      # Jest for backend apps.
      # Run from within the app directory when it has its own package.json with jest,
      # otherwise fall back to running from WORK_DIR with --roots flag.
      tmp_json="${TMPDIR:-/tmp}/gate1-jest-$$.json"
      if [ -f "$dir/package.json" ] && [ -f "$dir/jest.config.ts" -o -f "$dir/jest.config.js" ]; then
        # App has its own jest config -- cd into it and run without --roots
        (cd "$dir" && npx jest --json --testPathPattern='acceptance' > "$tmp_json" 2>/dev/null) || true
      else
        npx jest --json --testPathPattern='acceptance' --roots "$dir" > "$tmp_json" 2>/dev/null || true
      fi
      if command -v jq >/dev/null 2>&1; then
        num_run=$(jq -r '.numTotalTests // 0' "$tmp_json" 2>/dev/null || echo "0")
        num_passed=$(jq -r '.numPassedTests // 0' "$tmp_json" 2>/dev/null || echo "0")
      else
        num_run=$(grep -o '"numTotalTests"[[:space:]]*:[[:space:]]*[0-9]*' "$tmp_json" 2>/dev/null | head -1 | grep -o '[0-9]*' || echo "0")
        num_passed=$(grep -o '"numPassedTests"[[:space:]]*:[[:space:]]*[0-9]*' "$tmp_json" 2>/dev/null | head -1 | grep -o '[0-9]*' || echo "0")
      fi
      rm -f "$tmp_json"
    fi

    total_tests_run=$((total_tests_run + num_run))
    total_tests_passed=$((total_tests_passed + num_passed))
  done

  # numTestsRun == 0 -> scaffold doesn't compile
  if [ "$total_tests_run" -eq 0 ]; then
    echo "GATE 1 FAILURE: Zero tests ran — scaffold doesn't compile." >&2
    return 1
  fi

  # Any test passed -> tautological green
  if [ "$total_tests_passed" -gt 0 ]; then
    echo "GATE 1 FAILURE: ${total_tests_passed} acceptance test(s) already pass before builder — tautological green." >&2
    return 1
  fi

  return 0
}

# ============================================================
# Gate 2: Traceability — every NON-NEG R-ID has acceptance test
# ============================================================
gate_2_traceability() {
  local pitch_file="$1" scope_num="$2" affected_dirs="$3"
  _split_dirs "$affected_dirs"

  if [ ! -f "$pitch_file" ]; then
    echo "GATE 2 FAILURE: Pitch file not found: $pitch_file" >&2
    return 1
  fi

  # Extract current scope section from pitch file (BWK awk compatible)
  local scope_section
  scope_section=$(awk "
    /^### Scope ${scope_num}:/ { found=1; print; next }
    found && /^### Scope [0-9]/ { exit }
    found { print }
  " "$pitch_file")

  # Try without leading zeros if not found
  if [ -z "$scope_section" ]; then
    local stripped_num="${scope_num#0}"
    stripped_num="${stripped_num#0}"
    scope_section=$(awk "
      /^### Scope ${stripped_num}:/ { found=1; print; next }
      found && /^### Scope [0-9]/ { exit }
      found { print }
    " "$pitch_file")
  fi

  if [ -z "$scope_section" ]; then
    echo "GATE 2 FAILURE: Could not find Scope ${scope_num} section in pitch file." >&2
    return 1
  fi

  # Extract NON-NEG R-IDs from scope section (table rows with NON-NEGOTIABLE).
  # Normalize: R-001, r1, R1 -> R-1 (matches Gate 12 normalization in subagent-stop.sh)
  local non_neg_rids=()
  while IFS= read -r line; do
    case "$line" in *"|"*) ;; *) continue;; esac
    if echo "$line" | grep -qi '|[[:space:]]*NON-NEGOTIABLE[[:space:]]*|'; then
      while IFS= read -r rid; do
        rid=$(echo "$rid" | sed 's/\([rR]\)-*0*\([0-9][0-9]*\)/R-\2/g')
        non_neg_rids+=("$rid")
      done < <(echo "$line" | grep -oE '\bR-?[0-9]+\b')
    fi
  done <<< "$scope_section"

  # Deduplicate
  if [ ${#non_neg_rids[@]} -gt 0 ]; then
    local deduped=()
    while IFS= read -r item; do
      deduped+=("$item")
    done < <(printf '%s\n' "${non_neg_rids[@]}" | sort -u)
    non_neg_rids=("${deduped[@]}")
  fi

  if [ ${#non_neg_rids[@]} -eq 0 ]; then
    # No NON-NEG R-IDs — gate passes trivially
    return 0
  fi

  # Collect R-IDs from acceptance test files in affected directories.
  # Normalize: R-001, r1, R1 -> R-1 (matches Gate 12 normalization in subagent-stop.sh)
  local tested_rids=()
  local dir
  for dir in ${_DIR_ARRAY[@]+"${_DIR_ARRAY[@]}"}; do
    while IFS= read -r -d '' file; do
      while IFS= read -r rid; do
        rid=$(echo "$rid" | sed 's/\([rR]\)-*0*\([0-9][0-9]*\)/R-\2/g')
        tested_rids+=("$rid")
      done < <(grep -oE '\bR-?[0-9]+\b' "$file" 2>/dev/null)
    done < <(find "$dir" -type f \( -name '*.acceptance.spec.ts' -o -name '*.acceptance.spec.tsx' -o -name '*.acceptance.test.ts' -o -name '*.acceptance.test.tsx' -o -name '*.acceptance.e2e.ts' \) -print0 2>/dev/null)
  done

  # Deduplicate tested R-IDs
  if [ ${#tested_rids[@]} -gt 0 ]; then
    local deduped=()
    while IFS= read -r item; do
      deduped+=("$item")
    done < <(printf '%s\n' "${tested_rids[@]}" | sort -u)
    tested_rids=("${deduped[@]}")
  fi

  # Compute set difference: NON-NEG R-IDs without any acceptance test
  local missing_rids=()
  if [ ${#tested_rids[@]} -eq 0 ]; then
    missing_rids=("${non_neg_rids[@]}")
  else
    local rid tested found
    for rid in "${non_neg_rids[@]}"; do
      found=false
      for tested in "${tested_rids[@]}"; do
        if [ "$rid" = "$tested" ]; then
          found=true
          break
        fi
      done
      if [ "$found" = "false" ]; then
        missing_rids+=("$rid")
      fi
    done
  fi

  if [ ${#missing_rids[@]} -gt 0 ]; then
    echo "GATE 2 FAILURE: NON-NEGOTIABLE requirements without acceptance tests: ${missing_rids[*]}" >&2
    return 1
  fi

  return 0
}

# ============================================================
# Main entry point
# ============================================================
G1_START=$SECONDS
gate_1_red "$PITCH_FILE" "$SCOPE_NUM" "$AFFECTED_DIRS" || exit 2
G1_TIME=$(( SECONDS - G1_START ))

G2_START=$SECONDS
gate_2_traceability "$PITCH_FILE" "$SCOPE_NUM" "$AFFECTED_DIRS" || exit 2
G2_TIME=$(( SECONDS - G2_START ))

echo "Pre-build gates passed. [G1:${G1_TIME}s G2:${G2_TIME}s]" >&2
exit 0
