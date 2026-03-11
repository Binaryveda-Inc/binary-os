# Architecture

BinaryOS is a build orchestration framework for AI-driven feature development. It adapts Shape Up methodology for Claude Code, enforcing quality through mechanical shell hooks rather than instruction-based suggestions.

## The 16-Gate System

Every scope passes through 16 verification gates. Gates are shell scripts that exit 0 (pass) or exit 2 (block). The agent cannot negotiate, override, or skip a gate.

| Gate | Name | When | What It Checks |
|------|------|------|----------------|
| 1 | Red Gate | Pre-build | All acceptance tests FAIL (proves tests are real, not tautological) |
| 2 | Boundary Lock | Pre-build | `boundary.txt` exists and is non-empty |
| 3 | Boundary Compliance | Every Write/Edit | File path is within declared boundary (PreToolUse hook) |
| 4 | Compilation | Post-task | `pnpm build` succeeds (type errors, import errors caught) |
| 5 | Lint | Post-task | `pnpm lint` passes (style, unused imports, convention violations) |
| 6 | Format | Every Write/Edit | Auto-format on save (PostToolUse hook, skips .md files) |
| 7 | Test Infrastructure | Pre-build | Test helper files cataloged in `test-infrastructure.txt` |
| 8 | Acceptance Immutability | Every Write/Edit | Builder agents cannot modify `.acceptance.*` files |
| 9 | Pitch Integrity | Post-task | Pitch file SHA unchanged (requirements not silently altered) |
| 10 | Progress Sync | Post-task | `progress.json` matches actual git state |
| 11 | Worktree Integrity | Post-scope | No uncommitted changes, no files outside boundary modified |
| 12 | Report Validation | Post-task | Builder report is valid JSON with required fields |
| 13 | Acceptance Pass | Post-scope | All acceptance tests PASS |
| 14 | Verifier Review | Post-scope | Read-only verifier agent finds no blocking issues |
| 15 | Merge Clean | Post-wave | Worktree merges cleanly into build branch |
| 16 | Final Verification | Post-build | E2E and visual tests pass on merged result |

### Gate Categories

**Continuous gates** (3, 6, 8) fire on every file write via Claude Code hooks. They are zero-cost when passing — the hook exits immediately. They only consume tokens when they block.

**Per-task gates** (4, 5, 9, 10, 12) run after each builder task completes. The SubagentStop hook triggers these automatically.

**Per-scope gates** (1, 2, 7, 11, 13, 14) run at scope boundaries. The scope-builder orchestrates these.

**Per-wave/build gates** (15, 16) run after wave merge or final build completion. `auto-build.sh` orchestrates these.

## Wave Scheduler

The wave scheduler enables parallel scope execution for independent scopes within a pitch.

### Dependency DAG

Scopes declare dependencies in the pitch file:

```
### Scope 001: Database Schema — P0
**Depends On:** None

### Scope 002: Backend API — P0
**Depends On:** 001

### Scope 003: Frontend Components — P0
**Depends On:** 002

### Scope 004: Admin Panel — P1
**Depends On:** 001
```

The scheduler performs a topological sort to produce waves:

```
Wave 1: [001]           -- no dependencies
Wave 2: [002, 004]      -- both depend only on 001 (complete)
Wave 3: [003]           -- depends on 002 (complete after wave 2)
```

### Parallel Execution

Within a wave, each scope runs in its own:

- **`claude -p` session** — isolated context window, no cross-scope token pollution
- **git worktree** — isolated working directory, no file conflicts between parallel scopes
- **scope state directory** — isolated task specs, reports, and boundary files

After all scopes in a wave complete:

1. Each worktree is merged into the build branch.
2. Gate 15 (Merge Clean) verifies no conflicts.
3. The next wave starts from the merged state.

### Concurrency Limits

```json
{
  "concurrency": {
    "max_parallel": 2,
    "max_sessions": 20
  }
}
```

`max_parallel` controls how many `claude -p` sessions run simultaneously within a wave. `max_sessions` is a safety limit on total session count across the entire build (prevents runaway retries).

## Postal Service Pattern

BinaryOS uses disk-based coordination between agents. No agent holds another agent's state in memory. Communication happens through files on disk — hence "postal service."

### The Pattern

1. **Scope-builder** writes a task spec file to `{SCOPE_STATE_DIR}/task-{N}-spec.json`.
2. **Scope-builder** spawns a builder agent with a one-line prompt: `"Read {path}/task-{N}-spec.json and execute."` (~50 tokens)
3. **Builder agent** reads the spec, executes, writes a report to `{SCOPE_STATE_DIR}/task-{N}-report.json`.
4. **SubagentStop hook** validates the report (Gate 12) when the builder completes.
5. **Scope-builder** reads the report file and updates `progress.json`.

