#!/usr/bin/env bash
# BinaryOS Framework — PreToolUse hook: Block file edits outside the declared task boundary.
# Reads JSON from stdin per Claude Code hook contract.
# Boundary allowlist: one path per line in $BUILD_STATE_DIR/boundary.txt.
# Exit 2 blocks the edit. Exit 0 allows it.
#
# GLOBAL hook (settings.json) — fires for all agents including sub-agents.
# Sub-agents spawned by /build do not inherit skill-scoped hooks, so boundary
# enforcement must be global to work in sub-agent contexts.

set -euo pipefail

# 1. Source _resolve-pitch.sh — resolves CLAUDE_ROOT, PITCH_NAME, BUILD_STATE_DIR,
#    WORKTREE_PATH, WORK_DIR via git plumbing (works in both main repo and worktrees).
source "$(dirname "$0")/_resolve-pitch.sh"
BOUNDARY_FILE="$BUILD_STATE_DIR/boundary.txt"

# Read hook input from stdin (Claude Code hook contract)
INPUT=$(cat)

# 2. If no boundary file exists, allow (not in a /build session)
if [ ! -f "$BOUNDARY_FILE" ]; then
  exit 0
fi

# 3. Requires jq for JSON parsing — fail CLOSED if missing during active build.
if ! command -v jq >/dev/null 2>&1; then
  echo "BOUNDARY ENFORCEMENT BLOCKED: jq is required but not found in PATH." >&2
  echo "Install jq or remove $BOUNDARY_FILE to disable boundary enforcement." >&2
  exit 2
fi

# 4. Extract file_path from tool input.
# Write and Edit have tool_input.file_path documented in the Claude Code hook schema.
# MultiEdit edits a single file with multiple hunks; its tool_input.file_path works
# identically to Edit in practice. The // empty fallback is a safe guard: if the field
# is ever absent, the edit is allowed (not blocked) to avoid false positives.
FILE_PATH=$(echo "$INPUT" | jq -r '.tool_input.file_path // empty' 2>/dev/null)
# 5. If file_path empty, allow
if [ -z "$FILE_PATH" ]; then
  exit 0
fi

# 6. Normalize path
if [ -n "$WORKTREE_PATH" ] && case "$FILE_PATH" in "$WORKTREE_PATH/"*) true;; *) false;; esac; then
  # 6a. File is in the worktree — strip worktree prefix for boundary matching
  FILE_PATH="${FILE_PATH#"$WORKTREE_PATH"/}"
elif [ -n "$WORKTREE_PATH" ] && case "$FILE_PATH" in "$CLAUDE_ROOT/"*) true;; *) false;; esac; then
  # 6b. File is in main repo during worktree build — orchestrator/user edit, allow
  exit 0
elif case "$FILE_PATH" in "$CLAUDE_ROOT/"*) true;; *) false;; esac; then
  # 6c. Legacy mode (no worktree) — strip repo root
  FILE_PATH="${FILE_PATH#"$CLAUDE_ROOT"/}"
else
  # 6d. File is outside both the worktree and the project root (e.g. ~/.claude/plans/).
  # Boundary enforcement only governs project files — external files are allowed.
  exit 0
fi

# 7. Block path traversal attempts
case "$FILE_PATH" in
  *".."*)
    echo "BOUNDARY VIOLATION: Path traversal detected in $FILE_PATH" >&2
    exit 2
    ;;
esac

# 8. Pass 1 — ro: entries: block writes to read-only paths
while IFS= read -r prefix; do
  [ -z "$prefix" ] && continue
  case "$prefix" in \#*) continue;; esac
  case "$prefix" in ro:*) ;; *) continue;; esac
  CLEAN="${prefix#ro:}"
  case "$FILE_PATH" in "$CLEAN"*)
    echo "BOUNDARY VIOLATION: $FILE_PATH is read-only (ro: prefix in boundary.txt)." >&2
    echo "This file was committed by the test-architect and is immutable during building." >&2
    exit 2
    ;;
  esac
done < "$BOUNDARY_FILE"

# 9. Pass 2 — regular entries: allow writes
while IFS= read -r prefix; do
  [ -z "$prefix" ] && continue
  case "$prefix" in \#*) continue;; esac
  case "$prefix" in ro:*) continue;; esac
  case "$FILE_PATH" in "$prefix"*)
    exit 0
    ;;
  esac
done < "$BOUNDARY_FILE"

# 10. No match in either pass — block
echo "BOUNDARY VIOLATION: $FILE_PATH is not in the declared boundary allowlist." >&2
echo "Allowed paths are listed in $BOUNDARY_FILE" >&2
echo "If this file is genuinely needed, ask the orchestrator to update the boundary." >&2
exit 2
