#!/usr/bin/env bash
# BinaryOS framework — wave scheduler: compute wave groups from pitch scope dependencies.
# Part of the BinaryOS open-source build orchestration framework.
#
# Usage: bash compute-waves.sh <pitch-file> <progress-file>
#
# Outputs: JSON object to stdout:
#   { "groups": [[...], [...]], "wave_status": ["Pending", ...], "e2e_attempts": [0, ...] }
#
# Dependencies: jq, awk, grep, sort
# Bash 3.2 compatible (macOS default).

set -euo pipefail

PITCH_FILE="${1:?Usage: compute-waves.sh <pitch-file> <progress-file>}"
PROGRESS_FILE="${2:?Usage: compute-waves.sh <pitch-file> <progress-file>}"

if [ ! -f "$PITCH_FILE" ]; then
  echo "FATAL: Pitch file not found: $PITCH_FILE" >&2
  exit 1
fi
if [ ! -f "$PROGRESS_FILE" ]; then
  echo "FATAL: Progress file not found: $PROGRESS_FILE" >&2
  exit 1
fi

# Extract scope names from progress.json
all_scopes=$(jq -r '.scopes[].name' "$PROGRESS_FILE")

# Build edge list from three sources:
# 1. Explicit "Depends On" edges from pitch file
# 2. Type bridge edges (backend-led -> frontend-behavior-led/design-led)
# 3. File overlap edges (shared Includes path prefixes)
edges_file="$(mktemp "${TMPDIR:-/tmp}/compute-waves-edges.XXXXXX")"

# Source 1: Explicit Depends On edges
while IFS= read -r scope_name; do
  scope_section=$(awk "
    /^### Scope ${scope_name}:/ { found=1; print; next }
    found && /^### Scope [0-9]/ { exit }
    found { print }
  " "$PITCH_FILE")

  while IFS= read -r dep; do
    [ -z "$dep" ] && continue
    echo "${dep} ${scope_name}" >> "$edges_file"
  done < <(echo "$scope_section" | grep 'Depends On:' | grep -v 'None' | grep -oE '[0-9]+' || true)
done <<< "$all_scopes"

# Source 2: Type bridge edges
# Find backend-led scopes and connect them to subsequent frontend/design scopes
# that have no explicit dependency on any backend scope
backend_scopes=""
while IFS= read -r scope_name; do
  classification=$(awk "
    /^### Scope ${scope_name}:/ { found=1; next }
    found && /^### Scope [0-9]/ { exit }
    found && /Scope classification:/ { print; exit }
  " "$PITCH_FILE" | grep -oE '(backend-led|frontend-behavior-led|design-led)' || echo "")

  case "$classification" in
    backend-led) backend_scopes="$backend_scopes $scope_name" ;;
    frontend-behavior-led|design-led)
      # Check if this scope has explicit dependency on any backend scope
      has_backend_dep=false
      for bs in $backend_scopes; do
        if grep -q "^${bs} ${scope_name}$" "$edges_file" 2>/dev/null; then
          has_backend_dep=true
          break
        fi
      done
      if [ "$has_backend_dep" = "false" ] && [ -n "$backend_scopes" ]; then
        # Add edge from nearest preceding backend scope
        nearest_backend=$(echo "$backend_scopes" | tr ' ' '\n' | tail -1)
        if [ -n "$nearest_backend" ]; then
          echo "${nearest_backend} ${scope_name}" >> "$edges_file"
        fi
      fi
      ;;
  esac
done <<< "$all_scopes"

