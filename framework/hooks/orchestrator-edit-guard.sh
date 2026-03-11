#!/usr/bin/env bash
# BinaryOS Framework — PreToolUse guard: blocks the build orchestrator from editing source code files.
#
# Only allows edits to pitch files, build-state, plans, skills, ADRs, and CLAUDE.md.
# Sub-agents are NOT affected — this hook is defined in the build SKILL.md
# YAML header, so it fires only in the skill invoker's (orchestrator's) session.
#
# Receives tool input JSON on stdin. Checks file_path against an allowlist.
# Exit 0 = allow, exit 2 = block.
set -euo pipefail

INPUT=$(cat)

# Guard: jq is required for JSON parsing
if ! command -v jq >/dev/null 2>&1; then
  echo "ORCHESTRATOR GUARD: jq not found — cannot enforce boundary." >&2
  exit 2
fi

# Check active-pitch.txt at .binaryos/build-state/active-pitch.txt
BUILD_STATE_DIR="${CLAUDE_PROJECT_DIR:-.}/.binaryos/build-state"

# No active build -> allow everything (not in /build context)
[ ! -f "$BUILD_STATE_DIR/active-pitch.txt" ] && exit 0

# Extract the file_path from the tool input JSON
FILE_PATH=$(echo "$INPUT" | jq -r '.tool_input.file_path // empty' 2>/dev/null || echo "")
[ -z "$FILE_PATH" ] && exit 0

# Allowlist
case "$FILE_PATH" in
  *".binaryos/pitches/"*)    exit 0 ;;
  *".binaryos/build-state/"*) exit 0 ;;
  *".claude/plans/"*)         exit 0 ;;
  *".claude/skills/"*"/SKILL.md") exit 0 ;;
  *"docs/adr/"*)              exit 0 ;;
  *"CLAUDE.md")               exit 0 ;;
esac

# Block everything else during active build
echo "ORCHESTRATOR EDIT BLOCKED: You are the build orchestrator." >&2
echo "You may NOT edit source code files directly. Delegate to a sub-agent." >&2
echo "File: $FILE_PATH" >&2
echo "Allowed targets: .binaryos/pitches/*, .binaryos/build-state/*, .claude/plans/*, .claude/skills/*/SKILL.md, docs/adr/*, CLAUDE.md" >&2
exit 2
