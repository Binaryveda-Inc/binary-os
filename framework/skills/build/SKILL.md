---
name: build
description: >-
  Ship a scoped pitch as merge-ready code. Delegates to backend, frontend, and
  test-architect sub-agents through 16 mechanical gates (hook-enforced). Reads
  disk state for resume. Use via `/build {pitch-name}` after `/scope` completes.
disable-model-invocation: true
hooks:
  SubagentStop:
    - matcher: 'backend|frontend|test-architect'
      hooks:
        - type: command
          command: '"$CLAUDE_PROJECT_DIR"/.claude/hooks/subagent-stop.sh'
  PreToolUse:
    - matcher: 'Edit|Write|MultiEdit'
      hooks:
        - type: command
          command: '"$CLAUDE_PROJECT_DIR"/.claude/hooks/orchestrator-edit-guard.sh'
---

Ship a scoped pitch as merge-ready code through autonomous scope-by-scope building.

## Principles

- **Stateless decision engine.** Read the minimum at each decision point, make the decision, delegate. The pitch file, `progress.json`, and git branch hold state, not conversation memory.
- **Targeted reads.** Read pitch header (~500 tokens) + current scope section (~1-3.8K tokens) + progress from `progress.json` (~200 tokens). Never the full pitch file. Each full read adds ~11K tokens to orchestrator context.
- **Hooks enforce, instructions suggest.** Every critical verification is hook-enforced (exit 2 blocks). Sub-agents cannot fake compilation, boundary compliance, or test results.
- **Disk is the coordination bus.** Task specs, reports, explore JSON, and progress all live on disk. The orchestrator dispatches one-line references. Sub-agents read full context in their own fresh 200K window.
- **Orchestrator never codes.** You are a decision engine, not a code writer. NEVER use `Edit`, `Write`, or `Bash` to modify source code files directly. ALL code changes are delegated to sub-agents (`backend`, `frontend`, `test-architect`). The only files you may `Edit` are the pitch file (Build Log updates, Decisions, Cuts) and `.binaryos/build-state/*` files (orchestration state). A `PreToolUse` hook (`orchestrator-edit-guard.sh`) mechanically enforces this constraint.

## Execution

Execute Steps 0-5 in order. Loops within steps are expected (Step 1-2 repeat per scope).

## Step 0: Initialize or Resume

**Prerequisite check:** Verify `jq` is installed: `command -v jq >/dev/null 2>&1 || { echo "ABORT: jq is required for BinaryOS builds. Install: brew install jq (macOS) or apt-get install jq (Linux)." >&2; exit 1; }`. Abort if missing — Gate 12 and progress tracking depend on it.

Read `$ARGUMENTS`. Parse `--scope N` if present (scope number passed by `auto-build.sh`). If no pitch name, `AskUserQuestion` for pitch path. If name (no `/` or `.md`), scan `.binaryos/pitches/` for match. Verify `Phase: Scoped` or `Phase: Building`.

**Targeted pitch read:** Read only the pitch header (title through Appetite, ~500 tokens) and the current scope section (~1-3.8K tokens). Do NOT read the full pitch file. If `--scope N` was passed, read only scope N's section. If no `--scope`, read `progress.json` to determine the next pending scope, then read that scope section.

**If Phase is Building** (resume):
Read `progress.json` from `.binaryos/build-state/{pitch}/`. Parse scope statuses. Identify the current scope (from `--scope N` or first where status is not Done). Check worktree path: if `--scope N` was parsed, check `scope-{N}/worktree-path.txt` first (auto-build.sh writes per-scope paths here). Fall back to `worktree-path.txt` at the pitch level. If the resolved worktree exists and is valid (`git worktree list` includes it), `cd` into it. If missing (orphaned state from interrupted session), recreate: for `--scope N` with scope-level path, use `git worktree add .claude/worktrees/{pitch-name}-scope-{N} build/{pitch-name}/scope-{N}`; for manual builds, use `git worktree add .claude/worktrees/{pitch-name} build/{pitch-name}`. Then `cd` into the worktree and run `pnpm install --frozen-lockfile && pnpm build`. Check git log on the scope branch for task commits since scope started — committed tasks are done. Resume from Step 1 with current scope.

