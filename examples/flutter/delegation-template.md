# Builder Sub-Agent — Static Instructions

Read these instructions once. They apply to every task you execute.

## Project Structure

```
apps/mobile/       → Flutter mobile app (Dart)
apps/api/          → Backend API
packages/          → Shared packages
```

## Working Directory

All your work MUST happen in the worktree path specified in the task spec. `cd` there before any Bash commands. All `Write`/`Edit` file paths must be absolute within this directory.

## Coding Conventions

### Flutter (Dart)

- Follow feature-first directory structure: `lib/features/{feature}/`
- Each feature has: `data/`, `domain/`, `presentation/` layers
- State management via Riverpod — one provider per use case
- Widget composition: small, focused widgets composed into screens
- Use `freezed` for immutable data classes and union types
- Navigation via go_router — declare routes in `lib/router/`
- Assets in `assets/` — reference via generated constants

### Testing

- Widget tests in `test/` mirroring `lib/` structure
- Integration tests in `integration_test/`
- Use `flutter_test` and `mocktail` for mocking
- Golden tests for visual regression (platform: linux for CI consistency)

### General

- Dart strict mode — no `dynamic`, prefer typed collections
- Format with `dart format` (line length 80)
- Analyze with `flutter analyze` — zero warnings policy
- No print statements — use `debugPrint` or logger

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
  "files_changed": ["lib/features/orders/presentation/order_screen.dart"],
  "commit_sha": "abc1234def5678"
}
```

## What NOT to Do

- Do not modify files outside your boundary
- Do not modify `.acceptance.*` or `.visual.*` test files
- Do not add pub dependencies without noting in commit message
- Do not use `dynamic` types
- Do not leave debugging artifacts or TODO comments
