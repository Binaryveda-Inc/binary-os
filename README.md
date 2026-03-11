# BinaryOS

BinaryOS is an AI build orchestration framework for Claude Code. It adapts [Shape Up](https://basecamp.com/shapeup) methodology -- shaping problems collaboratively, scoping them into bounded units, and building autonomously with mechanical quality enforcement -- to produce production-grade features through AI agents. A 16-gate verification system, adversarial testing (separate test author from implementer), and disk-based state management ensure that every shipped feature is traceable, boundary-compliant, and tested against requirements rather than implementation.

## Quick Start

```bash
npx binaryos init
```

This creates the `.binaryos/` and `.claude/` directories in your project with configuration, agents, hooks, and templates.

## The Three Phases

### /shape -- Collaborative Problem Bounding

You describe the problem. Claude helps you bound it, identify risks, and sketch a solution. The output is a pitch file -- a shaped, de-risked problem statement with explicit boundaries and success criteria.

```
/shape
```

### /scope -- Decomposition into Buildable Units

Claude reads the shaped pitch, explores your codebase, and decomposes the solution into scopes. Each scope has a boundary (which files it touches), requirements (with NON-NEGOTIABLE/FLEXIBLE classification), and tagged acceptance criteria.

```
/scope {pitch-name}
```

### /build -- Autonomous Execution

The orchestrator delegates to specialized sub-agents (backend, frontend, test-architect, verifier). Shell hooks enforce boundaries, test immutability, compilation, and lint mechanically. Independent scopes run in parallel via git worktrees.

```bash
# Single scope (interactive)
/build {pitch-name}

# Full build (automated, parallel)
bash .binaryos/scripts/auto-build.sh {pitch-name}
```

## Documentation

- [Getting Started](docs/getting-started.md) -- Prerequisites, init, first build
- [Architecture](docs/architecture.md) -- 16-gate system, wave scheduler, postal service pattern
- [Configuration](docs/configuration.md) -- Full config.json schema reference
- [Custom Skills](docs/custom-skills.md) -- Encoding domain conventions
- [Custom Agents](docs/custom-agents.md) -- Agents for non-standard stacks
- [Upgrading](docs/upgrading.md) -- Version migration guide

## Examples

| Stack | Description |
|-------|-------------|
| [nestjs-react](examples/nestjs-react/) | Turborepo monorepo, NestJS + React, StarRocks, code-first API contract |
| [flutter](examples/flutter/) | Flutter mobile app with custom agent, Riverpod, go_router |
| [nextjs](examples/nextjs/) | Next.js 15 App Router monorepo, tRPC, Drizzle ORM |
| [python-django](examples/python-django/) | Django REST Framework with service layer, custom Python agent |

## How It Works

1. **Shaping** produces a pitch file -- the single evolving artifact that accumulates all phases.
2. **Scoping** appends scope definitions with boundaries, requirements, and acceptance criteria.
3. **Building** executes scopes through a 16-gate verification pipeline:
   - Test-architect writes failing acceptance tests (adversarial -- separate from implementer)
   - Builder agents implement within declared boundaries (enforced by shell hooks)
   - Gates verify compilation, lint, test pass, boundary compliance, and worktree integrity
   - Independent scopes run in parallel via wave scheduling
4. The output is a merge request. What happens after merge is outside BinaryOS scope.

## Credits

BinaryOS adapts [Shape Up](https://basecamp.com/shapeup) by Ryan Singer (Basecamp) for AI agent workflows. The core methodology -- shaping, betting, building with fixed appetite -- is theirs. The mechanical enforcement, adversarial testing, and agent orchestration are the BinaryOS contribution.

## License

[Apache License 2.0](LICENSE) -- Copyright 2026 Binaryveda Inc.
