#!/usr/bin/env bash
# BinaryOS Framework — SubagentStop hook: Quality gate runner.
# Trigger: SubagentStop (skill-scoped, matcher: backend|frontend|test-architect)
# Input: JSON on stdin with stop_hook_active, agent_type
# Exit 2 blocks agent completion (agent must fix and retry). Exit 0 allows.
#
# Gate 3/4 commands are configurable via .binaryos/config.json:
#   commands.verify       (default: "pnpm verify:compile")
#   commands.lint         (default: "pnpm lint")
#   commands.format_check (default: "pnpm format:check")

set -euo pipefail

# Shared pitch discovery: resolves CLAUDE_ROOT, PITCH_NAME, BUILD_STATE_DIR,
# WORKTREE_PATH, WORK_DIR via git plumbing.
source "$(dirname "$0")/_resolve-pitch.sh"
BOUNDARY_FILE="$BUILD_STATE_DIR/boundary.txt"
START_SHA_FILE="$BUILD_STATE_DIR/task-start-sha.txt"
# MAX_TASK_FILES is exported by auto-build.sh after reading quality.max_task_files from config.json
MAX_FILES="${MAX_TASK_FILES:-30}"

# Read hook input from stdin (Claude Code hook contract)
INPUT=$(cat)

# Skip all gates if not in a /build session (no boundary file = no build context).
if [ ! -f "$BOUNDARY_FILE" ]; then
  exit 0
fi

# Parse stdin JSON for stop_hook_active and agent_type.
STOP_HOOK_ACTIVE="false"
AGENT_TYPE=""
if command -v jq >/dev/null 2>&1; then
  STOP_HOOK_ACTIVE=$(echo "$INPUT" | jq -r '.stop_hook_active // false' 2>/dev/null || echo "false")
  AGENT_TYPE=$(echo "$INPUT" | jq -r '.agent_type // empty' 2>/dev/null || echo "")
else
  # jq-free fallback to prevent infinite retry loops
  if echo "$INPUT" | grep -q '"stop_hook_active"[[:space:]]*:[[:space:]]*true'; then
    STOP_HOOK_ACTIVE="true"
  fi
  AGENT_TYPE=$(echo "$INPUT" | grep -o '"agent_type"[[:space:]]*:[[:space:]]*"[^"]*"' | sed 's/.*"agent_type"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/' || echo "")
fi

# Retry-loop safeguard: stop_hook_active=true means agent already failed once.
# Gates 3 (compilation) and 5 (boundary) still run — they are non-negotiable.
# All other gates are bypassed; orchestrator's BLOCKED handling takes over.
STOP_HOOK_BYPASS=false
if [ "$STOP_HOOK_ACTIVE" = "true" ]; then
  echo "WARNING: SubagentStop fired with stop_hook_active=true (retry after previous gate failure)." >&2
  echo "Bypassing advisory gates — Gates 3 and 5 still enforced." >&2
  STOP_HOOK_BYPASS=true
fi

cd "$WORK_DIR"

# --- Configurable commands: read from .binaryos/config.json if available ---
BINARYOS_CONFIG="$CLAUDE_ROOT/.binaryos/config.json"
VERIFY_CMD="pnpm verify:compile"
LINT_CMD="pnpm lint"
FORMAT_CHECK_CMD="pnpm format:check"
if [ -f "$BINARYOS_CONFIG" ] && command -v jq >/dev/null 2>&1; then
  VERIFY_CMD=$(jq -r '.commands.verify // "pnpm verify:compile"' "$BINARYOS_CONFIG")
  LINT_CMD=$(jq -r '.commands.lint // "pnpm lint"' "$BINARYOS_CONFIG")
  FORMAT_CHECK_CMD=$(jq -r '.commands.format_check // "pnpm format:check"' "$BINARYOS_CONFIG")
fi

