---
name: auto-build
description: >-
  Wave-based parallel scope orchestrator. Groups independent scopes into
  concurrent waves, dispatches scope-builder agents, merges results, and runs
  E2E/visual verification — all visible in conversation. Use via
  `/auto-build {pitch-name}` after `/scope` completes.
disable-model-invocation: true
hooks:
  PreToolUse:
    - matcher: 'Edit|Write|MultiEdit'
      hooks:
        - type: command
          command: '"$CLAUDE_PROJECT_DIR"/.claude/hooks/orchestrator-edit-guard.sh'
---

Orchestrate a full pitch build with wave-based parallel scope execution — all visible in this conversation.

## Principles

- **Full visibility.** Every wave decision, scope dispatch, merge, and E2E result is shown to the user. No blind sessions.
- **Stateless decision engine.** Read pitch header + progress.json at each decision point. Disk is the coordination bus.
- **Orchestrator never codes.** NEVER use `Edit`, `Write`, or `Bash` to modify source code files. ALL code changes flow through scope-builder agents, which in turn delegate to `backend`/`frontend`/`test-architect` sub-agents. The only files you may `Edit` are pitch files and `.binaryos/build-state/*` files. The PreToolUse hook enforces this.
- **Hooks enforce, instructions suggest.** SubagentStop in `settings.json` fires on `backend|frontend|test-architect` globally — Gates 3-12 are mechanically enforced on all builder sub-agents regardless of invocation path.
- **Never skip validation.** Steps 2a → 2b → 2c → 2d are a mandatory sequence. You MUST NOT proceed to cleanup (2e) without completing validation (2c). Write intermediate wave states to progress.json as checkpoints.

## Step 0: Initialize or Resume

Read `$ARGUMENTS`. Parse the pitch name. If no pitch name, `AskUserQuestion`. If name (no `/` or `.md`), scan `.binaryos/pitches/` for match.

**Targeted pitch read:** Read only the pitch header (title through Appetite, ~500 tokens). Verify `Phase: Scoped` or `Phase: Building`.

### Infrastructure pre-check

Before proceeding with initialization or resume, verify that E2E infrastructure is available:

```bash
bash .binaryos/scripts/run-final-tests.sh --check-only
```

If exit code 2 (infrastructure not ready): inform the user that E2E tests (Gate 16) cannot run. Ask whether to proceed without E2E or stop. Document the decision in the Build Log.

### If Phase is Building (resume):

1. Read `progress.json`. Parse scope statuses and wave state.
2. **Ensure pitch worktree exists** (may be missing after interrupted session):
   ```bash
   if [ ! -d .claude/worktrees/{pitch-name} ]; then
     git worktree add .claude/worktrees/{pitch-name} build/{pitch-name}
     cd .claude/worktrees/{pitch-name} && pnpm install --frozen-lockfile
     while IFS= read -r env_file; do
       [ -z "$env_file" ] && continue
       [ -f "$env_file" ] && ln -sf "$(pwd)/$env_file" ".claude/worktrees/{pitch-name}/$env_file"
     done < <(jq -r '.apps[] | .path as $p | .env_files[] | "\($p)/\(.)"' .binaryos/config.json)
   fi
   ```
3. Identify current wave (first non-Done wave).
4. Check if any scopes in the current wave are InProgress (interrupted session).
5. Resume from the appropriate step below based on wave state:
   - `Pending` → Step 1 (dispatch scope-builders)
   - `Merged` → Step 2c (run validation — merge already done)
   - `Validated` → Step 2e (cleanup and advance)
   - `E2E-Failed` → Step 2c retry logic

### If Phase is Scoped (initialize):

1. **Create pitch branch:**

   ```bash
   git branch build/{pitch-name} develop 2>/dev/null || true
   ```

2. **Create pitch worktree** (merge target — main repo stays on `develop`):

   ```bash
   git worktree add .claude/worktrees/{pitch-name} build/{pitch-name}
   cd .claude/worktrees/{pitch-name} && pnpm install --frozen-lockfile
   # Symlink env files from config
   while IFS= read -r env_file; do
     [ -z "$env_file" ] && continue
     [ -f "$env_file" ] && ln -sf "$(pwd)/$env_file" ".claude/worktrees/{pitch-name}/$env_file"
   done < <(jq -r '.apps[] | .path as $p | .env_files[] | "\($p)/\(.)"' .binaryos/config.json)
   ```