# Source 3: File overlap edges
# Scopes sharing Includes path prefixes, lower number -> higher number
scope_includes_file="$(mktemp "${TMPDIR:-/tmp}/compute-waves-includes.XXXXXX")"
while IFS= read -r scope_name; do
  includes=$(awk "
    /^### Scope ${scope_name}:/ { found=1; next }
    found && /^### Scope [0-9]/ { exit }
    found && /\*\*Includes:\*\*/ { inc=1; next }
    inc && /^\*\*/ { inc=0 }
    inc && /^- / { gsub(/^- /, \"\"); print }
  " "$PITCH_FILE" | sort -u)
  while IFS= read -r inc_path; do
    [ -z "$inc_path" ] && continue
    echo "$scope_name $inc_path" >> "$scope_includes_file"
  done <<< "$includes"
done <<< "$all_scopes"

# Compare each pair of scopes for path prefix overlap
while IFS= read -r scope_a; do
  while IFS= read -r scope_b; do
    [ "$scope_a" = "$scope_b" ] && continue
    # Only add edge from lower to higher numbered scope
    num_a=$(echo "$scope_a" | grep -oE '[0-9]+$' || echo "0")
    num_b=$(echo "$scope_b" | grep -oE '[0-9]+$' || echo "0")
    if [ "$num_a" -gt "$num_b" ]; then
      continue
    fi
    a_paths=$(grep "^${scope_a} " "$scope_includes_file" 2>/dev/null | cut -d' ' -f2-)
    b_paths=$(grep "^${scope_b} " "$scope_includes_file" 2>/dev/null | cut -d' ' -f2-)
    [ -z "$a_paths" ] && continue
    [ -z "$b_paths" ] && continue
    overlap=false
    while IFS= read -r a_path; do
      while IFS= read -r b_path; do
        # Check if either is a prefix of the other
        case "$a_path" in "$b_path"*) overlap=true;; esac
        case "$b_path" in "$a_path"*) overlap=true;; esac
        [ "$overlap" = "true" ] && break
      done <<< "$b_paths"
      [ "$overlap" = "true" ] && break
    done <<< "$a_paths"
    if [ "$overlap" = "true" ]; then
      echo "${scope_a} ${scope_b}" >> "$edges_file"
    fi
  done <<< "$all_scopes"
done <<< "$all_scopes"

# Deduplicate edges
sort -u "$edges_file" -o "$edges_file"

# Iterative wave extraction
remaining="$all_scopes"
wave_index=0
waves_json="[]"

while [ -n "$remaining" ]; do
  wave=""
  next_remaining=""

  while IFS= read -r scope; do
    [ -z "$scope" ] && continue
    blocked=false
    # Check if any dependency is still in remaining
    deps=$(grep " ${scope}$" "$edges_file" 2>/dev/null | cut -d' ' -f1 || true)
    while IFS= read -r dep; do
      [ -z "$dep" ] && continue
      if echo "$remaining" | grep -qxF "$dep"; then
        blocked=true
        break
      fi
    done <<< "$deps"
    if [ "$blocked" = "true" ]; then
      next_remaining="$next_remaining
$scope"
    else
      wave="$wave $scope"
    fi
  done <<< "$remaining"

  wave=$(echo "$wave" | tr -s ' ' | sed 's/^ //')
  if [ -z "$wave" ]; then
    echo "FATAL: Cycle in scope dependencies. Remaining: $remaining" >&2
    rm -f "$edges_file" "$scope_includes_file"
    exit 1
  fi

  # Build JSON array for this wave
  wave_json="["
  first=true
  for scope in $wave; do
    if [ "$first" = "true" ]; then
      wave_json="$wave_json\"$scope\""
      first=false
    else
      wave_json="$wave_json,\"$scope\""
    fi
  done
  wave_json="$wave_json]"
  waves_json=$(echo "$waves_json" | jq --argjson w "$wave_json" '. + [$w]')

  remaining=$(echo "$next_remaining" | sed '/^$/d')
  wave_index=$((wave_index + 1))
done

rm -f "$edges_file" "$scope_includes_file"

# Build wave_status and e2e_attempts arrays
wave_count=$(echo "$waves_json" | jq 'length')
wave_status_json="[]"
e2e_attempts_json="[]"
for i in $(seq 0 $((wave_count - 1))); do
  wave_status_json=$(echo "$wave_status_json" | jq '. + ["Pending"]')
  e2e_attempts_json=$(echo "$e2e_attempts_json" | jq '. + [0]')
done

# Output result to stdout
jq -n \
  --argjson groups "$waves_json" \
  --argjson wave_status "$wave_status_json" \
  --argjson e2e_attempts "$e2e_attempts_json" \
  '{
    computed: true,
    groups: $groups,
    current_wave: 0,
    wave_status: $wave_status,
    e2e_attempts: $e2e_attempts
  }'
