# Custom Skills

Skills are the mechanism for encoding domain-specific coding conventions into BinaryOS. They provide structured context that agents read before executing tasks. Skills are guidance — they tell agents how to write code. Hooks are enforcement — they block agents from violating invariants.

## When to Create a Skill vs. a Rule

| Use a Skill | Use a Rule |
|-------------|-----------|
| Coding conventions (module structure, naming, patterns) | Operational procedures (deployment, environment setup) |
| Architectural guidance (layer boundaries, dependency direction) | Cross-agent process constraints (DDL deployment, release gates) |
| Test patterns (file structure, assertion style) | Infrastructure procedures (database migrations, CI config) |
| Framework-specific patterns (NestJS decorators, React hooks) | Security procedures (secret rotation, access control) |

**The test:** If the content tells an agent *how to write code*, it is a skill. If the content tells a human *how to operate the system*, it is a rule.

Never duplicate skill content into rules. If you find yourself copying a skill's guidance into a rule, the rule is wrong — the agent should read the skill directly.

## SKILL.md Format

Every skill lives in a directory under `.claude/skills/`:

```
.claude/skills/
  my-backend-conventions/
    SKILL.md              # Primary skill file (required)
    examples.md           # Extended examples (optional)
    patterns.md           # Detailed patterns (optional)
```

### Frontmatter

SKILL.md files do not use YAML frontmatter. The file name and directory name serve as the identifier. The first `# Heading` is the skill title.

### Structure

A well-structured SKILL.md follows this pattern:

```markdown
# {Skill Name} -- {One-Line Description}

## {Category 1}

[Conventions as declarative statements, not tutorials.]

### Inline Example

```{language}
[Minimal code showing the convention in action.]
```

## {Category 2}

[More conventions.]

## Anti-patterns

| Anti-pattern | Why | Do instead |
|---|---|---|
| ... | ... | ... |

## Learn more

- [examples.md](examples.md) -- Extended examples
- [patterns.md](patterns.md) -- Detailed pattern catalog
```

### Writing Guidelines

1. **Declarative, not tutorial.** Write "Use `useSuspenseQuery` with Suspense boundaries" not "First, you need to import useSuspenseQuery from...".
2. **State the why.** Every convention has a reason. Include it inline: "Use `dateStrings: true` in mysql2. Why: JavaScript Date objects corrupt timezones during StarRocks conversion."
3. **Concrete examples.** Every non-obvious convention gets a code example. Keep examples minimal — show only the convention, not a full feature.
4. **Anti-pattern table.** Common mistakes belong in an explicit "what not to do" table. Agents learn from negative examples.
5. **Reference files.** Long examples, edge cases, and cross-cutting patterns go in separate `.md` files linked from "Learn more." Keep SKILL.md scannable.

## Adding Skills to Agents

Agents declare which skills they use in their frontmatter:

```yaml
---
name: backend
skills:
  - my-backend-conventions
  - my-database-conventions
---
```

The `skills:` array is the enforcement point. An agent only reads skills listed in its frontmatter. When you create a new skill, you must update every agent that touches files governed by the skill.

### Agent-Skill Assignment Protocol

1. **New skill created:** Add it to the `skills:` array of every agent that modifies files within the skill's domain.
2. **New agent created:** Assign all skills relevant to the paths the agent will touch.
3. **Reference table:** Maintain an agent-skill matrix in your CLAUDE.md for documentation.

Example matrix:

| Agent | Skills | Role |
|-------|--------|------|
| backend | backend-conventions, database-conventions | Backend implementation |
| frontend | frontend-conventions, chart-conventions | Frontend implementation |
| test-architect | backend-conventions, frontend-conventions | Test scaffolding |
| verifier | backend-conventions, frontend-conventions | Read-only review |

## Skill-Scoped Hooks

Skills can be paired with hooks for mechanical enforcement of critical conventions. The skill provides guidance; the hook enforces the invariant.

Example: a "no-any" skill convention paired with a PostToolUse hook:

**Skill** (`.claude/skills/typescript-conventions/SKILL.md`):
```markdown
## Type Safety

No `any` type assertions without justification in a comment.
```

**Hook** (`.claude/hooks/no-any-check.sh`):
```bash
#!/bin/bash
FILE_PATH=$(jq -r '.tool_input.file_path // empty' < /dev/stdin)
[[ "$FILE_PATH" != *.ts && "$FILE_PATH" != *.tsx ]] && exit 0

if grep -qP '\bas\s+any\b' "$FILE_PATH" 2>/dev/null; then
  # Check for justification comment on same or previous line
  if ! grep -B1 'as any' "$FILE_PATH" | grep -q '//.*any.*because\|//.*any.*reason'; then
    echo "BLOCKED: 'as any' without justification comment in $FILE_PATH"
    exit 2
  fi
fi
exit 0
```

The hook fires on every TypeScript file write. The skill explains the convention and its rationale. Together, they form a complete enforcement layer — the agent knows the rule (skill) and cannot violate it (hook).

## Example: Creating a Python Skill

```bash
mkdir -p .claude/skills/python-conventions
```

`.claude/skills/python-conventions/SKILL.md`:

```markdown
# Python Conventions -- Django REST Framework

## Project Structure

```
apps/{service}/
  models/          # Django models (one file per domain entity)
  serializers/     # DRF serializers (request/response separation)
  views/           # DRF viewsets (thin — delegates to services)
  services/        # Business logic (pure Python, no Django imports)
  urls.py          # URL routing
  tests/
    test_views.py  # Integration tests (API level)
    test_services.py  # Unit tests (service level)
```

## Service Layer

Views delegate to services. Services contain business logic. Services never import from `django.http` or DRF.

```python
# views.py
class OrderViewSet(viewsets.ModelViewSet):
    def create(self, request):
        result = OrderService.create_order(request.validated_data)
        return Response(OrderSerializer(result).data, status=201)

# services.py
class OrderService:
    @staticmethod
    def create_order(data: dict) -> Order:
        # Pure business logic — no request/response objects
        order = Order.objects.create(**data)
        return order
```

## Anti-patterns

| Anti-pattern | Why | Do instead |
|---|---|---|
| Business logic in views | Untestable without HTTP layer | Extract to services |
| `Model.objects.all()` in views | N+1 queries, no filtering | Use service methods with `select_related` |
| Bare `except:` | Swallows all errors including SystemExit | `except SpecificError:` |
```

Wire it to agents:

```yaml
# .claude/agents/backend.md
---
name: backend
skills:
  - python-conventions
---
```

## Skill Versioning

Skills evolve with your project. When conventions change:

1. Update the SKILL.md directly — it is the single source of truth.
2. Existing code may not match the new convention. Add a note: "New code follows this convention. Existing code is accepted as-is."
3. If the convention change is architectural (not just stylistic), consider an ADR to record the decision and rationale.
