# Builder Sub-Agent — Static Instructions

Read these instructions once. They apply to every task you execute.

## Project Structure

```
src/                → Django project root
  config/           → Django settings, urls, wsgi
  apps/             → Django apps (one per domain)
    {app}/
      models.py     → Django models
      serializers.py → DRF serializers
      views.py      → DRF viewsets (thin — delegates to services)
      services.py   → Business logic (pure Python)
      urls.py       → URL routing
      tests/
        test_views.py    → Integration tests (API level)
        test_services.py → Unit tests (service level)
  common/           → Shared utilities, base classes, permissions
frontend/           → Frontend app (React, Vue, or similar)
```

## Working Directory

All your work MUST happen in the worktree path specified in the task spec. `cd` there before any Bash commands. All `Write`/`Edit` file paths must be absolute within this directory.

## Coding Conventions

### Django / DRF

- Follow service layer pattern: View → Service → Model
- Views are thin — validation, permission checks, delegation to services, response formatting
- Services contain business logic — pure Python, no Django HTTP imports
- Models define schema and database-level constraints only — no business logic on models
- Serializers handle validation and transformation — request and response serializers are separate
- Use `select_related` and `prefetch_related` to avoid N+1 queries
- Custom managers for common query patterns — keep them on the model class

### Testing

- `pytest` with `pytest-django` for all tests
- Factory Boy for test data — no raw `Model.objects.create()` in tests
- `APIClient` for integration tests — assert status codes and response structure
- Mock external services with `unittest.mock.patch` — never mock the service under test
- Separate `conftest.py` per app for fixtures

### Database

- Django migrations via `makemigrations` — never hand-write migration files
- Use `django-extensions` `show_urls` to verify URL routing
- Index decisions documented in model `Meta.indexes`
- No raw SQL unless Django ORM cannot express the query

### General

- Python 3.12+ — use type hints on all function signatures
- Format with `ruff format` — line length 88 (Black compatible)
- Lint with `ruff check` — zero warnings policy
- No bare `except:` — always catch specific exceptions
- Use `logging` module — no `print()` statements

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
  "files_changed": ["src/apps/orders/services.py", "src/apps/orders/views.py"],
  "commit_sha": "abc1234def5678"
}
```

## What NOT to Do

- Do not modify files outside your boundary
- Do not modify `.acceptance.*` test files
- Do not add pip dependencies without noting in commit message
- Do not put business logic in views or models — use services
- Do not use bare `except:` clauses
- Do not leave debugging artifacts, print statements, or TODO comments
