# BinaryOS: Genesis

The origin story, design philosophy, and path to v3.0.

**Audience:** A senior engineer joining the project who needs to understand the system's DNA.

---

## 1. The Problem

AI agents can write code. That was never the hard part. The hard part is making them write the _right_ code — code that solves the stated problem, stays within declared boundaries, compiles, passes tests, follows conventions, and does not silently expand scope or introduce regressions.

Without orchestration, AI-driven development produces:

- **Non-deterministic outputs.** The same prompt yields different implementations across sessions. No two runs agree on file structure, naming, or architectural patterns. The codebase drifts with every interaction.
- **No quality gates.** The agent decides it is "done" based on its own judgment — an AI reviewing its own work with no objective pass/fail criteria. Code that compiles is not code that works. Code that the agent _says_ passes tests is not code where the tests actually verify requirements.
- **No state management.** When a session crashes or exhausts its context window, all progress evaporates. There is no resume point, no checkpoint, no record of what was completed. The next session starts from scratch or, worse, from a corrupted half-state.
- **No traceability.** Requirements flow in as natural language. Code flows out as committed diffs. The mapping between the two is entirely in the agent's ephemeral context. No human can audit which requirement each line of code serves, because that connection was never recorded.
- **No test integrity.** When the same agent writes both implementation and tests, every test is inherently tautological — it verifies "the code does what the code does," not "the code does what the requirements say." Empty assertions, over-mocking, snapshot tautologies, and coverage gaming are all undetectable without structural separation of test authorship.

This is the chaos of "just let the AI code." It works for throwaway scripts. It does not work for production software where quality, traceability, and predictability are non-negotiable.

---

## 2. The Inspiration