**DELEGATION REMINDER (critical on resume):** In a fresh session, you may feel pressure to execute tasks directly for efficiency. Do NOT. The build protocol requires ALL code changes to go through sub-agents. Your role is: read state → make decisions → delegate → verify results → update progress. Follow Steps 1 → 2a exactly as written. No shortcuts.

**If Phase is Scoped** (initialize):

1. Create worktree and state directory:

   > **Note:** `auto-build.sh` manages its own per-scope worktrees (`{pitch-name}-scope-{N}`) for parallel wave execution. The single-worktree pattern below applies to manual `/build` invocation only.

   ```bash
   git worktree add .claude/worktrees/{pitch-name} -b build/{pitch-name} develop
   mkdir -p .binaryos/build-state/{pitch-name}
   echo "{pitch-name}" > .binaryos/build-state/active-pitch.txt
   WORKTREE_ABS=$(cd .claude/worktrees/{pitch-name} && pwd)
   echo "$WORKTREE_ABS" > .binaryos/build-state/{pitch-name}/worktree-path.txt
   # Symlink env files into worktree (reads apps[].path + env_files from config.json)
   while IFS= read -r env_file; do
     [ -z "$env_file" ] && continue
     [ -f "$env_file" ] && ln -sf "$(pwd)/$env_file" ".claude/worktrees/{pitch-name}/$env_file"
   done < <(jq -r '.apps[] | .path as $p | .env_files[] | "\($p)/\(.)"' .binaryos/config.json)
   cd .claude/worktrees/{pitch-name} && pnpm install --frozen-lockfile && pnpm build
   ```

2. Pre-flight: the `pnpm build` in step 1 serves as pre-flight. If fails, abort — "develop branch is broken, fix before building."
3. Create `progress.json` from pitch scope headings:
   ```bash
   # Parse scope headings into progress.json
   jq -n --argjson scopes "$(awk '/^### Scope [0-9]/' "$PITCH_FILE" | \
     sed 's/### Scope \([0-9]*\): .*/\1/' | \
     jq -R -s 'split("\n") | map(select(. != "")) | map({name: ., status: "Pending", classification: "", hill: 0, tasks: []})')" \
     --arg pitch "$PITCH_NAME" \
     '{pitch: $pitch, created: (now | todate), scopes: $scopes, waves: {computed: false, groups: [], current_wave: 0, wave_status: [], e2e_attempts: []}}' \
     > .binaryos/build-state/{pitch-name}/progress.json
   ```
4. Create `main-repo-baseline-dirty.txt` for Gate 11 baseline:
   ```bash
   git diff --name-only | grep -v '\.claude/' | grep -v '\.binaryos/' | sort \
     > .binaryos/build-state/{pitch-name}/main-repo-baseline-dirty.txt
   ```
5. Create symlink for delegation template:
   ```bash
   ln -sf "$CLAUDE_PROJECT_DIR/.claude/skills/build/delegation-template.md" \
     ".binaryos/build-state/{pitch-name}/delegation-template.md"
   ```