### Why Disk, Not Prompts

In v1.6, the scope-builder composed ~1-2K token delegation prompts containing the full task context. The builder's report was returned as conversation output, held in the scope-builder's context. Both directions accumulated tokens.

The postal service pattern reduces delegation to ~50 tokens (a file path) and report ingestion to a file read. The scope-builder's context stays lean — it never holds the full task context or the full report in its conversation history.

### File Contracts

**Task spec** (`task-{N}-spec.json`):
```json
{
  "task_number": 1,
  "description": "Implement the orders repository with findTrends method",
  "requirements": ["R-001", "R-002"],
  "boundary": ["apps/platform-api/src/orders/"],
  "worktree_path": "/tmp/binaryos-worktrees/pitch-name/scope-001",
  "report_path": "/tmp/binaryos-worktrees/pitch-name/scope-001/task-1-report.json",
  "delegation_template": "..."
}
```

**Task report** (`task-{N}-report.json`):
```json
{
  "requirements_addressed": ["R-001", "R-002"],
  "additional_behavior": "none",
  "files_changed": ["src/orders/infrastructure/repositories/starrocks-orders.repository.ts"],
  "commit_sha": "abc1234"
}
```

## Shape Up Adaptation for AI

BinaryOS maps Shape Up's three phases to AI agent workflows:

### /shape — Collaborative Problem Bounding

The human and AI work together to define the problem, sketch a solution, identify risks, and set appetite. The output is a pitch file — a shaped, de-risked problem statement with explicit boundaries.

Shape Up's "shaping" involves domain experts sketching at the right abstraction level — detailed enough to be buildable, abstract enough to leave room for builder judgment. In BinaryOS, the AI helps the human think through risks (Rabbit Holes), exclusions (No-Gos), and success criteria (Done When).

### /scope — Decomposition into Buildable Units

The AI reads the shaped pitch, explores the codebase, and decomposes the solution into scopes. Each scope has a boundary (which files it touches), requirements (what it must deliver), and acceptance criteria (how to verify it).

This phase replaces Shape Up's "betting table" — the human reviews the scopes and commits to building them. The `/scope` output is the contract between human intent and AI execution.

### /build — Autonomous Execution

The AI builds each scope autonomously. The orchestrator delegates to specialized sub-agents (backend builder, frontend builder, test-architect, verifier). The 16-gate system enforces quality mechanically. The human reviews the final merge request.

This phase replaces Shape Up's "building" phase, where a small team works autonomously within the bet. The key difference: in BinaryOS, "autonomous" means mechanically enforced — not "the AI does whatever it wants."

## Single Evolving Artifact

The pitch file (`.binaryos/pitches/{name}.md`) accumulates all three phases:

1. `/shape` creates the file with Problem, Appetite, Solution, Rabbit Holes, No-Gos, Done When.
2. `/scope` appends the Scopes section with boundaries, requirements, and acceptance criteria.
3. `/build` appends the Build Log with progress, decisions, cuts, and learnings.
4. Shipping appends the final record (date, branch, MR, summary).

Later phases append. They never modify earlier content. The pitch at any point is a complete, self-contained record of the feature from inception to delivery.

### Why Not Separate Files

Separate documents (scope.md, tasks.json, evidence.json) create state that can diverge. When the build crashes mid-scope, which file is the source of truth? With a single file, resume is a file read. The pitch is always consistent because there is only one file to be consistent with.

## Mechanical Enforcement vs. Instruction-Based

The core architectural decision: enforcement through shell hooks, not through prompt instructions.

| Mechanism | How It Works | Failure Mode |
|-----------|-------------|--------------|
| **Instruction** (CLAUDE.md, system prompt) | Model reads text, decides to comply | Model ignores, forgets, or reinterprets the instruction |
| **Hook** (PreToolUse, SubagentStop) | Shell script checks condition, exits 0 or 2 | Script bug (fixable, deterministic) |

Instructions are suggestions. Hooks are walls. BinaryOS uses instructions for guidance (coding conventions, architectural patterns) and hooks for enforcement (boundary compliance, test immutability, compilation).

The separation is deliberate: conventions belong in skills (`.claude/skills/`), enforcement belongs in hooks (`.claude/hooks/`). Mixing them — putting enforcement logic in CLAUDE.md — creates a system that works "most of the time," which is the same as a system that fails unpredictably.
