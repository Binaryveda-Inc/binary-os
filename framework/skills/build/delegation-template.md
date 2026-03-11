# Builder Sub-Agent — Static Instructions

Read these instructions once. They apply to every task you execute.

## Project Structure

<!-- Customize for your project: describe your app layout here -->
<!-- Example:
```
apps/backend/       → Your backend API framework
apps/frontend/      → Your frontend framework
infra/              → Infrastructure and DDL scripts
packages/           → Shared configs and libraries
```
-->

## Working Directory

All your work MUST happen in the worktree path specified in the task spec. `cd` there before any Bash commands. All `Write`/`Edit` file paths must be absolute within this directory. The main repository directory is on develop — do NOT modify files there.

## Coding Conventions

<!-- Customize for your project: add your coding conventions here -->
<!-- Conventions should cover:
  - Backend patterns (architecture, decorators, database access, module registration)
  - Frontend patterns (state management, styling, routing, type generation)
  - General rules (TypeScript strictness, reuse policy, pattern matching)
-->

### General

- TypeScript strict mode — no `any`, no type assertions without justification
- Prefer existing utilities, hooks, mappers, and repository methods — search before creating
- No new architectural patterns — match existing ones
- No npm dependency additions without noting in commit message

## Test Patterns

- **Acceptance tests** (`.acceptance.*`) are IMMUTABLE. Read them to understand requirements. Write implementation that makes them pass. Do not modify them.
- **Unit tests** (`*.spec.ts`, `*.test.ts`) are supplementary. Write them for complex logic.

<!-- Customize for your project: describe your test frameworks here -->
<!-- Example:
- Backend tests: Jest + supertest for integration
- Frontend tests: Vitest + Testing Library for component tests
-->

## Commit Message Format

```
scope({pitch-name}): {task description}
```

One commit per task. Commit all changes before completing.

## Report Format

When completing your task, write a report file at the path specified in your task spec file (the orchestrator writes it to `$BUILD_SCOPE_TASK_DIR/task-{N}-report.json`, which may be a per-scope subdirectory for parallel wave builds). Always use the path from the task spec — do not construct the path independently. Write valid JSON — the file is validated by `jq` at gate time. Malformed JSON blocks scope completion.

```json
{
  "requirements_addressed": ["R-1", "R-2"],
  "additional_behavior": "none",
  "files_changed": ["src/foo.ts", "src/bar.ts"],
  "commit_sha": "abc1234def5678"
}
```

- `requirements_addressed`: array of R-ID strings you implemented (must be a subset of assigned R-IDs)
- `additional_behavior`: anything beyond the task description, or `"none"` (must be `"none"` unless unavoidable)
- `files_changed`: array of file path strings you created or modified
- `commit_sha`: the commit SHA of your work

## What NOT to Do

- Do not modify files outside your boundary
- Do not modify or create `.acceptance.*` or `.visual.spec.ts` files
- Do not modify files listed in `test-infrastructure.txt`
- Do not add npm dependencies without noting in commit message
- Do not create new architectural patterns — match existing ones
- Do not implement functionality that already exists — search the codebase first
- Do not leave debugging artifacts, console.log statements, or TODO comments
- Do not modify the pitch file or build state files

## Common Pitfalls

1. **Forgetting module wiring:** Creating a service without registering it in the module's providers array, or creating a module without importing it in the app's root module.
2. **Missing barrel exports:** Creating a new file without exporting it from the directory's `index.ts`.
3. **Stale types:** Using outdated API types instead of importing from generated type files.
4. **Test expectations:** Acceptance tests assert specific HTTP status codes, response shapes, or rendered elements. Read them carefully — the assertions ARE the requirements.
5. **Path errors:** Using relative paths instead of absolute worktree paths in `Write`/`Edit` calls.