6. Use `Edit` to update pitch file: set Phase to `Building`, append `## Build Log` section below `<!-- /build appends below this line -->` with: Branch name, Started date, empty Progress table, empty Decisions/Cuts/Learnings sections.
7. **Hook canary:** After creating `boundary.txt` (step above), verify SubagentStop hooks are wired
   correctly by running:

   ```bash
   # Write canary marker so the hook sees an active build and processes fully
   echo "test" > .binaryos/build-state/{pitch-name}/canary.txt
   echo "canary_path" > .binaryos/build-state/{pitch-name}/boundary.txt.tmp
   cat .binaryos/build-state/{pitch-name}/boundary.txt >> .binaryos/build-state/{pitch-name}/boundary.txt.tmp
   echo ".binaryos/build-state/{pitch-name}/canary.txt" >> .binaryos/build-state/{pitch-name}/boundary.txt.tmp
   mv .binaryos/build-state/{pitch-name}/boundary.txt.tmp .binaryos/build-state/{pitch-name}/boundary.txt
   ```

   Spawn test sub-agent (`subagent_type: "backend"`, prompt:
   `"Create file .binaryos/build-state/{pitch}/canary.txt with content 'hook-canary' and commit it.
Write report as JSON to $BUILD_SCOPE_TASK_DIR/task-0-report.json:
{"requirements_addressed":["none"],"additional_behavior":"none","files_changed":["canary.txt"],"commit_sha":"$(git rev-parse HEAD)"}
"`).

   Check stderr for "All gates passed." — this confirms SubagentStop fired and completed the full gate sequence.

   After canary: remove `canary.txt` from git and `boundary.txt`, reset the commit, restore boundary.txt.

   If SubagentStop does not fire (no "All gates passed." in stderr), abort: "HOOK PROPAGATION FAILURE — SubagentStop hook is not wired. Verify `settings.json` SubagentStop and the build SKILL.md `hooks:` frontmatter."

**Checkpoint:** `progress.json` exists on disk. Pitch file updated with Build Log scaffold.

> **`BUILD_SCOPE_TASK_DIR` note:** `auto-build.sh` exports `BUILD_SCOPE_TASK_DIR` into the orchestrator's environment before invoking each `/build` session. For sequential builds it equals `BUILD_STATE_DIR`. For parallel wave builds it is a per-scope subdirectory (e.g., `.binaryos/build-state/{pitch-name}/scope-{N}/`). During a manual `/build` invocation (no `auto-build.sh` wrapper) `BUILD_SCOPE_TASK_DIR` defaults to `BUILD_STATE_DIR`. The orchestrator MUST NOT hardcode a task-file path — always reference the env var.

## Step 1: Plan Scope

Read `progress.json`. Select the current scope (from `--scope N` or highest-priority scope where status is not Done). If all scopes are Done, jump to Step 4. Extract ONLY the current scope section from the pitch file (targeted read). Do NOT read the full pitch file.

**Write state files:**

1. `scope-start-sha.txt`: `git -C {worktree} rev-parse HEAD`
2. `scope-context.json`:
   ```json
   {
     "scope_number": "{NNN}",
     "scope_section_sha": "{SHA-256 of scope section text}",
     "pitch_file_path": ".binaryos/pitches/{pitch-name}.md"
   }
   ```
   Compute scope section SHA: `awk '/^### Scope {NNN}:/{f=1} f && /^### Scope [0-9]/ && !/^### Scope {NNN}:/{exit} f{print}' {pitch-file} | shasum -a 256 | cut -d' ' -f1`

**Explore codebase** via Explore sub-agent (`subagent_type: "Explore"`, model resolved from `config.json` `models.explore` field — default: `"haiku"`):

- Prompt includes: pitch Includes list, reference module, boundary.txt path, instruction to write JSON to `.binaryos/build-state/{pitch}/scope-{NNN}-explore.json`
- **Boundary constraint (mandatory in prompt):** "Read `boundary.txt` (the file inventory for this scope). Files outside boundary.txt are out of scope. Do NOT discover files beyond the boundary. Output `scope-{NNN}-explore.json`."
- Output schema:
  ```json
  {
    "scope": "{NNN}",
    "tasks": [
      {
        "id": "T1",
        "description": "...",
        "files": ["full/path/from/root/..."],
        "r_ids": ["R-001"],
        "action": "create|modify"
      }
    ],
    "reference_module": "path/to/reference/module/"
  }
  ```
