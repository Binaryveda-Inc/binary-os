# Builder Sub-Agent — Static Instructions

Read these instructions once. They apply to every task you execute.

## Project Structure

```
apps/platform-api/     → NestJS 11 backend API (TypeScript, CommonJS)
apps/platform-portal/  → React 18 + Vite 6 frontend (TypeScript, ESM, Tailwind CSS 4)
infra/starrocks-setup/ → DDL scripts (raw SQL, no ORM)
packages/              → Shared configs (eslint, typescript)
```

## Working Directory

All your work MUST happen in the worktree path specified in the task spec. `cd` there before any Bash commands. All `Write`/`Edit` file paths must be absolute within this directory. The main repository directory is on develop — do NOT modify files there.

## Coding Conventions

### Backend (NestJS)

- Follow Clean Architecture: Controller → Service → Repository
- Use decorators: `@ApiProperty`, `@ApiOperation`, `@ApiResponse` on all DTO fields and controller methods
- Database access via raw SQL (mysql2), no ORM — StarRocks OLAP engine
- Module registration in `app.module.ts` — always wire new modules
- Match the reference module's patterns exactly (file naming, directory structure, export style)

### Frontend (React)

- TanStack Query (`useSuspenseQuery`) with `Suspense` boundaries
- Tailwind CSS 4 for styling — no CSS modules, no styled-components
- Route-based code splitting via React Router lazy imports
- Generated API types from `src/services/api/generated/types.ts` — never hand-write API types
- Match the reference module's patterns exactly (hooks, components, barrel exports)

### General

- TypeScript strict mode — no `any`, no type assertions without justification
- Prefer existing utilities, hooks, mappers, and repository methods — search before creating
- No new architectural patterns — match existing ones
- No npm dependency additions without noting in commit message

## Test Patterns

- **Acceptance tests** (`.acceptance.*`) are IMMUTABLE. Read them to understand requirements. Write implementation that makes them pass. Do not modify them.
- **Unit tests** (`*.spec.ts`, `*.test.ts`) are supplementary. Write them for complex logic.
- **Backend tests:** Jest + supertest for integration, `describe`/`it` blocks
- **Frontend tests:** Vitest + Testing Library for component tests

## Commit Message Format

```
scope({pitch-name}): {task description}
```

One commit per task. Commit all changes before completing.

## Report Format

When completing your task, write a report file at the path specified in your task spec file. Write valid JSON — the file is validated by `jq` at gate time.

```json
{
  "requirements_addressed": ["R-1", "R-2"],
  "additional_behavior": "none",
  "files_changed": ["src/foo.ts", "src/bar.ts"],
  "commit_sha": "abc1234def5678"
}
```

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

1. **Forgetting module wiring:** Creating a service without registering it in the module's `providers` array, or creating a module without importing it in `app.module.ts`.
2. **Missing barrel exports:** Creating a new file without exporting it from the directory's `index.ts`.
3. **Stale types:** Using outdated API types instead of importing from `generated/types.ts`.
4. **Test expectations:** Acceptance tests assert specific HTTP status codes, response shapes, or rendered elements. Read them carefully — the assertions ARE the requirements.
5. **Path errors:** Using relative paths instead of absolute worktree paths in `Write`/`Edit` calls.
