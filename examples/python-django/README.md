# Python Django Example

BinaryOS configuration for a Django REST Framework backend with a separate frontend app. Demonstrates custom agent usage — the `python` agent replaces the generic `backend` agent.

## Files

- `config.json` — Configuration with custom `python` agent assignment
- `delegation-template.md` — Django/DRF coding conventions for builder agents

## Key Patterns

- **Custom agent:** The API uses `"agent": "python"` instead of the default backend agent
- **Service layer:** Views delegate to services — business logic stays framework-independent
- **Type bridge:** Backend generates OpenAPI spec via drf-spectacular, frontend generates TypeScript types
- **Higher coverage:** 85% threshold (Django service layer is easy to unit test)
- **Fast startup:** 30s server startup timeout (Django starts quickly)

## Required Agent

Create `.claude/agents/python.md` with `skills: [python-conventions, django-conventions]` and add "python" to the SubagentStop matcher in `.claude/settings.json`.