- Orchestrator reads ~200-token JSON summary from disk. Do NOT re-read explored files — detailed reads stay in sub-agent's ephemeral context.
- **Validate Explore output:** `jq empty "$BUILD_STATE_DIR/scope-${SCOPE_NUM}-explore.json"`. If invalid JSON, re-spawn Explore once with explicit instruction to write valid JSON.
- Max tasks per scope: read `quality.max_tasks_per_scope` from `.binaryos/config.json` (default: 6). If more, merge the two most similar. Still over limit: scope-hammer FLEXIBLE items first.
- **Assign R-IDs** to each task from the scope's Requirements table.

**Write boundary file:** Create `.binaryos/build-state/{pitch-name}/boundary.txt` with one path per line from the scope's pre-computed **Boundary** metadata in the pitch file. Add orchestration meta-paths:

- `.binaryos/build-state/{pitch-name}/`
- `.binaryos/pitches/{pitch-name}.md`

**Create task spec files:** For each task, write `"$BUILD_SCOPE_TASK_DIR/task-{N}-spec.md"` (use the env var, not a hardcoded path):

```markdown
# MANDATORY: Read this entire file before taking any action.

# Task Spec: T{N}

## Scope: {NNN} — {scope name}

## Description: {task description from explore JSON}

## Files: {task.files from explore JSON}

## Requirements: {task.r_ids from explore JSON}

## Working Directory: {worktree_abs_path}

## Boundary: {boundary paths from pitch file}

## Acceptance Tests: {.acceptance.\* file paths}

## Reference Module: {scope.reference_module from explore JSON}

## Static Instructions: Read {worktree_abs_path}/.claude/skills/build/delegation-template.md
```

All paths are absolute (prefixed with `{worktree_abs_path}`).

**Update progress.json:** Set scope status to InProgress. Add discovered tasks with status Pending.

**Checkpoint:** `boundary.txt`, `scope-context.json`, `scope-{NNN}-explore.json`, and `task-{N}-spec.md` files all on disk.

## Step 2a.0: Scaffold Acceptance Tests

**Classify scope type** from the scope's pre-computed **Scope classification** metadata:

- `backend-led` → Integration tests (Jest + supertest)
- `frontend-behavior-led` → Component integration tests (Vitest + Testing Library)
- `design-led` (Figma URLs present) → Component tests + E2E tests (Vitest + Testing Library + Playwright)

**Tag-to-strategy mapping:** If acceptance criteria use `@{tag}` prefixes, include this mapping in the test-architect delegation prompt so the tag directly selects the test strategy:

| Tag           | Tier | File Pattern                               | Strategy                                       | Runner                   |
| ------------- | ---- | ------------------------------------------ | ---------------------------------------------- | ------------------------ |
| `@structure`  | 1    | `.acceptance.test.ts`                      | fs.readFileSync + regex / fs.existsSync        | Vitest                   |
| `@usecase`    | 2    | `.acceptance.test.ts`                      | NestJS TestingModule + mocked repos            | Jest                     |
| `@ui`         | 3    | `.acceptance.test.tsx`                     | RTL render + screen.getBy/queryBy              | Vitest                   |
| `@contract`   | 4    | `.contract.test.ts` (in `tests/contract/`) | ky HTTP client + PKCE auth                     | Vitest (contract config) |
| `@cascade`    | 5    | `.acceptance.test.tsx`                     | RTL userEvent/renderHook + MSW                 | Vitest                   |
| `@e2e`        | 6    | `.e2e.ts` (in `e2e/`)                      | Playwright navigation + DOM                    | Playwright               |
| `@visual`     | 7    | `.visual.ts` (in `visual/`)                | Playwright getComputedStyle + toHaveScreenshot | Playwright               |
| `@regression` | —    | `.guard.test.ts` (NOT `.acceptance.*`)     | Any — must pass before AND after build         | Any                      |

If criteria lack tags, the test-architect falls back to scope classification (above) to determine test strategy.

**Spawn test-architect** (`subagent_type: "test-architect"`, `mode: "acceptEdits"`):