# Gate timing instrumentation (SECONDS is Bash 3.2+ built-in, integer-only)
GATE_TIMINGS=""
TOTAL_START=$SECONDS

# Determine if code actually changed
START_SHA=""
CURRENT_SHA=$(git rev-parse HEAD)
if [ -f "$START_SHA_FILE" ]; then
  START_SHA=$(cat "$START_SHA_FILE")
fi

# No code changes (read-only agents) — skip all gates
if [ -n "$START_SHA" ] && [ "$START_SHA" = "$CURRENT_SHA" ]; then
  exit 0
fi

# ============================================================
# Gate 3: Compilation
# ============================================================
G_START=$SECONDS
if ! $VERIFY_CMD --output-logs=errors-only >/dev/null 2>&1; then
  echo "GATE 3 FAILURE: $VERIFY_CMD did not pass. Fix build or type errors." >&2
  exit 2
fi
GATE_TIMINGS="${GATE_TIMINGS}G3:$(( SECONDS - G_START ))s "

# ============================================================
# Gate 4: Lint and Format
# ============================================================
G_START=$SECONDS
if [ "$STOP_HOOK_BYPASS" != "true" ]; then
  if ! $LINT_CMD --output-logs=errors-only >/dev/null 2>&1; then
    echo "GATE 4 FAILURE: $LINT_CMD did not pass. Fix ESLint violations." >&2
    exit 2
  fi
  if ! $FORMAT_CHECK_CMD >/dev/null 2>&1; then
    echo "GATE 4 FAILURE: $FORMAT_CHECK_CMD did not pass. Run formatter to fix." >&2
    exit 2
  fi
fi
GATE_TIMINGS="${GATE_TIMINGS}G4:$(( SECONDS - G_START ))s "

# Gates 5-12 require start SHA and actual code changes
if [ -n "$START_SHA" ] && [ "$START_SHA" != "$CURRENT_SHA" ]; then

  # ============================================================
  # Gate 5: Boundary compliance
  # ============================================================
  G_START=$SECONDS
  VIOLATIONS=""
  RO_VIOLATIONS=""
  while IFS= read -r changed_file; do
    ALLOWED=false
    RO_VIOLATION=false
    while IFS= read -r prefix; do
      [ -z "$prefix" ] && continue
      case "$prefix" in \#*) continue;; esac
      case "$prefix" in
        ro:*)
          tool_path="${prefix#ro:}"
          case "$changed_file" in "$tool_path"*) RO_VIOLATION=true; ALLOWED=true; break;; esac
          ;;
        *)
          case "$changed_file" in "$prefix"*) ALLOWED=true; break;; esac
          ;;
      esac
    done < "$BOUNDARY_FILE"
    if [ "$RO_VIOLATION" = "true" ]; then
      echo "Gate 5 FAIL: Read-only boundary violation — '$changed_file' is marked ro: in boundary.txt" >&2
      echo "  Boundary file: $BUILD_STATE_DIR/boundary.txt" >&2
      RO_VIOLATIONS="${RO_VIOLATIONS}  - ${changed_file}
"
    elif [ "$ALLOWED" = "false" ]; then
      VIOLATIONS="${VIOLATIONS}  - ${changed_file}
"
    fi
  done < <(git diff --name-only "$START_SHA..HEAD" 2>/dev/null)

  # Check untracked files too
  while IFS= read -r untracked_line; do
    [ -z "$untracked_line" ] && continue
    untracked_file="${untracked_line#\?\? }"
    ALLOWED=false
    while IFS= read -r prefix; do
      [ -z "$prefix" ] && continue
      case "$prefix" in \#*) continue;; esac
      case "$prefix" in ro:*) continue;; esac
      case "$untracked_file" in "$prefix"*) ALLOWED=true; break;; esac
    done < "$BOUNDARY_FILE"
    if [ "$ALLOWED" = "false" ]; then
      VIOLATIONS="${VIOLATIONS}  - ${untracked_file} (untracked)
