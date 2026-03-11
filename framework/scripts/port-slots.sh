#!/usr/bin/env bash
# BinaryOS framework — POSIX-atomic port slot claiming for build isolation.
# Part of the BinaryOS open-source build orchestration framework.
#
# Shared by auto-build.sh, run-final-tests.sh, and AI-driven skills.
#
# Port assignment is config-driven: reads apps[].port from .binaryos/config.json.
# Each app's port is offset by the claimed slot number. If no port config is found,
# outputs only PORT_SLOT and PORT_OFFSET for the caller to compute ports.
#
# Usage:
#   eval "$(bash port-slots.sh claim [owner] [caller-pid])"
#     -> sets: PORT_SLOT, PORT_OFFSET, and BUILD_PORT_{app_name} for each configured app
#   bash port-slots.sh release <slot-number>

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PORT_SLOT_DIR="${PORT_SLOT_DIR:-$SCRIPT_DIR/../build-state/port-slots}"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
BINARYOS_CONFIG="$REPO_ROOT/.binaryos/config.json"

# Read app port configuration from config.json
# Returns lines of "app_name base_port" pairs
_read_app_ports() {
  if [ -f "$BINARYOS_CONFIG" ] && command -v jq >/dev/null 2>&1; then
    jq -r '.apps[] | select(.port != null) | "\(.name) \(.port)"' "$BINARYOS_CONFIG" 2>/dev/null
  fi
}

# Output port variables for the claimed slot offset
_emit_port_vars() {
  local offset="$1"
  echo "PORT_SLOT=$slot"
  echo "PORT_OFFSET=$offset"
  # Emit per-app port variables: BUILD_PORT_{APP_NAME}
  # App name is uppercased with hyphens replaced by underscores
  _read_app_ports | while IFS=' ' read -r app_name base_port; do
    [ -z "$app_name" ] && continue
    var_name=$(echo "$app_name" | tr '[:lower:]-' '[:upper:]_')
    echo "BUILD_PORT_${var_name}=$((base_port + offset))"
  done
}

case "${1:-}" in
  claim)
    owner="${2:-unknown}"
    caller_pid="${3:-$$}"
    mkdir -p "$PORT_SLOT_DIR"
    for slot in $(seq 3101 3199); do
      if mkdir "$PORT_SLOT_DIR/$slot" 2>/dev/null; then
        echo "$owner" > "$PORT_SLOT_DIR/$slot/owner"
        echo "$caller_pid" > "$PORT_SLOT_DIR/$slot/pid"
        offset=$((slot - 3100))
        _emit_port_vars "$offset"
        exit 0
      fi
      # Stale detection: reclaim if owning process is dead
      owner_pid=$(cat "$PORT_SLOT_DIR/$slot/pid" 2>/dev/null || echo "")
      if [ -n "$owner_pid" ] && ! kill -0 "$owner_pid" 2>/dev/null; then
        rm -rf "$PORT_SLOT_DIR/$slot"
        if mkdir "$PORT_SLOT_DIR/$slot" 2>/dev/null; then
          echo "$owner" > "$PORT_SLOT_DIR/$slot/owner"
          echo "$caller_pid" > "$PORT_SLOT_DIR/$slot/pid"
          offset=$((slot - 3100))
          _emit_port_vars "$offset"
          exit 0
        fi
      fi
    done
    echo "FATAL: All port slots taken (3101-3199)." >&2
    exit 1
    ;;
  release)
    slot="${2:?release requires a slot number}"
    if [ -d "$PORT_SLOT_DIR/$slot" ]; then
      rm -rf "$PORT_SLOT_DIR/$slot"
    fi
    ;;
  *)
    echo "Usage: port-slots.sh {claim [owner] [caller-pid]|release <slot>}" >&2
    exit 1
    ;;
esac