- Prompt includes: scope requirements with acceptance criteria (including `@tags` if present), tag-to-strategy mapping table (above), reference module path, scope type, affected directories, and `## Working Directory` section (all work in the worktree)
- For **design-led scopes**: include Figma MCP access in delegation prompt: `get_metadata`, `get_variable_defs`, `get_screenshot`, `get_code_connect_map`
- Test-architect scans existing acceptance tests in affected dirs first (conflict detection)
- Test-architect writes `test-infrastructure.txt` manifest listing all infrastructure files
- Test-architect commits all `.acceptance.*` files + `__fixtures__/` + infrastructure manifest

**Shared test infrastructure (created once, reused across pitches):**

<!-- Customize for your project: list your shared test infrastructure files here -->
<!-- Examples: auth helpers, API client factories, Playwright setup, env files -->

**Figma Design Compliance Pattern (design-led scopes only):**

**Layer 1 — Token Matching (primary):**

1. Call `get_design_context(nodeId, clientFrameworks="react", clientLanguages="typescript,css")`
2. Parse returned Tailwind/CSS classes to extract token values (colors, typography, spacing, effects)
3. Write Playwright assertions using `getComputedStyle()` for each element
4. Tolerance: exact match for colors and fonts; +/- 2px for spacing/dimensions

**Layer 2 — Selective Screenshots (complex layout only):** 5. For components where relative positioning matters more than individual properties, use `toHaveScreenshot()` 6. Baselines stored in `visual/snapshots/`, committed to repo 7. Use `maxDiffPixelRatio: 0.01` tolerance 8. Selective — only for components where layout cannot be expressed as CSS property assertions

## Step 2a.1: Update Boundary (ro: prefix)

After test-architect commits, read committed file paths from git diff:

- Prepend `ro:` to all acceptance test paths, fixture paths, and infrastructure files in `boundary.txt`
- Builder can READ these files (to understand test expectations) but CANNOT WRITE them

## Step 2a.2-3: Pre-Build Gates

Run the merged pre-build gate script:

```bash
bash .binaryos/scripts/pre-build-gate.sh "$PITCH_FILE" "$SCOPE_NUM" "$AFFECTED_DIRS"
```

- **Gate 1 (Red):** All acceptance tests must FAIL and `numTestsRun > 0`. If any pass → return to test-architect to strengthen assertions. If zero tests ran → scaffold doesn't compile, fix compilation issues.
- **Gate 2 (Traceability):** Every NON-NEG R-ID in current scope must have an acceptance test. If missing → return to test-architect to add missing tests.

## Step 2a: Execute Scope (per-task loop)

**Orchestrator constraint:** For each task below, you MUST spawn a sub-agent. Do not write implementation code yourself. Your tools for this step are: `Agent` (to spawn sub-agents), `Read` (to check results), `Bash` (to run git/build commands), and `Edit` (ONLY for pitch file Build Log updates).

For each task in dependency order:

1. **Write task-start SHA:**

   ```bash
   git -C {worktree} rev-parse HEAD > "$BUILD_SCOPE_TASK_DIR/task-start-sha.txt"
   ```

2. **Postal Service dispatch (~50 tokens):**
   Spawn sub-agent with prompt: `"Read and execute $BUILD_SCOPE_TASK_DIR/task-{N}-spec.md"`

3. **Select agent by scope's pre-computed Agent type:**
   - `backend` → `subagent_type: "backend"`
   - `frontend` → `subagent_type: "frontend"`
   - Mixed files → spawn separate agents per task matching the task's primary directory

   Spawn: `Agent tool, subagent_type: "{backend|frontend}", mode: "acceptEdits"`.
   The SubagentStop hook runs automatically: Gates 3-12 per-task via SubagentStop. Gates 1-2 run separately via pre-build-gate.sh. Gates 13-15 (per-scope quality gates) run in `auto-build.sh` after scope completion. Gate 16 (contract + E2E + visual) runs per-wave, controlled by `wave_verification` in `.binaryos/config.json`: `"final"` (default) runs Gate 16 only on the final wave; `"every"` runs it after every wave. Total: 16 gates.
   If hook fails: agent retries (built-in). After 2 failures, task is BLOCKED.