[Shape Up](https://basecamp.com/shapeup) is Basecamp's product development methodology. It replaces the sprint treadmill with a deliberate three-phase cycle: **shape** the problem (bound it, de-risk it, sketch a solution at the right abstraction), **bet** on it (commit a fixed appetite of time), and **build** autonomously within the bet. Work is constrained by appetite, not scope — if something does not fit, you cut scope, you do not extend the timeline.

BinaryOS adapts Shape Up for AI agent workflows. The phases map directly, but the actors are different:

| Shape Up (Human Teams)                     | BinaryOS (AI Agents)                                                                 |
| ------------------------------------------ | ------------------------------------------------------------------------------------ |
| Designers shape on whiteboards             | Human + AI shape collaboratively via `/shape`                                        |
| Managers bet on pitches in a betting table | Human says `/build {pitch}` — that IS the bet                                        |
| Teams of 2-3 build autonomously            | An orchestrator delegates to specialized sub-agents                                  |
| Managers review work weekly                | Shell hooks enforce mechanically; human reviews the final MR                         |
| Hill charts track progress                 | Acceptance test pass/fail rates track progress                                       |
| Scope is cut under pressure                | Requirements Authority (NON-NEGOTIABLE vs FLEXIBLE) gives explicit permission to cut |

The key adaptations:

- **Sprint cycles become scoped builds.** A pitch has a fixed appetite and explicit scope boundaries. There is no backlog grooming, no story pointing, no velocity tracking.
- **The betting table becomes a single command.** When the human types `/build {pitch-name}`, they are committing their bet. The system takes over from there.
- **Hill charts become acceptance test verification.** Shape Up tracks progress as "uphill" (figuring out the approach) and "downhill" (executing the known approach). BinaryOS tracks it as test pass/fail — a scope at hill position 100 has all acceptance tests passing.
- **Scope cutting is mechanical, not political.** Requirements Authority classification (NON-NEGOTIABLE vs FLEXIBLE) is assigned during `/scope`. When a build runs into pressure, the orchestrator cuts FLEXIBLE items first — without asking the human. This single mechanism prevents 90%+ of scope creep.

---

## 3. v1.0: First Principles

BinaryOS was built on five foundational decisions. Each rejected a simpler alternative and accepted a cost. These decisions define the system's DNA.

### Single Evolving Artifact

The pitch file (`.binaryos/pitches/{name}.md`) is the only artifact that matters. It flows through the entire lifecycle — `/shape` creates it, `/scope` appends scope definitions, `/build` appends the Build Log, and shipping appends the final record. Each phase adds sections; later phases never remove earlier content.

**What this rejects:** Separate scope documents, task files, evidence JSON, cycle directories. These create state that can fall out of sync. With a single file, resume is a file read, not a directory scan. The pitch at any point in its lifecycle is a complete record of decisions, cuts, and progress.

**The cost:** The file grows large. For Build 001, the pitch file reached ~42,910 bytes (~10.7K tokens) by build time. But a single large file with guaranteed consistency beats five small files with divergence risk.

**Connected to Principle 2** ("Guard against bloat") and **Principle 4** ("Do not complect"). One concern — the pitch — in one place. Zero state divergence.

### Mechanical Enforcement

Shell hooks with `exit 2` block operations deterministically. CLAUDE.md is suggestive — the model reads it, weighs it, and may ignore it. Hooks are deterministic — `exit 2` blocks the tool call with no negotiation.

**What this rejects:** Instruction-based enforcement. Telling an AI agent "do not edit files outside this boundary" is a suggestion. A PreToolUse hook that checks the file path against `boundary.txt` and exits 2 on mismatch is a wall.

**The cost:** Hooks add complexity. BinaryOS v1.6 has 10 scripts participating in the `/build` workflow, plus 16 verification gates (distinct from the 16 tasks executed). Each hook must handle edge cases (missing jq, empty boundary files, worktree path resolution). The maintenance burden is real.

**Connected to Principle 6** ("Do the right thing"). Hooks enforce correctness mechanically. They cannot be charmed, confused, or pressured into allowing violations.

### Adversarial Testing

A test-architect agent writes failing acceptance tests _before_ the builder implements features. The builder makes the tests pass. Tests are immutable once scaffolded — Gate 8 (Acceptance Immutability) mechanically blocks any modification to `.acceptance.*` files by builder agents.

**What this rejects:** Single-author test+implementation, which is inherently tautological. When the same agent writes both the test and the code, every test verifies "the code does what the code does," not "the code does what the requirements say."

**The design:** Separation of authorship plus immutability. The test-architect reads requirements and writes tests that encode expected behavior. The builder reads tests and writes code that satisfies them. Neither can see the other's context. Gate 1 (Red Gate) verifies all tests fail before the builder runs. Gate 13 (Acceptance Pass) verifies all tests pass after.

**Connected to Principle 9** ("Craftsman attention to detail"). Edge cases handled. Requirements verified. No shortcuts on correctness.

### Deterministic State

All state lives on disk: the pitch file, git branches, and the `.build-state/` directory. On resume, `/build {pitch-name}` reads the pitch file and reconstructs progress from the Build Log, git log, and SHA comparisons.

**What this rejects:** In-memory state, database-backed state, conversation-based state. LLM context windows are ephemeral — sessions crash, context exhausts, conversations compress. Any state held only in the conversation is state that will be lost.

**The mechanism:** Three complementary stores — the pitch file (requirements, scopes, Build Log), the build-state directory (boundary files, SHA checkpoints, test infrastructure manifests), and the git branch (committed code). Multi-session continuity is a file read, not a reconstruction guess.

**Connected to Principle 1** ("Build only what is needed") and **Principle 8** ("Protect the repository"). State is minimal, durable, and anchored to the filesystem.

### Human-AI Collaboration

The human shapes and scopes (providing judgment, context, and risk assessment). The AI builds (executing autonomously within the scoped boundaries). The human reviews the final merge request.

**What this rejects:** Fully autonomous AI (the agent decides what to build) and fully manual development (the human writes every line). BinaryOS occupies the middle: the human provides intent and boundaries, the AI executes within them.

**Connected to Principle 7** ("Think hard, decide quick"). The human thinks hard during `/shape` and `/scope`. The AI decides quick during `/build`.

---

## 4. v1.6: Production Validated

Build 001 (Refunds Dashboard — Chart 1) was the first production feature shipped through BinaryOS. The results validated the core thesis.

### The Numbers

| Metric           | Result                                                                                             |
| ---------------- | -------------------------------------------------------------------------------------------------- |
| Acceptance tests | 34/34 passing                                                                                      |
| Scope cuts       | 0 (no FLEXIBLE items cut)                                                                          |
| Scopes completed | 5 of 5                                                                                             |
| Tasks executed   | 16 (14 planned + 2 runtime additions)                                                              |
| Complexity       | Ambitious (21+ files, 4+ modules, architectural decisions)                                         |

### What Worked

**Mechanical enforcement caught real issues.** Boundary enforcement blocked sub-agents from editing files outside their declared scope. Gate 8 (Acceptance Immutability) prevented builders from modifying acceptance test files. Gate 10 (Pitch Integrity) ensured scope requirements were not silently altered during building.

**The single-artifact pattern enabled clean resume.** When sessions crashed or exhausted context, `/build {pitch-name}` re-read the pitch file, parsed the Build Log, and continued from exactly where it left off. No manual state reconstruction.

**Requirements Authority prevented scope creep.** Every requirement was classified as NON-NEGOTIABLE or FLEXIBLE during `/scope`. The builder knew exactly what could be cut and what could not. Result: zero cuts needed across all 5 scopes.

---

## 5. The Performance Crisis

Build 001 shipped successfully. But the token audit that followed revealed a systemic efficiency problem.

### The Diagnosis

A 5-scope, 16-task pitch consumed ~227K tokens in the orchestrator's context window. With a 60% threshold on 200K context (= 120K usable), this required 2-3 mid-build session restarts. The token audit found **42-76% of those tokens were waste or redundancy**.

The root cause: the orchestrator was simultaneously a planner, dispatcher, governor, bookkeeper, and verifier. Each role accumulated tokens. The restart loop (`auto-build.sh`) was a patch for this architectural overload.

### The Verdict

The fix was not a better restart loop. The fix was an orchestrator that stays lean within a single scope — and a loop that restarts cleanly at scope boundaries by design, not by pressure.

---

## 6. v3.0: Greenfield Redesign

### Why Greenfield, Not Incremental

The workflow architecture audit identified structural issues that could not be fixed incrementally:

- **10 scripts** participating in the `/build` workflow, with overlapping concerns and double-firing hooks.
- **Triple-enforcement gates** (same verification running in SubagentStop AND post-scope AND final verification) wasting tokens on redundant checks.
- **Missing parallelism.** Independent scopes within a pitch executed sequentially because no isolation mechanism existed for parallel scope execution.
- **Context measurement infrastructure** — a five-component system built to manage a problem that scope-per-session eliminates entirely.
- **The orchestrator as everything.** Planner, dispatcher, governor, bookkeeper, and verifier — five roles in one context window. Separation of concerns was violated at the architectural level.

### The 10 Changes

BinaryOS v3.0 absorbs the complete speedup plan, comprising 10 changes across 6 implementation phases:

| #   | Change                                           | One-line Description                                                                                                 |
| --- | ------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------- |
| 1   | Silence the Noise                                | Suppress verbose gate output on success; fix SubagentStop double-firing; filter .md files from PostToolUse formatter |
| 2   | Stop Re-Reading                                  | Targeted pitch reads (header + current scope only); skip redundant post-scope builds                                 |
| 3   | Fix Build Log Editing                            | Replace quadratic Edit overhead with machine-readable `progress.json` + jq updates                                   |
| 4   | Explore-to-Disk + Partial Pre-Computation        | Move deterministic metadata to `/scope`; redirect Explore output to JSON files on disk                               |
| 5   | Disk-Based Task Specs (Postal Service Pattern)   | Full task context in files on disk; one-line dispatch prompt (~50 tokens vs ~1-2K)                                   |
| 6   | Subagent Reports to Disk + Governance as Hook    | Strict KEY=value reports; mechanical governance via SubagentStop gate (shell, not LLM)                               |
| 7   | Deterministic Scope-Per-Session                  | One scope per `claude -p` invocation; `auto-build.sh` loops by design, not by pressure                               |
| 8   | Autonomous Test Server Lifecycle                 | `start_test_servers` / `stop_test_servers` functions; no more "E2E GATE SKIPPED" false greens                        |
| 9   | Wave-Based Scope Parallelism                     | Topological sort of scope DAG; parallel `claude -p` processes with per-scope worktree isolation                      |
| 10  | Fix Gate 11 (Worktree Integrity) False Positives | Baseline-delta comparison eliminates false positives from pre-existing dirty files                                   |

---

## 7. Core Philosophy

Five non-negotiable principles carry forward from v1.0 through v3.0. These are the system's invariants — the things that do not change regardless of implementation version.

### Deterministic State Management

All state lives on disk. The pitch file, `progress.json`, git branches, and `.build-state/` directory are the only sources of truth. No state is held exclusively in conversation memory. Any session can crash at any point, and a new session can reconstruct the full picture from disk alone.

### Mechanical Enforcement

Shell hooks with `exit 2` enforce critical invariants. Boundary compliance, test immutability, pitch integrity, compilation, and lint are all verified mechanically. The enforcement layer is deterministic — same violation, same block, every time. The model's judgment is not consulted for enforcement decisions.

### Adversarial Testing

Separation of test authorship from implementation authorship. The test-architect writes tests that encode requirements. The builder writes code that satisfies tests. Tests are immutable once scaffolded. This eliminates the fundamental tautology of single-author test+implementation.

### Single Evolving Artifact

One pitch file accumulates all phases. No separate scope documents, task files, evidence JSON, or cycle directories. The pitch at any point is a complete record. Later phases append; they never modify earlier content.

### Human-AI Collaboration

The human provides intent, judgment, and risk assessment during shaping and scoping. The AI provides execution speed and consistency during building. The handoff is clean: once `/build` starts, the system is autonomous until the final MR review. The human does not micro-manage tasks, approve intermediate steps, or provide runtime guidance.

---

## 8. What v3.0 Is Not

Explicit non-goals, stated upfront to prevent scope drift in the redesign:

- **Not a general-purpose CI/CD system.** BinaryOS orchestrates AI-driven feature development within a specific methodology (Shape Up). It does not replace GitHub Actions, GitLab CI, or any deployment pipeline. The output of BinaryOS is a merge request; what happens after merge is outside its scope.

- **Not a replacement for git workflows.** BinaryOS creates branches, commits, and merge requests using standard git operations. It does not introduce a custom VCS, a shadow commit history, or any abstraction over git. The branch is the branch. The diff is the diff.

- **Not an IDE plugin.** BinaryOS runs as a set of Claude Code skills and shell hooks. There is no VS Code extension, no JetBrains plugin, no web UI. The interface is the terminal.

- **Not agent-agnostic.** BinaryOS v3.0 is built for Claude Code. It uses Claude Code's hook system (PreToolUse, SubagentStop, StatusLine), Claude Code's sub-agent architecture (the Agent tool), and Claude Code's skill system (SKILL.md files). Porting to other AI coding agents is a future direction but requires solving hook portability.

- **Not backward-compatible with v1.6 state files.** The `.build-state/` directory structure, `progress.json` format, and `auto-build.sh` interface all change in v3.0. Pitches in progress on v1.6 must complete before upgrading. There is no migration tool and no hybrid mode. This is a clean break.