"
    fi
  done < <(git status --porcelain 2>/dev/null | grep '^??')

  if [ -n "$RO_VIOLATIONS" ]; then
    echo "GATE 5 FAILURE: Read-only boundary violations (ro: prefix in boundary.txt):" >&2
    printf '%s' "$RO_VIOLATIONS" >&2
    exit 2
  fi
  if [ -n "$VIOLATIONS" ]; then
    echo "GATE 5: Auto-reverting out-of-boundary files (likely formatter side-effects):" >&2
    printf '%s' "$VIOLATIONS" >&2
    while IFS= read -r vfile; do
      vfile=$(echo "$vfile" | sed 's/^  - //' | sed 's/ (untracked)$//')
      [ -z "$vfile" ] && continue
      if git ls-tree -r "$START_SHA" --name-only 2>/dev/null | grep -qxF "$vfile"; then
        git checkout "$START_SHA" -- "$vfile" 2>/dev/null || true
      else
        # Untracked files aren't in the index — rm removes from filesystem, no staging needed
        rm -f "$vfile" 2>/dev/null || true
      fi
    done <<REVERT_EOF
$VIOLATIONS
REVERT_EOF
    if ! git diff --cached --quiet 2>/dev/null; then
      git commit -m "chore: revert formatter changes outside scope boundary" >/dev/null 2>&1
      echo "GATE 5: Reverted via new commit. Continuing." >&2
    fi
  fi
  GATE_TIMINGS="${GATE_TIMINGS}G5:$(( SECONDS - G_START ))s "

  # ============================================================
  # Gate 6: File count
  # ============================================================
  G_START=$SECONDS
  if [ "$STOP_HOOK_BYPASS" != "true" ]; then
    FILE_COUNT=$(git diff --name-only "$START_SHA..HEAD" 2>/dev/null | wc -l | tr -d ' ')
    if [ "$FILE_COUNT" -gt "$MAX_FILES" ]; then
      echo "GATE 6 FAILURE: $FILE_COUNT files changed (max: $MAX_FILES). Scope creep detected." >&2
      exit 2
    fi
  fi
  GATE_TIMINGS="${GATE_TIMINGS}G6:$(( SECONDS - G_START ))s "

  # ============================================================
  # Gate 7: Dependency detection (WARNING ONLY — never exit 2)
  # ============================================================
  G_START=$SECONDS
  if [ "$STOP_HOOK_BYPASS" != "true" ]; then
    if git diff "$START_SHA..HEAD" -- '**/package.json' 2>/dev/null | grep -q '"dependencies"'; then
      echo "WARNING: Gate 7: package.json dependencies were modified. Orchestrator will review." >&2
    fi
  fi
  GATE_TIMINGS="${GATE_TIMINGS}G7:$(( SECONDS - G_START ))s "

  # ============================================================
  # Gate 8: Acceptance immutability
  # Exception: files explicitly listed in boundary.txt (non-ro: entries) are
  # orchestrator-sanctioned for this build and bypass the immutability check.
  # This mirrors Gate 5's boundary logic — boundary.txt is the authoritative
  # declaration of what is in scope.
  # ============================================================
  G_START=$SECONDS
  if [ "$STOP_HOOK_BYPASS" != "true" ]; then
    ACCEPTANCE_CHANGES=$(git diff --name-only "$START_SHA..HEAD" | \
      grep -E '\.(acceptance|visual)\.(spec|test|e2e)\.(ts|tsx|js)$' || true)
    ALL_VIOLATIONS=""
    if [ -n "$ACCEPTANCE_CHANGES" ]; then
      while IFS= read -r changed_file; do
        [ -z "$changed_file" ] && continue
        BOUNDARY_ALLOWED=false
        if [ -f "$BOUNDARY_FILE" ]; then
          while IFS= read -r prefix; do
            [ -z "$prefix" ] && continue
            case "$prefix" in \#*) continue;; esac
            # ro: entries are read-only — they do not grant write permission
            case "$prefix" in ro:*) continue;; esac
            case "$changed_file" in "$prefix"*) BOUNDARY_ALLOWED=true; break;; esac
          done < "$BOUNDARY_FILE"
        fi
        if [ "$BOUNDARY_ALLOWED" = "false" ]; then
          ALL_VIOLATIONS="${ALL_VIOLATIONS}${changed_file}