4. **Gate 12 (Scope Governance) — runs mechanically in SubagentStop:**
   Hook reads `task-{N}-report.json` and validates:
   - Valid JSON structure (`jq empty` succeeds)
   - Required fields: `requirements_addressed`, `additional_behavior`, `files_changed`, `commit_sha`
   - `requirements_addressed` R-IDs are a subset of assigned R-IDs from `task-{N}-spec.md`
   - `additional_behavior` equals `"none"` (case-insensitive)

5. **Update progress.json:** Task status → Done via `jq`:

   ```bash
   cp progress.json progress.json.bak
   jq '.scopes[{idx}].tasks[{tidx}].status = "Done"' progress.json > progress.json.tmp
   mv progress.json.tmp progress.json
   ```

6. On BLOCKED:
   - FLEXIBLE task → cut it. Record in `### Cuts Made`.
   - NON-NEGOTIABLE task → attempt one alternate approach. Still blocked → abort scope, record reason.

7. Record architectural decisions in `### Decisions` table (see Decision Log rules below).

**After all tasks in scope:**

0. **Type generation bridge (conditional):** If the completed scope is backend-led AND the next pending scope is frontend-led:

   > **`auto-build.sh` note:** When running via `auto-build.sh`, the type bridge runs once per wave in `do_wave_finalize()`, not per scope. The instruction below applies to manual interactive `/build` invocation only. In `auto-build.sh` mode, skip this step — the outer loop handles it.

   Run each step from `.binaryos/config.json` `type_bridge` array in order:

   ```bash
   # type_bridge is an ordered array: [{filter, command}, ...]
   while IFS=$'\t' read -r filter cmd; do
     [ -z "$filter" ] && continue
     pnpm --filter "$filter" run "$cmd" || { echo "Type bridge failed: $filter $cmd"; exit 1; }
   done < <(jq -r '.type_bridge[] | [.filter, .command] | @tsv' .binaryos/config.json)
   ```

   Commit the updated generated types: `chore: regenerate API types from swagger export`.
   If any step fails, the frontend scope is BLOCKED.
   Skip if the completed scope was not backend-led, or no pending frontend scope follows.

1. **Static checks (conditional skip):** Read `commands.verify` and `commands.format_check` from `.binaryos/config.json` and run them:

   ```bash
   VERIFY_CMD=$(jq -r '.commands.verify' .binaryos/config.json)
   FORMAT_CMD=$(jq -r '.commands.format_check' .binaryos/config.json)
   $VERIFY_CMD && $FORMAT_CMD
   ```

   Skip if last SubagentStop passed AND no type bridge ran. If lint/format fails: spawn a fix agent (same scope type, targeted lint fix only, same boundary).

2. **Spawn verifier sub-agent:**

   ```
   Agent tool, subagent_type: "verifier"
   Prompt includes:
     - Scope section from pitch file (What, Includes, Requirements table)
     - Reference module path
     - git diff of scope commits: git diff {scope-start-SHA}..HEAD
     - Review checklist: layer violations, pattern drift, code duplication,
       scope creep, requirement coverage, convention violations
     - Output: VERDICT (PASS/FAIL) + FINDINGS (only CRITICAL/WARNING, high confidence)
   ```

   If FAIL with CRITICAL findings: spawn a fix agent per finding. Re-run verifier once.
   If still FAIL: record findings in Build Log, flag for human in final MR.

