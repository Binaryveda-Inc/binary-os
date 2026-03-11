# Flutter Example

BinaryOS configuration for a Flutter mobile app with a backend API. Demonstrates custom agent usage — the `flutter` agent replaces the generic `frontend` agent for the mobile app.

## Files

- `config.json` — Configuration with custom `flutter` agent assignment
- `delegation-template.md` — Flutter/Dart coding conventions for builder agents

## Key Patterns

- **Custom agent:** The mobile app uses `"agent": "flutter"` instead of the default frontend agent
- **Type bridge:** Backend generates OpenAPI spec, Flutter app generates a Dart API client from it
- **Coverage threshold:** Set to 60% (lower than default — Flutter widget tests are verbose)
- **Server startup timeout:** 120s (Flutter emulator startup is slower than web dev servers)

## Required Agent

Create `.claude/agents/flutter.md` with `skills: [flutter-conventions]` and add "flutter" to the SubagentStop matcher in `.claude/settings.json`.
