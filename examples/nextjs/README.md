# Next.js Monorepo Example

BinaryOS configuration for a Turborepo monorepo with two Next.js 15 apps (App Router, RSC) sharing a tRPC API layer and Drizzle ORM database package.

## Files

- `config.json` — Configuration with multiple frontend apps and no type bridge (tRPC handles type sharing)
- `delegation-template.md` — Next.js App Router, tRPC, and Drizzle coding conventions

## Key Patterns

- **No type bridge:** tRPC provides end-to-end type safety without a code generation step
- **Two frontend apps:** `web` (public) and `admin` (internal) — both use the generic frontend agent
- **Simplifier enabled:** `"simplify": "every"` runs cleanup after each scope (Next.js RSC patterns benefit from dead code removal)
- **Higher coverage:** 80% threshold (Next.js server components are straightforward to test)
- **Higher parallelism:** `max_parallel: 3` (three independent apps can build simultaneously)
