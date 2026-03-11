#!/usr/bin/env bash
# BinaryOS framework — build status: formatted view of progress.json state.
# Part of the BinaryOS open-source build orchestration framework.
#
# Reads existing build-state artifacts — no side effects, no state changes.
#
# Usage: bash .binaryos/scripts/status.sh <pitch-name>

set -euo pipefail

PITCH_NAME="${1:?Usage: status.sh <pitch-name>}"
PITCH_NAME="${PITCH_NAME%.md}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
PROGRESS_FILE="$REPO_ROOT/.binaryos/build-state/$PITCH_NAME/progress.json"

if [ ! -f "$PROGRESS_FILE" ]; then
  echo "No build state found for pitch: $PITCH_NAME" >&2
  exit 1
fi

if ! jq . "$PROGRESS_FILE" >/dev/null 2>&1; then
  echo "ERROR: progress.json is corrupt" >&2
  exit 1
fi

NOW_EPOCH=$(date +%s)

# Portable ISO-8601 -> epoch conversion (GNU date on Linux, BSD date on macOS)
iso_to_epoch() {
  date -d "$1" +%s 2>/dev/null || date -j -f "%Y-%m-%dT%H:%M:%SZ" "$1" +%s 2>/dev/null || echo 0
}

echo "=== BinaryOS Build Status ==="
echo ""

# Pitch info
PITCH=$(jq -r '.pitch' "$PROGRESS_FILE")
CREATED=$(jq -r '.created // "unknown"' "$PROGRESS_FILE")
echo "Pitch:   $PITCH"
echo "Created: $CREATED"

# Wave info
WAVE_COUNT=$(jq '.waves.groups | length' "$PROGRESS_FILE")
ACTIVE_WAVE=""
ACTIVE_WAVE_STATUS=""
for i in $(seq 0 $((WAVE_COUNT - 1))); do
  ws=$(jq -r ".waves.wave_status[$i] // \"Pending\"" "$PROGRESS_FILE")
  if [ "$ws" != "Done" ]; then
    ACTIVE_WAVE=$((i + 1))
    ACTIVE_WAVE_STATUS="$ws"
    break
  fi
done
if [ -z "$ACTIVE_WAVE" ]; then
  echo "Status:  Complete (all $WAVE_COUNT waves done)"
else
  echo "Status:  InProgress (wave $ACTIVE_WAVE/$WAVE_COUNT — $ACTIVE_WAVE_STATUS)"
fi
echo ""

# Per-scope status
echo "Scopes:"
SCOPE_COUNT=$(jq '.scopes | length' "$PROGRESS_FILE")
for i in $(seq 0 $((SCOPE_COUNT - 1))); do
  NAME=$(jq -r ".scopes[$i].name" "$PROGRESS_FILE")
  STATUS=$(jq -r ".scopes[$i].status" "$PROGRESS_FILE")
  STARTED=$(jq -r ".scopes[$i].started_at // empty" "$PROGRESS_FILE")
  DURATION=$(jq -r ".scopes[$i].duration_s // empty" "$PROGRESS_FILE")

  if [ -n "$DURATION" ] && [ "$DURATION" != "null" ]; then
    MINS=$((DURATION / 60))
    printf "  %s: %-12s (%d min)\n" "$NAME" "$STATUS" "$MINS"
  elif [ -n "$STARTED" ] && [ "$STARTED" != "null" ] && [ "$STATUS" = "InProgress" ]; then
    START_EPOCH=$(iso_to_epoch "$STARTED")
    if [ "$START_EPOCH" -gt 0 ]; then
      ELAPSED=$(( (NOW_EPOCH - START_EPOCH) / 60 ))
      printf "  %s: %-12s (%d min elapsed)\n" "$NAME" "$STATUS" "$ELAPSED"
    else
      printf "  %s: %s\n" "$NAME" "$STATUS"
    fi
  else
    printf "  %s: %s\n" "$NAME" "$STATUS"
  fi

  # Show handoff context if scope failed
  HANDOFF="$REPO_ROOT/.binaryos/build-state/$PITCH_NAME/scope-${NAME}/handoff.json"
  if [ "$STATUS" = "Failed" ] && [ -f "$HANDOFF" ]; then
    REASON=$(jq -r '.reason' "$HANDOFF" 2>/dev/null || echo "unknown")
    printf "     -> %s\n" "$REASON"
  fi
done
echo ""

# Wave details
echo "Waves:"
for i in $(seq 0 $((WAVE_COUNT - 1))); do
  WS=$(jq -r ".waves.wave_status[$i] // \"Pending\"" "$PROGRESS_FILE")
  WAVE_SCOPES=$(jq -r ".waves.groups[$i] | join(\", \")" "$PROGRESS_FILE")
  E2E=$(jq -r ".waves.e2e_attempts[$i] // 0" "$PROGRESS_FILE")
  if [ "$E2E" -gt 0 ]; then
    printf "  Wave %d: %-12s [%s] (E2E attempts: %d)\n" $((i + 1)) "$WS" "$WAVE_SCOPES" "$E2E"
  else
    printf "  Wave %d: %-12s [%s]\n" $((i + 1)) "$WS" "$WAVE_SCOPES"
  fi
done

# Port info (check active port slots)
PORT_DIR="$REPO_ROOT/.binaryos/build-state/port-slots"
if [ -d "$PORT_DIR" ]; then
  for slot in "$PORT_DIR"/*/; do
    [ -d "$slot" ] || continue
    OWNER=$(cat "${slot}owner" 2>/dev/null || echo "unknown")
    if [ "$OWNER" = "$PITCH_NAME" ]; then
      PORT=$(basename "$slot")
      echo ""
      echo "Port: $PORT (active)"
      break
    fi
  done
fi
