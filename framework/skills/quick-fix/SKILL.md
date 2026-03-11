---
name: quick-fix
description: >-
  Fast-track small fixes (bugs, UI tweaks, config changes, minor refactors)
  with compressed discipline from Shape/Scope/Build — uses an isolated
  worktree, delegates implementation to focused builder agents.
disable-model-invocation: true
metadata:
  version: 2026-03-08
---

Ship a small fix with essential quality discipline, compressed into an orchestrator flow.

## Principles

- **You are the orchestrator.** Delegate implementation to focused agents. Stay thin. Read, assess, delegate, verify, ship — never code directly (except non-code fixes).
- **Discipline without ceremony.** Preserve the _why_ from Shape, the _where_ from Scope, and the _gates_ from Build. Drop everything else.
- **Honest escalation.** If the fix is bigger than it looks, say so. Quick-fix is not a shortcut for avoiding `/shape`.
- **Clean entry, clean exit.** Work in an isolated worktree (`fix/{slug}` branch). Destroy after ship. Main tree stays untouched.

## Execution

Execute Steps 0-3 in order.

## Step 0: Understand

1. Parse `$ARGUMENTS`. If empty or ambiguous, use `AskUserQuestion` to clarify.
2. If input references a specific file or line, start there. If vague, use Glob/Grep to locate the affected code.
3. Read the relevant source files. Understand the problem and its cause before proposing anything.

## Step 1: Assess

1. Explore the affected area via direct Glob/Grep/Read.
2. Scan `docs/adr/` for active ADRs that constrain the affected area. Note any that apply.
3. **Identify convention skills** that apply — by NAME only, do NOT load them yet:
   - Frontend UI → your frontend conventions skill
   - Charts → your chart conventions skill
   - Data tables → your data table conventions skill
   - Backend API → your backend conventions skill
   - Database queries → your database conventions skill
   - Monorepo config → your monorepo conventions skill
4. Identify relevant test files across all tiers. Glob for acceptance, contract, E2E, and visual tests near the changed area.
5. **Detect type bridge need:** Check if affected files include DTOs or controllers. Note for Step 2.
6. **Determine delegation mode:**
   - Source code fix (files in app source directories) → **DELEGATED** to builder agent(s)
   - Non-code fix (config, docs, infra, `package.json`) → **INLINE** (no agent overhead)
7. Present a brief assessment:
   - **What:** 1-2 sentence problem statement
   - **Where:** Files to change (paths + line numbers)
   - **Risk:** What could break
   - **Tests:** Which test tiers are relevant and runnable (see Tiered Test Strategy below)
   - **Approach:** How to fix
   - **Agent:** `frontend` / `backend` / both (sequential, backend first) / inline
8. **Escalation check:** If the fix touches **>6 files** or spans **>2 modules**, warn the user and suggest `/shape`. Proceed only on explicit override.
9. If clear from input, present the assessment and proceed. If ambiguous, one `AskUserQuestion`.

## Step 2: Fix

### 2.1 Create worktree

Use the shared setup script (slug derived from `$ARGUMENTS`, kebab-case, max 40 chars):

```bash
WORKTREE=$(bash .binaryos/scripts/setup-worktree.sh --slug {slug} --base develop --prefix fix)
```

If the pre-flight build fails, abort — "develop branch is broken, fix before building."

### 2.2 Implementation

**DELEGATED path** (source code in app directories):

Spawn the appropriate builder agent (`subagent_type: "frontend"` or `"backend"`, `mode: "acceptEdits"`).

Agent prompt (adapt per fix — keep under ~25 lines):

```
## Fix Task

**Problem:** {1-2 sentence problem statement from assessment}
**Approach:** {approach from assessment}
**Files:** {file paths + line numbers}
**Worktree:** {absolute worktree path}

## Instructions

1. cd into the worktree path before any work.
2. Read the affected files listed above.
3. Implement the fix. Follow the preloaded convention skills.
4. Run static checks (read commands.verify and commands.format_check from .binaryos/config.json).
5. If verify fails, fix and re-run (max 2 retries).
6. Commit with conventional format: fix:|chore:|refactor:|style:|docs:
7. Report: FILES_CHANGED={paths} COMMIT_SHA={sha}

## Constraints

- Only modify the listed files (and closely related files like barrel exports).
- No new architectural patterns — match existing ones.
- No debugging artifacts, console.log, or TODO comments.
- Search for existing utilities before creating new ones.
```

If the fix touches **both** frontend and backend, spawn sequentially — backend first. If backend changes DTOs/controllers, run type bridge (Step 2.3) before spawning the frontend agent.

**INLINE path** (non-code: config, docs, infra):

Load the relevant convention skill via the `Skill` tool (if any apply), then implement directly. No agent overhead for non-code changes.

### 2.3 Type bridge (automated)

After builder agent returns (or after inline changes), auto-detect:

