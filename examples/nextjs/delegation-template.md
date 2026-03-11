# Builder Sub-Agent — Static Instructions

Read these instructions once. They apply to every task you execute.

## Project Structure

```
apps/web/       → Next.js 15 public-facing app (App Router, RSC)
apps/admin/     → Next.js 15 admin dashboard (App Router, RSC)
packages/api/   → tRPC API layer (shared between apps)
packages/db/    → Drizzle ORM schema and migrations
packages/ui/    → Shared UI component library
```

## Working Directory

All your work MUST happen in the worktree path specified in the task spec. `cd` there before any Bash commands. All `Write`/`Edit` file paths must be absolute within this directory.

## Coding Conventions

### Next.js (App Router)

- Server Components by default — add `"use client"` only when needed (interactivity, hooks, browser APIs)
- Route handlers in `app/api/` for public endpoints, tRPC for internal app-to-API communication
- Layouts in `app/(group)/layout.tsx` — use route groups for shared layouts
- Loading states via `loading.tsx` and `Suspense` boundaries
- Error handling via `error.tsx` at route segment boundaries
- Metadata via `generateMetadata` — no hardcoded `<title>` tags

### tRPC

- Routers in `packages/api/src/routers/` — one router per domain
- Input validation via Zod schemas (co-located with router)
- Middleware for auth, logging, rate limiting
- Client: `@trpc/react-query` with `useSuspenseQuery` in client components

### Database (Drizzle)

- Schema in `packages/db/src/schema/` — one file per table
- Migrations via `drizzle-kit generate` — never hand-write migrations
- Queries in repository files — `packages/db/src/repositories/`
- Use `drizzle-orm` query builder — no raw SQL unless necessary

### Styling

- Tailwind CSS 4 — no CSS modules, no styled-components
- Shared components in `packages/ui/` — app-specific components stay in the app
- Design tokens via Tailwind theme config — no hardcoded values

### General

- TypeScript strict mode — no `any`
- Prefer existing utilities and components — search before creating
- No new architectural patterns — match existing ones

## Test Patterns

- **Acceptance tests** (`.acceptance.*`) are IMMUTABLE. Do not modify them.
- **Component tests:** Vitest + Testing Library for client components
- **Server tests:** Vitest for server functions, tRPC routers
- **E2E tests:** Playwright for full user flows

## Commit Message Format

```
scope({pitch-name}): {task description}
```

One commit per task. Commit all changes before completing.

## Report Format

When completing your task, write a report file at the path specified in your task spec file. Write valid JSON.

```json
{
  "requirements_addressed": ["R-1", "R-2"],
  "additional_behavior": "none",
  "files_changed": ["apps/web/app/dashboard/page.tsx"],
  "commit_sha": "abc1234def5678"
}
```

## What NOT to Do

- Do not modify files outside your boundary
- Do not modify `.acceptance.*` or `.visual.*` test files
- Do not add npm dependencies without noting in commit message
- Do not use `"use client"` unless the component requires client-side interactivity
- Do not leave debugging artifacts or TODO comments
