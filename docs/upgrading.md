# Upgrading

BinaryOS separates framework-owned files (scripts, hooks, agents) from user-owned files (config, skills, delegation template). This separation enables upgrades without overwriting your customizations.

## Update Workflow

```bash
npx binaryos update
```

The update command:

1. Downloads the latest framework release.
2. Replaces framework-owned files with new versions.
3. Preserves all user-owned files.
4. Reports changes, additions, and deprecations.
5. Validates `config.json` against the new schema and warns about missing fields.

## File Ownership

### Framework-Owned (replaced on update)

These files are maintained by BinaryOS. Your local modifications will be overwritten on update. Do not customize these — use the extension points instead.

| Path | Purpose |
|------|---------|
| `.binaryos/scripts/auto-build.sh` | Build orchestrator loop |
| `.binaryos/scripts/pre-build-gate.sh` | Pre-build verification |
| `.binaryos/scripts/merge-worktree.sh` | Wave merge logic |
| `.claude/hooks/enforce-boundary.sh` | Boundary compliance hook |
| `.claude/hooks/subagent-stop.sh` | SubagentStop gate runner |
| `.claude/hooks/statusline-context.sh` | Status line display |
| `.claude/agents/scope-builder.md` | Scope executor agent |
| `.claude/agents/verifier.md` | Read-only reviewer agent |
| `.claude/agents/simplifier.md` | Post-scope cleanup agent |
| `.claude/agents/test-architect.md` | Test scaffolding agent |
| `.claude/agents/technical-writer.md` | Documentation agent |
| `.binaryos/templates/pitch-template.md` | Pitch file template |
| `.binaryos/templates/scope-template.md` | Scope section template |

### User-Owned (preserved on update)

These files are yours. BinaryOS never overwrites them after initial creation.

| Path | Purpose |
|------|---------|
| `.binaryos/config.json` | Build configuration |
| `.binaryos/pitches/*.md` | Your pitch files |
| `.binaryos/build-state/` | Runtime state (gitignored) |
| `.claude/agents/backend.md` | Backend builder (you add skills) |
| `.claude/agents/frontend.md` | Frontend builder (you add skills) |
| `.claude/agents/*.md` (custom) | Any agents you create |
| `.claude/skills/*/` | All skill directories |
| `.claude/skills/build/delegation-template.md` | Your delegation template |
| `.claude/settings.json` | Hook wiring (merged, not replaced) |

### Special: Merged on Update

`.claude/settings.json` is merged, not replaced. The update command:

1. Reads your existing settings.
2. Adds any new hook entries from the framework.
3. Preserves your custom hook entries.
4. Writes the merged result.

If a framework hook changes its command, the update replaces only that specific hook entry, identified by its matcher pattern.

## Agent Skills Preservation

Builder agents (`backend.md`, `frontend.md`) are user-owned because their `skills:` arrays are project-specific. On update:

- The agent body and frontmatter defaults may become outdated relative to the framework.
- Your `skills:` array is always preserved.
- If the framework changes a builder agent's base instructions, the update command prints a diff so you can manually apply it.

For framework-owned agents (scope-builder, verifier, simplifier, test-architect, technical-writer), the `skills:` array is part of the framework definition. If you added custom skills to these agents, the update will warn you and list the skills that were removed.

## Config Schema Evolution

When a new BinaryOS version adds config fields:

1. The update command validates your `config.json` against the new schema.
2. Missing fields are reported with their default values.
3. You decide whether to add them explicitly or rely on defaults.
4. Removed fields are flagged as deprecated.

Example output:

```
[binaryos update] Config changes for v3.2:
  NEW: quality.lint_on_save (default: true) — run linter on every file write
  NEW: escalation.max_wave_retries (default: 1) — retry failed waves
  DEPRECATED: quality.coverage_threshold — moved to quality.test.coverage_threshold
```

## Breaking Changes Policy

BinaryOS follows these rules for breaking changes:

1. **Config schema changes** are backward-compatible when possible. New fields have defaults. Old field names are supported for one major version with deprecation warnings.
2. **Progress.json format changes** are NOT backward-compatible. Complete in-progress builds before upgrading. There is no migration tool for build state.
3. **Hook interface changes** (stdin format, exit code semantics) are rare and documented in the release notes with migration instructions.
4. **Agent frontmatter changes** (new required fields) are applied automatically to framework-owned agents and reported for user-owned agents.

## Version Pinning

Pin a specific BinaryOS version in your project:

```json
// package.json
{
  "devDependencies": {
    "binaryos": "3.0.0"
  }
}
```

Or use the CLI with a version flag:

```bash
npx binaryos@3.0.0 update
```

## Pre-Update Checklist

Before running `binaryos update`:

1. All in-progress builds must be complete (no scopes in InProgress state).
2. Commit all local changes (the update modifies tracked files).
3. Read the release notes for the target version.
4. Back up any modifications to framework-owned files that you want to preserve (you should not have any, but if you do, note them).

## Post-Update Verification

After updating:

```bash
# Verify hooks are wired correctly
claude --print-settings | jq '.hooks'

# Verify agents load
ls -la .claude/agents/

# Verify config is valid
jq . .binaryos/config.json

# Run a dry-run build to test the pipeline
bash .binaryos/scripts/auto-build.sh --dry-run {any-pitch-name}
```