```bash
git -C {worktree} diff --name-only develop...HEAD | grep -qE '\.(dto|controller)\.ts$' && needs_bridge=true || needs_bridge=false
```

If `needs_bridge=true`, run the pipeline:

```bash
cd {worktree}
while IFS=$'\t' read -r filter cmd; do
  [ -z "$filter" ] && continue
  pnpm --filter "$filter" run "$cmd" || { echo "Type bridge failed: $filter $cmd"; exit 1; }
done < <(jq -r '.type_bridge[] | [.filter, .command] | @tsv' .binaryos/config.json)
```

Skip if no DTOs/controllers changed.

### 2.4 Quality gate (SINGLE run)

All commands run inside the worktree:

```bash
cd {worktree}

# Read verify and format_check commands from config
VERIFY_CMD=$(jq -r '.commands.verify' .binaryos/config.json)
FORMAT_CMD=$(jq -r '.commands.format_check' .binaryos/config.json)
$VERIFY_CMD && $FORMAT_CMD

# Tiered tests — scoped by change type
# Read test commands from config apps[] entries:
# For each affected app, run its configured test commands
# Example: jq -r '.apps[] | select(.agent == "frontend") | .filter' .binaryos/config.json

# Final test gate — contract, E2E, visual (mechanical — do NOT skip)
bash "$CLAUDE_PROJECT_DIR/.binaryos/scripts/run-final-tests.sh" --worktree "$(pwd)"
```

If sandbox restrictions block the script's network access, use `dangerouslyDisableSandbox: true` on the Bash tool call. Exit 0 → proceed. Exit 1 → investigate, fix, re-run (max 2 retries). Exit 2 → PAUSE, inform user: containers not running.

**For non-app changes** (infra/, docs/, packages/): run only applicable checks.

### 2.5 Verifier agent (conditional)

**Skip for non-code fixes** (config, docs) where conventions don't apply.

After quality gate passes, spawn the verifier agent (`subagent_type: "verifier"`, `mode: "plan"`):

```
## Quick-Fix Verification

**Scope:** {problem statement}
**Changed files:** {list from builder report or inline changes}
**Worktree:** {absolute worktree path}

Review the changes:
1. cd into the worktree path, then run: git diff develop...HEAD
2. Check against your loaded convention skills
3. Review checklist: layer violations, pattern drift, code duplication,
   convention violations, dead code, missing barrel exports

Output: VERDICT (PASS/FAIL) + FINDINGS (only CRITICAL/WARNING)
```

- **PASS** → proceed to Ship
- **FAIL with CRITICAL** → fix (inline, small), re-run quality gate
- **Still FAIL** → report honestly to user

### 2.6 Retry budget

Max 2 retries on quality gate failures total (across all fix attempts). If still failing after the second retry, stop and report honestly.

Report `run-final-tests.sh` exit code and any suite failures to the user.

## Step 3: Ship

1. Inside the worktree, stage changed files explicitly (no `git add -A`).
2. Commit with conventional format: `fix:`, `chore:`, `refactor:`, `style:`, `docs:`.
3. `AskUserQuestion`: push and create MR, or leave branch local. Read `forge` from `.binaryos/config.json`:

   - `github` → `gh pr create --base develop --title "..." --body "..."`
   - `gitlab` → `glab mr create --target-branch develop --title "..." --description "..."`
   - `bitbucket` → Push branch and provide URL for manual MR creation

4. **Clean up worktree:**

   ```bash
   cd "$CLAUDE_PROJECT_DIR"
   git worktree remove .claude/worktrees/{slug}
   ```

   Delete branch only if not pushed (`git branch -D fix/{slug}`).

5. Report:
   - Files changed
   - Commit SHA
   - Branch name
   - Test tiers executed (unit, integration, final test gate)
   - Final test gate result (exit code, suites run by `run-final-tests.sh`)
   - Verifier verdict (if run)
6. **Escape hatch** (abort without shipping):

   ```bash
   cd "$CLAUDE_PROJECT_DIR"
   git worktree remove --force .claude/worktrees/{slug}
   git branch -D fix/{slug}
   ```

## Tiered Test Strategy

Detect which test tiers are relevant and run them autonomously.

| Tier                                        | When to run                        | How to detect relevance                            |
| ------------------------------------------- | ---------------------------------- | -------------------------------------------------- |
| Unit (`test:unit`)                          | Always for frontend. `test` for backend. | Changed files in `src/`                            |
| Integration/Acceptance (`test:integration`) | Always for frontend                  | Glob `**/{area}/*.acceptance.*` near changed files |
| Contract + E2E + Visual                     | Always — via `run-final-tests.sh`  | Script auto-detects test files; skips empty suites |

Contract, E2E, and visual tests are handled by `run-final-tests.sh` which manages infrastructure checks, server lifecycle, and test execution. The script cannot be individually skipped — it runs all detected suites or exits with a clear error.