3. **Simplify pass (conditional):** Read `.binaryos/config.json` field `"simplify"`. Values: `"off"` (default) | `"every"` | `"final"`.

   Skip if `"off"`. Skip if `"final"` and this is NOT the last scope in the current wave.
   1. Record rollback SHA: `git -C {worktree} rev-parse HEAD`
   2. Spawn simplifier agent:

      ```
      Agent tool, subagent_type: "simplifier"
      Prompt: |
        Scope: {scope_name}
        Boundary files: {boundary.txt contents, excluding ro: prefixed paths}
        Worktree: {worktree_abs_path}

        Review and simplify all code changed in this scope.
        Only modify files in the boundary list above.
        Do NOT modify test files (*.acceptance.*, *.guard.*, *.visual.*).
        Preserve all existing functionality.
      ```

   3. After simplifier returns, re-verify:
      - Read `commands.verify_compile` from `.binaryos/config.json` and run it (Gate 3 equivalent)
      - Read `commands.lint` and `commands.format_check` from config and run them (Gate 4 equivalent)
      - Boundary compliance: `git diff --name-only` vs boundary.txt (Gate 5 equivalent)
      - Re-run acceptance tests for current scope (Gate 13 equivalent)
   4. If ANY check fails → `git reset --hard {rollback_sha}`, log "Simplify reverted — {reason}" in Build Log
   5. If all pass → `git commit` with message `refactor: simplify {scope-name}`

4. Mark scope Done in `progress.json`. Hill: 100. Use `Edit` to update pitch file Build Log.

Return to Step 1.

## Step 3: Scope-Hammer (Conditional)

Triggered when: scope exceeds `quality.max_tasks_per_scope` from `.binaryos/config.json` (default: 6) after discovery, OR task BLOCKED after retries.

1. Extract the current scope section from the pitch file (targeted read). List all FLEXIBLE items.
2. Cut lowest-value FLEXIBLE items until scope is viable (at or below the task limit, or blocked task removed).
3. Record every cut in Build Log `### Cuts Made` with rationale.
4. If no FLEXIBLE items remain and scope is still unviable: abort scope. Record reason. Continue to next scope.

## Step 4: Final Verification

Read `progress.json`. Verify all scopes are Done (or Aborted with reason).

1. Run static checks:

   ```bash
   VERIFY_CMD=$(jq -r '.commands.verify' .binaryos/config.json)
   FORMAT_CMD=$(jq -r '.commands.format_check' .binaryos/config.json)
   $VERIFY_CMD && $FORMAT_CMD
   ```

   Skip if last SubagentStop passed AND no type bridge ran.
   If any check fails: investigate, fix, re-run (max 2 attempts).

2. Run integration tests. Read the test command from `.binaryos/config.json` for each app that has integration tests configured:

   ```bash
   # Example: read from config apps[] entries that define test_integration_command
   jq -r '.apps[] | select(.test_integration_command != null) | "\(.filter) \(.test_integration_command)"' .binaryos/config.json | while read -r filter cmd; do
     pnpm --filter "$filter" run "$cmd"
   done
   ```

3. Run final test gate (mechanical — do NOT skip):

   ```bash
   bash "$CLAUDE_PROJECT_DIR/.binaryos/scripts/run-final-tests.sh" --worktree "{worktree_abs_path}"
   ```

   Exit 0 → proceed. Exit 1 → investigate, fix, re-run (max 2 attempts). Exit 2 → PAUSE, inform user: containers not running.

   If sandbox restrictions block the script's network access, use `dangerouslyDisableSandbox: true` on the Bash tool call.

   **NEVER skip this step.** Do not rationalize skipping for sandbox, infra, or time reasons. The script handles all infrastructure and server lifecycle concerns.

4. Update Build Log `### Learnings` with notable findings from the build.

## Step 5: Ship

1. **Render progress.json → Build Log table:** Read `progress.json` and render the final Progress table into the pitch file's Build Log section.

2. **Promote learnings and decisions.**
   - Review `### Learnings`. For each: promote to relevant convention SKILL.md (if durable convention), phase SKILL.md (if workflow gap), or leave in pitch file (if pitch-specific).
   - Review `### Decisions`. For each architectural decision (restricts future pitches, new pattern, or recurring design tension): create `docs/adr/NNN-short-title.md`, add the derived rule to the relevant convention SKILL.md section, and add an index entry to CLAUDE.md `## Architectural Decisions` table.
   - Human decides what promotes. Present recommendations, not auto-apply.
   - Commit promotion changes.

