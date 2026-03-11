#!/usr/bin/env bash
# BinaryOS Framework — Shared pitch discovery for hook scripts.
# Sourced (not executed) by enforce-boundary, subagent-stop, orchestrator-edit-guard, pre-build-gate.
# Exports: CLAUDE_ROOT, PITCH_NAME, BUILD_STATE_DIR, WORKTREE_PATH, WORK_DIR, BUILD_SCOPE_NUM, TASK_STATE_DIR

# --- Main repo root resolution (git-guaranteed) ---
# git rev-parse --git-common-dir returns ".git" in main repo,
# or "/absolute/path/to/main-repo/.git" in any worktree.
_ROOT="${CLAUDE_PROJECT_DIR:-.}"
_GIT_COMMON=$(git -C "$_ROOT" rev-parse --git-common-dir 2>/dev/null || echo "")

if [ -z "$_GIT_COMMON" ]; then
  CLAUDE_ROOT="$_ROOT"
elif [ "$_GIT_COMMON" = ".git" ]; then
  CLAUDE_ROOT="$_ROOT"
else
  CLAUDE_ROOT=$(dirname "$_GIT_COMMON")
fi

# --- Pitch discovery: env var > branch name > active-pitch.txt fallback ---
# Priority order fixes race condition under parallel pitches (v3.0 Change).
_CURRENT_BRANCH=$(git -C "$CLAUDE_ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")
PITCH_NAME=""
WORKTREE_PATH=""

# 1. Highest priority: BUILD_PITCH_NAME env var (set by auto-build.sh)
if [ -n "${BUILD_PITCH_NAME:-}" ]; then
  PITCH_NAME="$BUILD_PITCH_NAME"
# 2. Branch name: build/{name}
elif [ -n "$_CURRENT_BRANCH" ] && case "$_CURRENT_BRANCH" in build/*) true;; *) false;; esac; then
  PITCH_NAME="${_CURRENT_BRANCH#build/}"
  # Strip scope suffix if present (worktree scope branches)
  case "$PITCH_NAME" in
    */scope-*) PITCH_NAME="${PITCH_NAME%/scope-*}" ;;
  esac
# 3. Fallback: active-pitch.txt — only when branch is unresolvable (detached HEAD
#    in a worktree). On known branches (develop, main, feature/*) PITCH_NAME stays
#    empty so boundary enforcement is skipped outside build sessions.
elif { [ -z "$_CURRENT_BRANCH" ] || [ "$_CURRENT_BRANCH" = "HEAD" ]; } && [ -f "${CLAUDE_ROOT}/.binaryos/build-state/active-pitch.txt" ]; then
  PITCH_NAME=$(cat "${CLAUDE_ROOT}/.binaryos/build-state/active-pitch.txt" 2>/dev/null || echo "")
fi

if [ -n "$PITCH_NAME" ]; then
  BUILD_STATE_DIR="${CLAUDE_ROOT}/.binaryos/build-state/${PITCH_NAME}"

  # --- Scope number resolution ---
  # Resolved BEFORE WORKTREE_PATH so the file-based fallback (.current-scope-num)
  # is available for the scope-{N}/worktree-path.txt lookup below.
  # BUILD_SCOPE_NUM env var (set by auto-build.sh) takes priority; otherwise
  # read from .current-scope-num written by the scope-builder agent.
  BUILD_SCOPE_NUM="${BUILD_SCOPE_NUM:-}"
  if [ -z "$BUILD_SCOPE_NUM" ]; then
    _scope_marker="${BUILD_STATE_DIR}/.current-scope-num"
    if [ -f "$_scope_marker" ]; then
      BUILD_SCOPE_NUM=$(cat "$_scope_marker" 2>/dev/null || echo "")
    fi
  fi

  if [ -n "${BUILD_SCOPE_NUM:-}" ] && [ -f "${BUILD_STATE_DIR}/scope-${BUILD_SCOPE_NUM}/worktree-path.txt" ]; then
    WORKTREE_PATH=$(cat "${BUILD_STATE_DIR}/scope-${BUILD_SCOPE_NUM}/worktree-path.txt" 2>/dev/null || echo "")
  elif [ -f "${BUILD_STATE_DIR}/worktree-path.txt" ]; then
    WORKTREE_PATH=$(cat "${BUILD_STATE_DIR}/worktree-path.txt" 2>/dev/null || echo "")
  fi
else
  BUILD_STATE_DIR="${CLAUDE_ROOT}/.binaryos/build-state"
  BUILD_SCOPE_NUM="${BUILD_SCOPE_NUM:-}"
fi

# --- Work directory: where git and pnpm commands should execute ---
if [ -n "$WORKTREE_PATH" ] && [ -d "$WORKTREE_PATH" ]; then
  WORK_DIR="$WORKTREE_PATH"
else
  WORK_DIR="$CLAUDE_ROOT"
fi

# --- Task state directory: per-scope subdirectory when available (parallel waves),
# fallback to pitch-level BUILD_STATE_DIR (sequential builds).
# All task-{N}-spec.md and task-{N}-report.json files live here.
if [ -n "${BUILD_SCOPE_NUM:-}" ] && [ -d "${BUILD_STATE_DIR}/scope-${BUILD_SCOPE_NUM}" ]; then
  TASK_STATE_DIR="${BUILD_STATE_DIR}/scope-${BUILD_SCOPE_NUM}"
else
  TASK_STATE_DIR="${BUILD_STATE_DIR}"
fi
