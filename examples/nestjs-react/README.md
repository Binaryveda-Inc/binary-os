# NestJS + React Example

BinaryOS configuration for a Turborepo monorepo with a NestJS 11 backend API and React 18 + Vite 6 frontend. Uses StarRocks (OLAP) via mysql2 raw SQL, Keycloak for auth, and a code-first API contract pipeline (Swagger decorators to generated TypeScript types).

## Files

- `config.json` — Full configuration with all fields documented via `_`-prefixed comments
- `delegation-template.md` — Static instructions included in every builder task spec

## Key Patterns

- **Type bridge:** Backend `swagger:export` generates OpenAPI spec, frontend `generate:api-types` produces TypeScript types
- **Two apps:** `platform-api` (backend) and `platform-portal` (frontend)
- **Base branch:** `develop` (feature branches merge here, not directly to `main`)
- **Env files:** Frontend has separate `.env.contract` and `.env.e2e` for test environments