"
        fi
      done <<EOF
$ACCEPTANCE_CHANGES
EOF
    fi
    ALL_VIOLATIONS=$(printf '%s' "$ALL_VIOLATIONS" | LC_ALL=C sort -u | sed '/^$/d')
    if [ -n "$ALL_VIOLATIONS" ]; then
      echo "GATE 8 FAILURE: Builder modified or created acceptance/visual test files:" >&2
      echo "$ALL_VIOLATIONS" >&2
      exit 2
    fi
  fi
  GATE_TIMINGS="${GATE_TIMINGS}G8:$(( SECONDS - G_START ))s "

  # ============================================================
  # Gate 9: Infrastructure immutability
  # ============================================================
  G_START=$SECONDS
  if [ "$STOP_HOOK_BYPASS" != "true" ]; then
    TEST_INFRA_FILE="$BUILD_STATE_DIR/test-infrastructure.txt"
    if [ -f "$TEST_INFRA_FILE" ]; then
      while IFS= read -r infra_file; do
        [ -z "$infra_file" ] && continue
        if git diff --name-only "$START_SHA..HEAD" | grep -qF "$infra_file"; then
          echo "GATE 9 FAILURE: Builder modified test infrastructure file: $infra_file" >&2
          exit 2
        fi
      done < "$TEST_INFRA_FILE"
    fi
  fi
  GATE_TIMINGS="${GATE_TIMINGS}G9:$(( SECONDS - G_START ))s "

  # ============================================================
  # Gate 10: Pitch integrity (scope section SHA check)
  # ============================================================
  G_START=$SECONDS
  SCOPE_CONTEXT_FILE="$BUILD_STATE_DIR/scope-context.json"
  if [ -f "$SCOPE_CONTEXT_FILE" ] && command -v jq >/dev/null 2>&1; then
    SCOPE_SHA=$(jq -r '.scope_section_sha' "$SCOPE_CONTEXT_FILE" 2>/dev/null || echo "")
    SCOPE_NUM=$(jq -r '.scope_number' "$SCOPE_CONTEXT_FILE" 2>/dev/null || echo "")
    PITCH_FILE_RAW=$(jq -r '.pitch_file_path' "$SCOPE_CONTEXT_FILE" 2>/dev/null || echo "")

    if [ -n "$SCOPE_SHA" ] && [ -n "$SCOPE_NUM" ] && [ -n "$PITCH_FILE_RAW" ]; then
      # Resolve pitch file from CLAUDE_ROOT (the main repo root), not WORK_DIR.
      # In a scope worktree, .binaryos/pitches/ does not exist — only the main repo has it.
      PITCH_FILE="$CLAUDE_ROOT/.binaryos/pitches/$PITCH_NAME.md"
      # Fallback: if pitch_file_path from scope-context.json names a different file, use it
      # but still anchor to CLAUDE_ROOT rather than WORK_DIR.
      case "$PITCH_FILE_RAW" in
        "$CLAUDE_ROOT/"*)
          PITCH_FILE="$PITCH_FILE_RAW"
          ;;
        /*)
          # Absolute path not under CLAUDE_ROOT — use as-is (unusual but respect it)
          PITCH_FILE="$PITCH_FILE_RAW"
          ;;
        *)
          # Relative path: anchor to CLAUDE_ROOT, not WORK_DIR
          PITCH_FILE="$CLAUDE_ROOT/$PITCH_FILE_RAW"
          ;;
      esac

      if [ -f "$PITCH_FILE" ]; then
        # Resolve hash command: prefer shasum, fall back to sha256sum
        if command -v shasum >/dev/null 2>&1; then
          HASH_CMD="shasum -a 256"
        elif command -v sha256sum >/dev/null 2>&1; then
          HASH_CMD="sha256sum"
        else
          echo "ERROR: neither shasum nor sha256sum found" >&2
          exit 2
        fi

        # BWK awk compatible scope extraction
        CURRENT_SCOPE_SHA=$(awk "
          /^### Scope ${SCOPE_NUM}:/ { found=1; print; next }
          found && /^### Scope [0-9]/ { exit }
          found { print }
        " "$PITCH_FILE" | $HASH_CMD | cut -d' ' -f1)

        if [ "$CURRENT_SCOPE_SHA" != "$SCOPE_SHA" ]; then
          echo "GATE 10 FAILURE: Scope section in pitch file was modified during build." >&2
          echo "Expected SHA: $SCOPE_SHA" >&2
          echo "Current SHA:  $CURRENT_SCOPE_SHA" >&2
          exit 2
        fi
      fi
    fi
  fi
  GATE_TIMINGS="${GATE_TIMINGS}G10:$(( SECONDS - G_START ))s "

  # ============================================================
  # Gate 11: Worktree integrity (baseline-delta)
  # ============================================================
  G_START=$SECONDS
  if [ "$STOP_HOOK_BYPASS" != "true" ]; then
    if [ -n "$WORKTREE_PATH" ]; then
      CURRENT_DIRTY=$(git -C "$CLAUDE_ROOT" diff --name-only 2>/dev/null | grep -v '\.claude/' | grep -v '\.binaryos/' | LC_ALL=C sort)
      BASELINE_FILE="$BUILD_STATE_DIR/main-repo-baseline-dirty.txt"
      BASELINE_DIRTY=""
      if [ -f "$BASELINE_FILE" ]; then
        BASELINE_DIRTY=$(LC_ALL=C sort < "$BASELINE_FILE")
      fi
      # comm -23: lines in CURRENT_DIRTY but not in BASELINE_DIRTY
      NEW_DIRTY=$(comm -23 <(echo "$CURRENT_DIRTY") <(echo "$BASELINE_DIRTY"))
      if [ -n "$NEW_DIRTY" ]; then
        echo "GATE 11 FAILURE: New tracked source files modified in main directory during worktree build:" >&2
        echo "$NEW_DIRTY" >&2
        echo "Sub-agent may have written to main directory instead of worktree: $WORKTREE_PATH" >&2
        exit 2
      fi
    fi
  fi
  GATE_TIMINGS="${GATE_TIMINGS}G11:$(( SECONDS - G_START ))s "

  # ============================================================
  # Gate 12: Scope Governance (JSON report format)
  # ============================================================
  G_START=$SECONDS
  if [ "$STOP_HOOK_BYPASS" != "true" ]; then

  # jq is required for JSON report validation
  if ! command -v jq >/dev/null 2>&1; then
    echo "GATE 12 FAILURE: jq is required but not installed. Install: brew install jq (macOS) or apt-get install jq (Linux)." >&2
    exit 2
  fi

  # Use BUILD_STATE_DIR from _resolve-pitch.sh. Use TASK_STATE_DIR (per-scope when set).
  # Find the most recently modified report file — this is the one just written by the completing
  # sub-agent. Inferring TASK_NUMBER from spec-file count is unreliable because the orchestrator
  # pre-creates all spec files during Step 1 planning.
  TASK_NUMBER="${TASK_NUMBER:-}"
  if [ -z "$TASK_NUMBER" ]; then
    echo "WARNING: TASK_NUMBER not set — inferring from most recent report file (may race under concurrency)." >&2
    LATEST_REPORT=$(ls -t "$TASK_STATE_DIR"/task-*-report.json 2>/dev/null | head -1 || echo "")
    if [ -n "$LATEST_REPORT" ]; then
      TASK_NUMBER=$(basename "$LATEST_REPORT" | grep -oE '[0-9]+' | head -1)
    fi
  fi

  REPORT_FILE="$TASK_STATE_DIR/task-${TASK_NUMBER:-0}-report.json"
  SPEC_FILE="$TASK_STATE_DIR/task-${TASK_NUMBER:-0}-spec.md"

  if [ -f "$SPEC_FILE" ]; then
    # Report must exist if spec exists
    if [ ! -f "$REPORT_FILE" ]; then
      echo "GATE 12 FAILURE: Report file not found — sub-agent may have crashed before writing report." >&2
      echo "Expected: $REPORT_FILE" >&2
      exit 2
    fi

    # Validate JSON structure
    if ! jq empty "$REPORT_FILE" 2>/dev/null; then
      echo "GATE 12 FAILURE: $REPORT_FILE is not valid JSON. Sub-agent must write well-formed JSON." >&2
      exit 2
    fi

    # Validate required fields exist
    MISSING_FIELDS=$(jq -r '[
      (if has("requirements_addressed") then empty else "requirements_addressed" end),
      (if has("additional_behavior") then empty else "additional_behavior" end),
      (if has("files_changed") then empty else "files_changed" end),
      (if has("commit_sha") then empty else "commit_sha" end)
    ] | join(", ")' "$REPORT_FILE" 2>/dev/null)
    if [ -n "$MISSING_FIELDS" ]; then
      echo "GATE 12 FAILURE: Report missing required fields: $MISSING_FIELDS" >&2
      exit 2
    fi

    # Extract and normalize R-IDs from report
    REPORTED_RIDS=$(jq -r '.requirements_addressed[]' "$REPORT_FILE" 2>/dev/null | sed 's/\([rR]\)-*0*\([0-9][0-9]*\)/R-\2/g' | sort -u)

    # Extract assigned R-IDs from spec file
    ASSIGNED_RIDS=$(grep -oE '\bR-?[0-9]+\b' "$SPEC_FILE" 2>/dev/null | sed 's/\([rR]\)-*0*\([0-9][0-9]*\)/R-\2/g' | sort -u)

    # Check reported_rids subset of assigned_rids
    if [ -n "$REPORTED_RIDS" ] && [ -n "$ASSIGNED_RIDS" ]; then
      OVER_CLAIMED=$(comm -23 <(echo "$REPORTED_RIDS") <(echo "$ASSIGNED_RIDS"))
      if [ -n "$OVER_CLAIMED" ]; then
        echo "GATE 12 FAILURE: Over-claiming requirements not in task spec:" >&2
        echo "$OVER_CLAIMED" >&2
        exit 2
      fi
    elif [ -n "$REPORTED_RIDS" ] && [ -z "$ASSIGNED_RIDS" ]; then
      echo "GATE 12 FAILURE: Report claims R-IDs but spec has none assigned." >&2
      exit 2
    fi

    # Check additional_behavior = "none" (case-insensitive)
    ADDITIONAL=$(jq -r '.additional_behavior' "$REPORT_FILE" 2>/dev/null | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')
    if [ "$ADDITIONAL" != "none" ]; then
      echo "GATE 12 FAILURE: Scope creep — additional_behavior is '$ADDITIONAL', expected 'none'." >&2
      exit 2
    fi
  fi

  fi  # End of STOP_HOOK_BYPASS guard for Gate 12
  GATE_TIMINGS="${GATE_TIMINGS}G12:$(( SECONDS - G_START ))s "

fi  # End of gates requiring START_SHA

echo "All gates passed. [${GATE_TIMINGS}total:$(( SECONDS - TOTAL_START ))s]" >&2
exit 0
