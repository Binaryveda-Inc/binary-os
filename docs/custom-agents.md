# Custom Agents

BinaryOS ships with 7 generic agents: scope-builder, backend, frontend, test-architect, verifier, simplifier, and technical-writer. For projects using non-standard stacks, you can create custom builder agents.

## Agent .md Format

Agents live in `.claude/agents/` as Markdown files with YAML frontmatter:

```markdown
---
name: flutter
description: Flutter/Dart builder agent for /build scope execution.
tools: Read, Write, Edit, Glob, Grep, Bash
model: opus
permissionMode: acceptEdits
skills:
  - flutter-conventions
  - dart-conventions
---

Read the task spec file before taking any action. Work within the declared boundary only.
Follow the preloaded skill conventions. Commit all changes before completing.
Report using the exact JSON format specified in the task spec.
```

### Frontmatter Fields

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `name` | string | yes | Unique agent identifier. Used in config references and SubagentStop matching. |
| `description` | string | yes | One-line description of the agent's purpose. Shown in Claude Code's agent list. |
| `tools` | comma-separated string | yes | Claude Code tools this agent may use. Builder agents typically need: Read, Write, Edit, Glob, Grep, Bash. |
| `model` | string | no | Default model. Overridden by `config.json` `models.{name}` at runtime. |
| `permissionMode` | string | no | Claude Code permission mode. `acceptEdits` for builders, `plan` for read-only agents. |
| `maxTurns` | integer | no | Maximum conversation turns before the agent stops. Prevents runaway sessions. |
| `skills` | string[] | no | Skills this agent reads before execution. Must match directory names under `.claude/skills/`. |
| `disallowedTools` | comma-separated string | no | Tools this agent cannot use. Enforced mechanically by Claude Code. |

### Body

The Markdown body after the frontmatter contains the agent's base instructions. Keep this minimal — behavioral instructions come from the delegation prompt (task spec), not the agent definition.

For builder agents, the standard body is:

```
Read the task spec file before taking any action. Work within the declared boundary only.
Follow the preloaded skill conventions. Commit all changes before completing.
Report using the exact JSON format specified in the task spec.
```

## Creating Agents for Non-Standard Stacks

### Flutter Example

```markdown
---
name: flutter
description: Flutter/Dart builder agent for mobile app scope execution.
tools: Read, Write, Edit, Glob, Grep, Bash
model: opus
permissionMode: acceptEdits
skills:
  - flutter-conventions
---

Read the task spec file before taking any action. Work within the declared boundary only.
Follow the preloaded skill conventions. Commit all changes before completing.
Report using the exact JSON format specified in the task spec.
```

Pair with a Flutter skill (`.claude/skills/flutter-conventions/SKILL.md`) that encodes your widget patterns, state management, and testing conventions.

### Python Example

```markdown
---
name: python
description: Python/Django builder agent for backend scope execution.
tools: Read, Write, Edit, Glob, Grep, Bash
model: opus
permissionMode: acceptEdits
skills:
  - python-conventions
  - django-conventions
---

Read the task spec file before taking any action. Work within the declared boundary only.
Follow the preloaded skill conventions. Commit all changes before completing.
Report using the exact JSON format specified in the task spec.
```

### Go Example

```markdown
---
name: go
description: Go builder agent for microservice scope execution.
tools: Read, Write, Edit, Glob, Grep, Bash
model: opus
permissionMode: acceptEdits
skills:
  - go-conventions
---

Read the task spec file before taking any action. Work within the declared boundary only.
Follow the preloaded skill conventions. Commit all changes before completing.
Report using the exact JSON format specified in the task spec.
```

## Wiring Agents to Config

Register your app with the custom agent in `config.json`:

```json
{
  "apps": [
    {
      "name": "my-flutter-app",
      "path": "apps/mobile",
      "type": "frontend",
      "agent": "flutter",
      "env_files": []
    }
  ]
}
```

The `agent` field overrides the default agent selection (which uses `type` to pick `"backend"` or `"frontend"`). When the scope-builder dispatches a task for this app, it spawns the `flutter` agent instead of the generic `frontend` agent.

## Updating the SubagentStop Matcher

The SubagentStop hook fires when sub-agents complete. It must match your custom agent's name. Update the settings fragment in `.claude/settings.json`:

```json
{
  "hooks": {
    "SubagentStop": [
      {
        "matcher": "backend|frontend|flutter|python|go",
        "hooks": [
          {
            "type": "command",
            "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/subagent-stop.sh"
          }
        ]
      }
    ]
  }
}
```

The matcher is a pipe-separated list of agent names. Add every custom builder agent name to this list. Omit non-builder agents (scope-builder, test-architect, verifier, simplifier, technical-writer) — they have their own lifecycle management.

## Agent Specialization vs. Generic Agents

### When to Create a Custom Agent

- Your project uses a language/framework not covered by the generic backend/frontend agents.
- Your build requires specialized tooling (e.g., `flutter analyze`, `cargo clippy`, `go vet`).
- Convention differences between apps are significant enough that a single skill set causes confusion.

### When to Use Generic Agents with Skills

- Your project uses standard web stacks (Node.js backend, React/Vue/Angular frontend).
- Convention differences are minor and can be handled by skill files.
- You want to minimize agent maintenance overhead.

The generic agents are intentionally minimal — their behavior comes from skills and delegation prompts, not from their definition. Adding a skill to the generic `backend` agent is cheaper than creating a new agent, as long as the skill's conventions do not conflict with other skills on the same agent.

## Delegation Template

Each project can have a delegation template (`.claude/skills/build/delegation-template.md`) that provides static instructions to all builder agents. This is the right place for:

- Project structure overview
- Working directory instructions
- Coding conventions summary
- Test patterns
- Commit message format
- Report format specification
- Common pitfalls

The delegation template content is included in every task spec. It is read once by each builder agent at the start of its session.

## Testing Custom Agents

Before using a custom agent in a full build, test it in isolation:

```bash
# Create a minimal task spec
cat > /tmp/test-task-spec.json << 'EOF'
{
  "task_number": 1,
  "description": "Create a hello world endpoint",
  "requirements": ["R-TEST"],
  "boundary": ["apps/my-app/src/"],
  "worktree_path": "/path/to/project",
  "report_path": "/tmp/test-report.json"
}
EOF

# Spawn the agent manually
claude -p "Read /tmp/test-task-spec.json and execute."
```

Verify:
1. The agent reads the task spec.
2. The agent reads its skills.
3. The agent produces code within the boundary.
4. The agent writes a valid report JSON.
5. The agent commits with the expected message format.
