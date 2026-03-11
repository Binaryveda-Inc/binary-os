# Configuration Reference

BinaryOS configuration lives in `.binaryos/config.json` at your project root. This file is created by `binaryos init` and is user-owned — framework updates never overwrite it.

## Full Schema

```json
{
  "base_branch": "main",
  "wave_verification": "final",
  "simplify": "off",
  "models": {
    "default": "opus",
    "explore": "haiku"
  },
  "escalation": {
    "max_scope_retries": 2,
    "scope_timeout_minutes": 30
  },
  "concurrency": {
    "max_sessions": 20,
    "max_parallel": 2
  },
  "quality": {
    "coverage_threshold": 70,
    "max_task_files": 30,
    "max_tasks_per_scope": 6
  },
  "timeouts": {
    "server_startup_seconds": 90,
    "git_mutex_seconds": 120
  },
  "apps": [],
  "type_bridge": []
}
```

## Fields

### Top-Level

| Field | Type | Default | Description |
|-------|------|---------|-------------|
| `base_branch` | string | `"main"` | Branch that pitch branches fork from and merge back to. |
| `wave_verification` | `"final"` or `"every"` | `"final"` | When Gate 16 (E2E + visual tests) runs. `"final"` runs only after the last wave. `"every"` runs after each wave completes. |
| `simplify` | `"off"`, `"every"`, or `"final"` | `"off"` | Post-scope code cleanup agent dispatch policy. `"off"` disables the simplifier. `"every"` runs after each scope. `"final"` runs once after all scopes complete. |

### models

Controls which Claude model each agent uses. Resolution order: `models.{agent-name}` then `models.default` then agent frontmatter default.

| Field | Type | Default | Description |
|-------|------|---------|-------------|
| `default` | string | `"opus"` | Fallback model for all agents not listed individually. |
| `explore` | string | `"haiku"` | Model for the Explore sub-agent (codebase file discovery). Haiku is sufficient and much cheaper. |

You can add per-agent overrides using the agent name as the key:

```json
{
  "models": {
    "default": "opus",
    "explore": "haiku",
    "backend": "sonnet",
    "test-architect": "opus"
  }
}
```

Valid agent names: `scope-builder`, `backend`, `frontend`, `test-architect`, `verifier`, `simplifier`, `technical-writer`, `explore`.

### escalation

| Field | Type | Default | Description |
|-------|------|---------|-------------|
| `max_scope_retries` | integer | `2` | Maximum retry attempts before a scope is marked as failed. When a scope fails (gate violation, compilation error, etc.), the orchestrator retries up to this many times before escalating. |
| `scope_timeout_minutes` | integer | `30` | Kill the scope's `claude -p` session if it exceeds this duration. Prevents runaway sessions that burn tokens without progress. |

### concurrency

| Field | Type | Default | Description |
|-------|------|---------|-------------|
| `max_sessions` | integer | `20` | Safety limit on total `claude -p` session count across the entire build. Prevents runaway retries from consuming unbounded resources. Overridable via `MAX_SESSIONS` env var. |
| `max_parallel` | integer | `2` | Maximum parallel `claude -p` sessions within a single wave. Each session requires its own git worktree and Claude API capacity. Overridable via `BINARYOS_MAX_CONCURRENT` env var. |

### quality

| Field | Type | Default | Description |
|-------|------|---------|-------------|
| `coverage_threshold` | integer | `70` | Minimum line coverage percentage on changed files. Gate enforcement compares coverage on files touched by the scope. Overridable via `COVERAGE_THRESHOLD` env var. |
| `max_task_files` | integer | `30` | Maximum number of changed files per builder task. If a task touches more files than this, it indicates the task should be split. Overridable via `MAX_TASK_FILES` env var. |
| `max_tasks_per_scope` | integer | `6` | Maximum tasks the scope-builder may create within a single scope. Forces the planner to merge similar items rather than creating many small tasks. |

### timeouts

| Field | Type | Default | Description |
|-------|------|---------|-------------|
| `server_startup_seconds` | integer | `90` | Maximum seconds to wait for dev server health check during E2E test setup. Increase for slow-starting applications. |
| `git_mutex_seconds` | integer | `120` | Maximum seconds to wait for the git merge lock during wave merges. Parallel scopes share a single build branch — the mutex prevents concurrent merge conflicts. |

### apps

Array of application entries. The orchestrator uses this to resolve app types, env file locations, and agent assignments.

```json
{
  "apps": [
    {
      "name": "my-api",
      "path": "apps/my-api",
      "type": "backend",
      "agent": "backend",
      "env_files": [".env.local"]
    },
    {
      "name": "my-web",
      "path": "apps/my-web",
      "type": "frontend",
      "agent": "frontend",
      "env_files": [".env.local", ".env.test"]
    }
  ]
}
```

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `name` | string | yes | Application name, matching the directory/package name. Used in `pnpm --filter {name}`. |
| `path` | string | yes | Relative path from project root to the application directory. |
| `type` | `"backend"` or `"frontend"` | yes | Application type. Used by scripts to select appropriate build/test commands. |
| `agent` | string | no | Agent name to use for this app's scopes. Defaults to the `type` value (`"backend"` or `"frontend"`). Override for custom agents (e.g., `"flutter"`, `"python"`). |
| `env_files` | string[] | no | List of environment files relative to the app directory. Used by worktree setup to symlink env files from the main repo. Defaults to `[".env.local"]`. |

### type_bridge

Ordered pipeline for generating types between apps (e.g., backend OpenAPI spec to frontend TypeScript types). Each entry runs sequentially.

```json
{
  "type_bridge": [
    { "filter": "my-api", "command": "swagger:export" },
    { "filter": "my-web", "command": "generate:api-types" }
  ]
}
```

| Field | Type | Description |
|-------|------|-------------|
| `filter` | string | The pnpm filter target — matches an app `name`. |
| `command` | string | The npm script to run: `pnpm --filter {filter} run {command}`. |

The type bridge runs between backend and frontend scopes when the build order crosses the backend-frontend boundary. This ensures frontend scopes always have up-to-date generated types.

## Environment Variable Overrides

Several config values can be overridden at runtime via environment variables:

| Config Path | Env Var | Description |
|-------------|---------|-------------|
| `concurrency.max_sessions` | `MAX_SESSIONS` | Total session safety limit |
| `concurrency.max_parallel` | `BINARYOS_MAX_CONCURRENT` | Parallel sessions per wave |
| `quality.coverage_threshold` | `COVERAGE_THRESHOLD` | Minimum coverage % |
| `quality.max_task_files` | `MAX_TASK_FILES` | Max files per task |

Environment variables take precedence over `config.json` values.

## Commented Fields

The config file supports inline documentation via `_`-prefixed keys:

```json
{
  "base_branch": "develop",
  "_base_branch": "string — branch that pitch branches fork from and merge back to"
}
```

These `_`-prefixed keys are ignored by all BinaryOS scripts. They serve as inline documentation for humans reading the config file.
