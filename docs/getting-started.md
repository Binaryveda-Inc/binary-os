# Getting Started

This guide walks you through installing BinaryOS, initializing it in a project, and shipping your first feature.

## Prerequisites

| Tool | Version | Why |
|------|---------|-----|
| Node.js | >= 18 | Runtime for the CLI and hook scripts |
| jq | any | JSON processing in shell hooks and `auto-build.sh` |
| Claude Code | latest | AI agent runtime — BinaryOS orchestrates Claude Code sessions |
| git | >= 2.30 | Worktree support for parallel scope execution |

Verify your environment:

```bash
node --version    # v18.0.0+
jq --version      # jq-1.6+
claude --version   # Claude Code installed
git --version      # git 2.30+
```

## Initialize

Run the init command in your project root:

```bash
npx binaryos init
```

This creates:

| Path | Purpose |
|------|---------|
| `.binaryos/config.json` | Build configuration — apps, models, quality thresholds |
| `.binaryos/pitches/` | Pitch files (the single evolving artifact) |
| `.binaryos/build-state/` | Runtime state directory (gitignored) |
| `.binaryos/scripts/` | Build automation scripts (auto-build, pre-build gates) |
| `.claude/agents/` | Agent skeletons (scope-builder, backend, frontend, etc.) |
| `.claude/hooks/` | Shell hooks for mechanical enforcement |
| `.claude/settings.json` | Hook wiring merged from the framework template |

The init command detects your project structure and pre-populates `config.json` with sensible defaults. Review it and adjust:

```bash
# Open the config and set your apps, base branch, and model preferences
$EDITOR .binaryos/config.json
```

## Phase 1: Shape (`/shape`)

Shaping is collaborative. You describe the problem; Claude helps you bound it, identify risks, and sketch a solution.

Start a Claude Code session and type:

```
/shape
```

Claude will guide you through:

1. **Problem statement** — What is broken, for whom, why now.
2. **Appetite** — Priority, attention level, complexity estimate.
3. **Solution sketch** — Breadboard, fat marker sketch, UX flow.
4. **Rabbit holes** — Risks identified and patched, cut, or bounded.
5. **No-gos** — What is explicitly excluded.
6. **Done when** — Primary success criterion and measurable indicators.

The output is a pitch file at `.binaryos/pitches/{name}.md`. This file is the single source of truth for the entire feature lifecycle.

## Phase 2: Scope (`/scope`)

Scoping decomposes the shaped pitch into buildable units. Each scope has boundaries, requirements, and acceptance criteria.

```
/scope {pitch-name}
```

Claude reads the pitch, explores the codebase, and produces:

- **Scope definitions** appended to the pitch file
- **Build order** (dependency DAG between scopes)
- **Requirements table** with R-IDs and NON-NEGOTIABLE/FLEXIBLE classification
- **Boundary declarations** (which files each scope may touch)
- **Acceptance criteria** with @tags for test strategy selection

Review the scopes carefully. This is your last opportunity to adjust boundaries, cut scope, or re-prioritize requirements before autonomous building begins.

## Phase 3: Build (`/build` or `/auto-build`)

### Manual (single scope)

```
/build {pitch-name}
```

This builds scopes sequentially in a single Claude session. Suitable for small pitches (1-2 scopes).

### Automated (recommended)

```bash
bash .binaryos/scripts/auto-build.sh {pitch-name}
```

`auto-build.sh` is the production build runner:

1. Reads the pitch file and `progress.json`.
2. Computes the scope dependency DAG (topological sort).
3. Groups independent scopes into waves.
4. For each wave, launches parallel `claude -p` sessions (one per scope).
5. Each scope runs in an isolated git worktree.
6. After all scopes in a wave complete, merges results and advances to the next wave.
7. Runs final verification (E2E, visual tests) after the last wave.

Monitor progress:

```bash
# Check build state
cat .binaryos/build-state/progress.json | jq .

# Watch auto-build output
tail -f .binaryos/build-state/auto-build.log
```

## Adding Domain Skills

BinaryOS ships with generic agent skeletons. You add domain knowledge through skills.

Create a skill directory:

```bash
mkdir -p .claude/skills/my-backend-conventions
```

Write a `SKILL.md`:

```markdown
# My Backend Conventions

## Module Structure
...

## Naming Conventions
...
```

Wire it to agents by adding the skill name to the agent's `skills:` array in its frontmatter:

```yaml
---
name: backend
skills:
  - my-backend-conventions
---
```

See [custom-skills.md](custom-skills.md) for the full guide.

## What Happens During a Build

Each scope goes through these phases:

1. **Initialize** — Parse scope, write markers, read config.
2. **Plan** — Explore codebase, create task specs, write boundary file.
3. **Test scaffold** — test-architect writes failing acceptance tests.
4. **Pre-build gates** — Verify tests fail (Red Gate), boundary valid, pitch intact.
5. **Execute** — Builder agents implement tasks, committing after each.
6. **Verify** — Static checks, verifier review, acceptance test pass confirmation.
7. **Simplify** (optional) — Post-scope cleanup agent reduces unnecessary complexity.

The 16-gate system enforces quality mechanically at each transition. See [architecture.md](architecture.md) for the full gate table.

## Next Steps

- [architecture.md](architecture.md) — Understand the 16-gate system and wave scheduler
- [configuration.md](configuration.md) — Full config.json reference
- [custom-skills.md](custom-skills.md) — Create domain-specific conventions
- [custom-agents.md](custom-agents.md) — Add agents for non-standard stacks
