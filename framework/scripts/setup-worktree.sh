#!/usr/bin/env bash
# BinaryOS framework — create an isolated git worktree with env symlinks and pre-flight build.
# Part of the BinaryOS open-source build orchestration framework.
#
# Usage: setup-worktree.sh --slug <slug> --base <branch> [--prefix <fix|build>]
# Stdout (last line): absolute worktree path
# Exit 1: setup failed
#
# Steps:
#   1. Clean stale worktree/branch if exists
#   2. git worktree add .claude/worktrees/{slug} -b {prefix}/{slug} {base}
#   3. Symlink env files from .binaryos/config.json
#   4. Run install + build commands from config (defaults: pnpm install --frozen-lockfile && pnpm build)
#   5. Echo absolute worktree path

set -euo pipefail

SLUG=""
BASE=""
PREFIX="fix"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --slug)  SLUG="$2"; shift 2 ;;
    --base)  BASE="$2"; shift 2 ;;
    --prefix) PREFIX="$2"; shift 2 ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

if [ -z "$SLUG" ] || [ -z "$BASE" ]; then
  echo "Usage: setup-worktree.sh --slug <slug> --base <branch> [--prefix <fix|build>]" >&2
  exit 1
fi

WORKTREE_REL=".claude/worktrees/$SLUG"
BRANCH_NAME="$PREFIX/$SLUG"

# Read commands from config
BINARYOS_CONFIG=".binaryos/config.json"
INSTALL_CMD="pnpm install --frozen-lockfile"
BUILD_CMD="pnpm build"
if [ -f "$BINARYOS_CONFIG" ] && command -v jq >/dev/null 2>&1; then
  cfg_install=$(jq -r '.commands.install // empty' "$BINARYOS_CONFIG")
  cfg_build=$(jq -r '.commands.build // empty' "$BINARYOS_CONFIG")
  [ -n "$cfg_install" ] && INSTALL_CMD="$cfg_install"
  [ -n "$cfg_build" ] && BUILD_CMD="$cfg_build"
fi

# 1. Clean stale worktree from interrupted session
if [ -d "$WORKTREE_REL" ]; then
  echo "Cleaning stale worktree: $WORKTREE_REL" >&2
  git worktree remove --force "$WORKTREE_REL" 2>/dev/null || rm -rf "$WORKTREE_REL"
fi
git branch -D "$BRANCH_NAME" 2>/dev/null || true

# 2. Create worktree
git worktree add "$WORKTREE_REL" -b "$BRANCH_NAME" "$BASE"

# 3. Symlink env files (reads apps[].path + env_files from config.json)
if [ -f "$BINARYOS_CONFIG" ]; then
  while IFS= read -r env_file; do
    [ -z "$env_file" ] && continue
    [ -f "$env_file" ] && ln -sf "$(pwd)/$env_file" "$WORKTREE_REL/$env_file"
  done < <(jq -r '.apps[] | .path as $p | .env_files[] | "\($p)/\(.)"' "$BINARYOS_CONFIG")
fi

# 4. Install and pre-flight build
(cd "$WORKTREE_REL" && eval "$INSTALL_CMD" && eval "$BUILD_CMD") >&2

# 5. Output absolute path (last line of stdout -- callers capture this)
WORKTREE_ABS="$(cd "$WORKTREE_REL" && pwd)"
echo "$WORKTREE_ABS"
