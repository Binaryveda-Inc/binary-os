#!/usr/bin/env bash
# BinaryOS Framework — StatusLine hook: writes context usage % to build state file.
# Receives full statusline JSON on stdin.
# Transitional: retained at 95% threshold until validated that no scope exceeds 60%.
# Chains to global statusline renderer for display.
set -euo pipefail
INPUT=$(cat)

# --- Job 1: Write context % to build state (transitional — 95% threshold) ---
BUILD_STATE_DIR="${CLAUDE_PROJECT_DIR:-.}/.binaryos/build-state"
PITCH_NAME="${BUILD_PITCH_NAME:-}"

# Fallback to active-pitch.txt if env var not set
if [ -z "$PITCH_NAME" ] && [ -f "$BUILD_STATE_DIR/active-pitch.txt" ]; then
  PITCH_NAME=$(cat "$BUILD_STATE_DIR/active-pitch.txt" 2>/dev/null || echo "")
fi

if [ -n "$PITCH_NAME" ]; then
  STATE_DIR="$BUILD_STATE_DIR/$PITCH_NAME"
  if [ -d "$STATE_DIR" ]; then
    if command -v jq >/dev/null 2>&1; then
      USED_PCT=$(echo "$INPUT" | jq -r '.context_window.used_percentage // 0' 2>/dev/null || echo "0")
    else
      USED_PCT=$(echo "$INPUT" | grep -o '"used_percentage"[[:space:]]*:[[:space:]]*[0-9.]*' | grep -o '[0-9.]*$' || echo "0")
    fi
    USED_PCT=$(echo "$USED_PCT" | awk '{printf "%d", $1 + 0.5}')
    echo "$USED_PCT" > "$STATE_DIR/context-usage-pct.txt"
  fi
fi

# --- Job 2: Chain to global statusline for display ---
if [ -x "$HOME/.claude/statusline-command.sh" ]; then
  echo "$INPUT" | bash "$HOME/.claude/statusline-command.sh"
fi