3. **Create state directory:**

   ```bash
   mkdir -p .binaryos/build-state/{pitch-name}
   ```

4. **Create progress.json** from pitch scope headings:

   ```bash
   jq -n --argjson scopes "$(awk '/^### Scope [0-9]/' {pitch-file} | \
     sed 's/### Scope \([0-9]*\): .*/\1/' | \
     jq -R -s 'split("\n") | map(select(. != "")) | map({name: ., status: "Pending", classification: "", hill: 0, tasks: []})')" \
     --arg pitch "{pitch-name}" \
     '{pitch: $pitch, created: (now | todate), scopes: $scopes, waves: {computed: false, groups: [], current_wave: 0, wave_status: [], e2e_attempts: []}}' \
     > .binaryos/build-state/{pitch-name}/progress.json
   ```

5. **Write active-pitch marker:**

   ```bash
   echo "{pitch-name}" > .binaryos/build-state/active-pitch.txt
   ```

6. **Gate 11 baseline:**

   ```bash
   git diff --name-only | grep -v '\.claude/' | grep -v '\.binaryos/' | sort \
     > .binaryos/build-state/{pitch-name}/main-repo-baseline-dirty.txt
   ```

7. **Delegation template symlink:**

   ```bash
   ln -sf "$CLAUDE_PROJECT_DIR/.claude/skills/build/delegation-template.md" \
     ".binaryos/build-state/{pitch-name}/delegation-template.md"
   ```

8. **Update pitch phase** (target the **pitch worktree copy** so changes live on the pitch branch, not `develop`):

   Use `Edit` on `.claude/worktrees/{pitch-name}/.binaryos/pitches/{pitch-file}` to set Phase to `Building`. Append `## Build Log` scaffold to the same worktree copy.

9. **Compute waves:**

   ```bash
   WAVES_JSON=$(bash .binaryos/scripts/compute-waves.sh .claude/worktrees/{pitch-name}/.binaryos/pitches/{pitch-file} .binaryos/build-state/{pitch-name}/progress.json)
   ```

   Write result to progress.json:

   ```bash
   jq --argjson w "$WAVES_JSON" '.waves = $w' .binaryos/build-state/{pitch-name}/progress.json > tmp.json && mv tmp.json .binaryos/build-state/{pitch-name}/progress.json
   ```

10. **Print wave table** to user:

```
Wave | Scopes           | Dependencies
─────┼──────────────────┼─────────────
1    | 001, 002         | None
2    | 003              | 001 (type bridge)
3    | 004              | 002, 003 (file overlap)
```

Include scope classifications (backend-led, frontend-behavior-led, design-led) and type bridge edges.

**Checkpoint:** progress.json exists. Waves computed. Pitch Build Log scaffold in place.

## Step 1: Wave Loop

Read progress.json. Iterate waves sequentially. For each wave:

### 1a. Prepare worktrees

For each scope in the wave, create a per-scope worktree and branch:

```bash
git worktree add -b build/{pitch-name}--scope-{N} .claude/worktrees/{pitch-name}-scope-{N} build/{pitch-name}
cd .claude/worktrees/{pitch-name}-scope-{N} && pnpm install --frozen-lockfile
```

Write worktree paths to state:

```bash
mkdir -p .binaryos/build-state/{pitch-name}/scope-{N}
WORKTREE_ABS=$(cd .claude/worktrees/{pitch-name}-scope-{N} && pwd)
echo "$WORKTREE_ABS" > .binaryos/build-state/{pitch-name}/scope-{N}/worktree-path.txt
```

Symlink env files into each worktree:

```bash
while IFS= read -r env_file; do
  [ -z "$env_file" ] && continue
  [ -f "$env_file" ] && ln -sf "$(pwd)/$env_file" ".claude/worktrees/{pitch-name}-scope-{N}/$env_file"
done < <(jq -r '.apps[] | .path as $p | .env_files[] | "\($p)/\(.)"' .binaryos/config.json)
```

### 1b. Dispatch scope-builders

**Single-scope wave:** Spawn 1 scope-builder agent in foreground (full visibility):

```
Agent(
  subagent_type: "scope-builder",
  mode: "acceptEdits",
  prompt: <scope context — see below>
)
```

**Multi-scope wave:** Spawn N scope-builder agents — all in a single message with `run_in_background: true`:

```
Agent(
  subagent_type: "scope-builder",
  mode: "acceptEdits",
  run_in_background: true,
  prompt: <scope context — see below>
)
```

Wait for all agents to complete (auto-notified on completion).

**Scope context prompt template:**

```
Build scope {SCOPE_NUM} of pitch {PITCH_NAME}.

PITCH_NAME: {pitch-name}
SCOPE_NUM: {N}
WORKTREE_PATH: {absolute worktree path}
MAIN_REPO: {absolute main repo path}
PITCH_FILE: {absolute pitch file path}
BUILD_STATE_DIR: {absolute build state dir}
SCOPE_STATE_DIR: {absolute per-scope state dir}
```

### 1c. Report results

After all scope-builders complete for the wave:

- Read each scope's `status.json` and progress.json
- Print per-scope results to user: Done / Failed / Aborted
- If any scope Failed: abort the build, inform user

## Step 2: Post-Wave Processing

After all scopes in a wave complete successfully, execute steps 2a through 2e **in strict order**. Each step writes a wave state checkpoint to progress.json. Do not skip or reorder steps.

### 2a. Merge scope branches + static validation

Merge each scope branch into the pitch branch via the pitch worktree (no checkout on main repo):

```bash
cd .claude/worktrees/{pitch-name}
git merge --no-ff build/{pitch-name}--scope-{N} -m "merge: scope {N} ({scope title}) into pitch branch"
pnpm install --frozen-lockfile --silent
```

If merge conflict: inform user (visible in conversation, user can intervene). This indicates a wave scheduler bug — scopes in the same wave should have disjoint file sets.

Run static validation from the pitch worktree:

```bash
cd .claude/worktrees/{pitch-name}
VERIFY_CMD=$(jq -r '.commands.verify' .binaryos/config.json)
$VERIFY_CMD
```

**Checkpoint — write wave state `Merged`:**

```bash
jq '.waves.wave_status[{WAVE_IDX}] = "Merged"' .binaryos/build-state/{pitch-name}/progress.json > tmp.json && mv tmp.json .binaryos/build-state/{pitch-name}/progress.json
```

### 2b. Type bridge (conditional)

If the completed wave contains a `backend-led` scope AND a later wave contains `frontend-behavior-led` or `design-led` scopes, run from pitch worktree:

```bash
cd .claude/worktrees/{pitch-name}
while IFS=$'\t' read -r filter cmd; do
  [ -z "$filter" ] && continue
  pnpm --filter "$filter" run "$cmd" || { echo "Type bridge failed: $filter $cmd"; exit 1; }
done < <(jq -r '.type_bridge[] | [.filter, .command] | @tsv' .binaryos/config.json)
git add -A && git commit -m "chore: regenerate API types from swagger export"
```

### 2c. Post-wave validation (Gates 13-16)

**MANDATORY — do not skip this step. Do not proceed to 2d until validation completes.**

Run all validation from the pitch worktree. This combines quality gates 13-15 (per-scope) and Gate 16 (E2E) into a single mandatory step.

**Gate 13 — Acceptance tests (blocking):**

Read the frontend app path from `.binaryos/config.json` (`apps[]` where agent is `frontend`):

```bash
FRONTEND_PATH=$(jq -r '.apps[] | select(.agent == "frontend") | .path' .binaryos/config.json)
cd .claude/worktrees/{pitch-name}/$FRONTEND_PATH
npx vitest run --config vitest.unit.config.ts --testPathPattern='acceptance\.(test|spec)'
```

If acceptance tests fail: STOP. Inform user. Do not proceed.

**Gate 14 — Regression tests (warning only):**

```bash
cd .claude/worktrees/{pitch-name}/$FRONTEND_PATH
npx vitest run --config vitest.unit.config.ts --testPathIgnorePatterns='acceptance' || true
```

Log failures for MR review but do not block.

**Gate 15 — Coverage on changed files (blocking):**

```bash
cd .claude/worktrees/{pitch-name}/$FRONTEND_PATH
npx vitest run --config vitest.unit.config.ts --coverage --coverage.include="{changed files since develop}"
```

Check coverage-summary.json. Files below 70% line coverage are blocking.

**Gate 16 optimization for strictly linear builds:** Skip Gate 16 on non-final waves ONLY when the
build is strictly linear — meaning EVERY wave in the ENTIRE build graph contains exactly 1 scope
(no parallelism anywhere). If any wave has 2+ scopes, run Gate 16 on every wave (the default).