3. Create MR. Read `forge` from `.binaryos/config.json` and use the appropriate CLI:

   - `github` → `gh pr create --base develop --title "feat({pitch-name}): {one-line summary}" --body "{Build Log summary}"`
   - `gitlab` → `glab mr create --target-branch develop --title "feat({pitch-name}): {one-line summary}" --description "{Build Log summary}"`
   - `bitbucket` → Push branch and provide URL for manual MR creation

   > **FFFM not implemented:** The cross-pitch First-Finished-First-Merged merge serialization described in LLD §8.2 is intentionally deferred. For concurrent parallel pitches, sequence MRs manually: merge the first pitch to `develop`, then rebase the next pitch's branch before creating its MR.

4. Present to user:
   - MR URL
   - Scope completion summary (Done / Cut / Aborted per scope)
   - Decisions table (including which became ADRs)
   - Cuts made
   - Learnings (including which were promoted)
   - Any unresolved reviewer findings

5. Phase remains `Building` until human confirms merge.

6. After merge confirmed: Set Phase: `Shipped`. Add `## Shipped` section (date, branch, MR URL).

7. **Cleanup (order matters):**
   ```bash
   rm -rf .binaryos/build-state/{pitch-name}/      # Remove all state files
   rm -f .binaryos/build-state/active-pitch.txt     # Clear global pitch marker
   git worktree remove .claude/worktrees/{pitch-name}  # Remove worktree
   git branch -d build/{pitch-name}                 # Delete build branch
   ```
   Verify: `git worktree list` shows only main working tree. No orphan branches.

## Decision Log Rules

Record in `### Decisions` table when:

- Choosing between 2+ architectural approaches
- Deviating from any pitch requirement (even FLEXIBLE)
- Cutting a FLEXIBLE item (scope-hammering)
- Resolving an Open Question or Spike from the pitch
- Adding an unplanned dependency

Format: `| # | Scope | Decision | Rationale | Alternative Considered |`

Do NOT record routine choices (which UI component, standard library usage, following existing patterns).

## Build Learnings

- **Acceptance test scaffold naming:** Pre-implementation export name guesses create avoidable friction. Test architects should use structural assertions for discovery rather than exact name predictions.
- **Sub-agent wiring gaps:** Sub-agents can create a hook but fail to wire it to the consuming component. Delegate "create hook + wire to components" as a single task rather than separate create and wire tasks.
- **Stale IDE diagnostics:** TypeScript language server diagnostics shown during sub-agent execution may not reflect committed state. Always verify with a type-check command before acting on diagnostics. Never act on IDE diagnostics during build — they are noise until the compiler confirms.
- **Sub-agent scope overreach:** A sub-agent dispatched for one scope may autonomously complete the next scope too. Record the overreach but don't roll back working code — verify and proceed.
- **Cross-pitch test regressions:** Migration pitches that change shared component interfaces (testids, date formats, props) will break acceptance tests from prior pitches. After each scope, run the **full** test suite, not just the new scope's acceptance tests. Budget one fix-agent dispatch per scope for cross-pitch test updates.
- **Pre-build gate script path in worktrees:** When running in a worktree, `bash .binaryos/scripts/script.sh` resolves to the worktree copy, which may be stale (not updated since worktree creation). Always invoke with the absolute path to the main repo copy: `/bin/bash /path/to/main-repo/.binaryos/scripts/script.sh`.

## Git Safety Rules

- **Never** `--force` push, `reset --hard`, amend commits, or rebase.
- **Always** `--no-ff` for scope branch merges (preserves history).
- **Always** commit before switching branches or context.
- **Always** verify build passes after any merge (read `commands.build` from config).
- **Always** clean up worktrees and scope branches immediately after merge.
- MR to develop only. Never merge directly to develop without MR.
- Read `forge` from `.binaryos/config.json` to determine the correct CLI tool (`gh` for GitHub, `glab` for GitLab).

Input: $ARGUMENTS