To check: read `progress.json` → `waves.groups`. If every group array has length 1 AND the current
wave is not the last wave, skip Gate 16 and log "Gate 16 skipped (strictly linear build, non-final
wave)" to the Build Log. Otherwise, run Gate 16 as normal.

**Gate 16 — E2E tests:**

```bash
bash .binaryos/scripts/run-final-tests.sh --worktree .claude/worktrees/{pitch-name}
```

If sandbox restrictions block network access, use `dangerouslyDisableSandbox: true`.

If infrastructure was flagged unavailable at Step 0, skip Gate 16 and note it in the Build Log.

**On E2E failure (max 2 retries):**

1. Read failure log
2. Spawn a fix agent (`subagent_type: "backend"` or `"frontend"`) with failure context and combined boundary
3. Re-run E2E
4. After 2 failures: abort, inform user with full failure details

**Checkpoint — write wave state `Validated`:**

```bash
jq '.waves.wave_status[{WAVE_IDX}] = "Validated"' .binaryos/build-state/{pitch-name}/progress.json > tmp.json && mv tmp.json .binaryos/build-state/{pitch-name}/progress.json
```

### 2d. Cleanup wave

Only proceed here after wave state is `Validated` in progress.json.

```bash
# Remove scope worktrees
git worktree remove .claude/worktrees/{pitch-name}-scope-{N} --force
git branch -D build/{pitch-name}--scope-{N}
# Remove per-scope state
rm -rf .binaryos/build-state/{pitch-name}/scope-{N}
```

### 2e. Advance wave

Update wave status to Done in progress.json. Print wave completion summary. Return to Step 1 for next wave.

## Step 3: Ship (same as /build Step 5)

After all waves complete:

1. **Final verification** (in pitch worktree):

   ```bash
   cd .claude/worktrees/{pitch-name}
   VERIFY_CMD=$(jq -r '.commands.verify' .binaryos/config.json)
   FORMAT_CMD=$(jq -r '.commands.format_check' .binaryos/config.json)
   $VERIFY_CMD && $FORMAT_CMD
   bash "$CLAUDE_PROJECT_DIR/.binaryos/scripts/run-final-tests.sh" --worktree .claude/worktrees/{pitch-name}
   ```

2. **Render Build Log:** Read progress.json and render the final Progress table into the pitch file.

3. **Promote learnings and decisions:**
   - Review `### Learnings`. Recommend promotions to convention SKILLs, phase SKILLs, or leave in pitch.
   - Review `### Decisions`. Recommend ADR creation for architectural decisions.
   - Present recommendations to user (human decides what promotes).

4. **Create MR.** Read `forge` from `.binaryos/config.json` and use the appropriate CLI:

   - `github` → `gh pr create --base develop --title "feat({pitch-name}): {one-line summary}" --body "{Build Log summary}"`
   - `gitlab` → `glab mr create --source-branch build/{pitch-name} --target-branch develop --title "feat({pitch-name}): {one-line summary}" --description "{Build Log summary}"`
   - `bitbucket` → Push branch and provide URL for manual MR creation

5. **Present to user:**
   - MR URL
   - Scope completion summary (Done / Cut / Aborted)
   - Decisions table
   - Cuts made
   - Learnings
   - Unresolved findings

6. Phase remains `Building` until human confirms merge.

7. **After merge confirmed:** Set Phase: `Shipped`. Cleanup:
   ```bash
   rm -rf .binaryos/build-state/{pitch-name}/
   rm -f .binaryos/build-state/active-pitch.txt
   git worktree remove .claude/worktrees/{pitch-name} 2>/dev/null || true
   git branch -d build/{pitch-name}
   ```

## Git Safety Rules

- **Never** `--force` push, `reset --hard`, amend commits, or rebase.
- **Always** `--no-ff` for scope branch merges (preserves history).
- **Always** verify build passes after any merge (read `commands.build` from config).
- **Never** `git checkout` on the main repo. All merge/validation work happens in the pitch worktree. Main repo stays on `develop` throughout.
- MR to develop only. Read `forge` from `.binaryos/config.json` to determine the correct CLI tool (`gh` for GitHub, `glab` for GitLab). Always pass `--source-branch` explicitly for GitLab.

Input: $ARGUMENTS
