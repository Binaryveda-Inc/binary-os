import { describe, it, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { mkdirSync, writeFileSync, readFileSync, rmSync, existsSync } from 'node:fs';
import { join } from 'node:path';
import { execSync } from 'node:child_process';
import { detectProject, mergeSettings } from '../../cli/init.mjs';
import { extractSkillsArray, replaceSkillsArray } from '../../cli/update.mjs';

const CLI = join(import.meta.dirname, '..', '..', 'cli', 'index.mjs');

describe('binaryos init', () => {
  it('exits with error in non-git directory', () => {
    const dir = join(import.meta.dirname, '..', 'fixtures', 'init-no-git');
    mkdirSync(dir, { recursive: true });
    try {
      assert.throws(
        () => execSync(`node ${CLI} init`, { cwd: dir, stdio: 'pipe', timeout: 5000 }),
        (err) => err.status === 1
      );
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });
});

describe('detectProject', () => {
  it('detects pnpm workspace', () => {
    const dir = join(import.meta.dirname, '..', 'fixtures', 'detect-pnpm');
    rmSync(dir, { recursive: true, force: true });
    mkdirSync(dir, { recursive: true });
    execSync('git init -q', { cwd: dir });
    writeFileSync(join(dir, 'package.json'), '{}');
    writeFileSync(join(dir, 'pnpm-workspace.yaml'), 'packages:\n  - apps/*\n');

    const result = detectProject(dir);
    assert.equal(result.type, 'node');
    assert.equal(result.packageManager, 'pnpm');
    rmSync(dir, { recursive: true, force: true });
  });

  it('detects flutter project', () => {
    const dir = join(import.meta.dirname, '..', 'fixtures', 'detect-flutter');
    rmSync(dir, { recursive: true, force: true });
    mkdirSync(dir, { recursive: true });
    execSync('git init -q', { cwd: dir });
    writeFileSync(join(dir, 'pubspec.yaml'), 'name: my_app\n');

    const result = detectProject(dir);
    assert.equal(result.type, 'flutter');
    assert.equal(result.packageManager, 'flutter');
    rmSync(dir, { recursive: true, force: true });
  });

  it('detects python project', () => {
    const dir = join(import.meta.dirname, '..', 'fixtures', 'detect-python');
    rmSync(dir, { recursive: true, force: true });
    mkdirSync(dir, { recursive: true });
    execSync('git init -q', { cwd: dir });
    writeFileSync(join(dir, 'pyproject.toml'), '[tool.poetry]\nname = "myapp"\n');

    const result = detectProject(dir);
    assert.equal(result.type, 'python');
    rmSync(dir, { recursive: true, force: true });
  });

  it('detects go project', () => {
    const dir = join(import.meta.dirname, '..', 'fixtures', 'detect-go');
    rmSync(dir, { recursive: true, force: true });
    mkdirSync(dir, { recursive: true });
    execSync('git init -q', { cwd: dir });
    writeFileSync(join(dir, 'go.mod'), 'module example.com/myapp\ngo 1.22\n');

    const result = detectProject(dir);
    assert.equal(result.type, 'go');
    rmSync(dir, { recursive: true, force: true });
  });

  it('detects rust project', () => {
    const dir = join(import.meta.dirname, '..', 'fixtures', 'detect-rust');
    rmSync(dir, { recursive: true, force: true });
    mkdirSync(dir, { recursive: true });
    execSync('git init -q', { cwd: dir });
    writeFileSync(join(dir, 'Cargo.toml'), '[package]\nname = "myapp"\n');

    const result = detectProject(dir);
    assert.equal(result.type, 'rust');
    rmSync(dir, { recursive: true, force: true });
  });

  it('returns null type for unknown project', () => {
    const dir = join(import.meta.dirname, '..', 'fixtures', 'detect-unknown');
    rmSync(dir, { recursive: true, force: true });
    mkdirSync(dir, { recursive: true });
    execSync('git init -q', { cwd: dir });

    const result = detectProject(dir);
    assert.equal(result.type, null);
    rmSync(dir, { recursive: true, force: true });
  });

  it('detects npm when only package.json exists', () => {
    const dir = join(import.meta.dirname, '..', 'fixtures', 'detect-npm');
    rmSync(dir, { recursive: true, force: true });
    mkdirSync(dir, { recursive: true });
    execSync('git init -q', { cwd: dir });
    writeFileSync(join(dir, 'package.json'), '{}');

    const result = detectProject(dir);
    assert.equal(result.type, 'node');
    assert.equal(result.packageManager, 'npm');
    rmSync(dir, { recursive: true, force: true });
  });

  it('detects yarn from yarn.lock', () => {
    const dir = join(import.meta.dirname, '..', 'fixtures', 'detect-yarn');
    rmSync(dir, { recursive: true, force: true });
    mkdirSync(dir, { recursive: true });
    execSync('git init -q', { cwd: dir });
    writeFileSync(join(dir, 'package.json'), '{}');
    writeFileSync(join(dir, 'yarn.lock'), '');

    const result = detectProject(dir);
    assert.equal(result.packageManager, 'yarn');
    rmSync(dir, { recursive: true, force: true });
  });
});

describe('mergeSettings', () => {
  it('creates settings.json with all hooks when none exists', () => {
    const dir = join(import.meta.dirname, '..', 'fixtures', 'merge-new');
    rmSync(dir, { recursive: true, force: true });
    mkdirSync(join(dir, '.claude'), { recursive: true });

    mergeSettings(dir, {
      apps: [
        { name: 'api', agent: 'backend' },
        { name: 'web', agent: 'frontend' },
      ],
      commands: { format_write: 'prettier --write' },
    });

    const settings = JSON.parse(readFileSync(join(dir, '.claude', 'settings.json'), 'utf8'));
    assert.ok(settings.hooks.PreToolUse.length > 0, 'Should have PreToolUse hooks');
    assert.ok(settings.hooks.PostToolUse.length > 0, 'Should have PostToolUse hooks');
    assert.ok(settings.hooks.SubagentStop.length > 0, 'Should have SubagentStop hooks');
    assert.ok(settings.statusLine, 'Should have statusLine');

    // Matcher should include both agents + test-architect
    const matcher = settings.hooks.SubagentStop[0].matcher;
    assert.ok(matcher.includes('backend'), 'Matcher includes backend');
    assert.ok(matcher.includes('frontend'), 'Matcher includes frontend');
    assert.ok(matcher.includes('test-architect'), 'Matcher includes test-architect');

    // Format command should use provided value
    const postHookCmd = settings.hooks.PostToolUse[0].hooks[0].command;
    assert.ok(postHookCmd.includes('prettier --write'), 'Format command used');

    rmSync(dir, { recursive: true, force: true });
  });

  it('preserves existing hooks and does not duplicate', () => {
    const dir = join(import.meta.dirname, '..', 'fixtures', 'merge-existing');
    rmSync(dir, { recursive: true, force: true });
    mkdirSync(join(dir, '.claude'), { recursive: true });

    writeFileSync(join(dir, '.claude', 'settings.json'), JSON.stringify({
      permissions: { allow: ['Read'] },
      hooks: {
        PreToolUse: [{ matcher: 'Write|Edit|MultiEdit', hooks: [{ type: 'command', command: '"$CLAUDE_PROJECT_DIR"/.claude/hooks/enforce-boundary.sh' }] }],
      }
    }, null, 2));

    mergeSettings(dir, {
      apps: [{ name: 'api', agent: 'backend' }],
      commands: { format_write: 'prettier --write' },
    });

    const settings = JSON.parse(readFileSync(join(dir, '.claude', 'settings.json'), 'utf8'));
    assert.equal(settings.hooks.PreToolUse.length, 1, 'Should NOT duplicate boundary hook');
    assert.deepEqual(settings.permissions, { allow: ['Read'] }, 'Should preserve existing permissions');
    assert.ok(settings.hooks.SubagentStop.length > 0, 'Should add SubagentStop');

    rmSync(dir, { recursive: true, force: true });
  });

  it('deduplicates agents in SubagentStop matcher', () => {
    const dir = join(import.meta.dirname, '..', 'fixtures', 'merge-dedup');
    rmSync(dir, { recursive: true, force: true });
    mkdirSync(join(dir, '.claude'), { recursive: true });

    mergeSettings(dir, {
      apps: [
        { name: 'api', agent: 'backend' },
        { name: 'worker', agent: 'backend' },
        { name: 'web', agent: 'frontend' },
      ],
      commands: { format_write: 'prettier --write' },
    });

    const settings = JSON.parse(readFileSync(join(dir, '.claude', 'settings.json'), 'utf8'));
    const matcher = settings.hooks.SubagentStop[0].matcher;
    // 'backend' should appear only once
    const parts = matcher.split('|');
    const backendCount = parts.filter(p => p === 'backend').length;
    assert.equal(backendCount, 1, 'backend should appear once in matcher');
    assert.ok(parts.includes('test-architect'), 'test-architect always included');

    rmSync(dir, { recursive: true, force: true });
  });
});

describe('extractSkillsArray / replaceSkillsArray', () => {
  it('extracts skills from agent frontmatter', () => {
    const content = `---
name: backend
skills:
  - backend-conventions
  - database-conventions
---

Body text.
`;
    const skills = extractSkillsArray(content);
    assert.ok(skills);
    assert.ok(skills.includes('backend-conventions'));
    assert.ok(skills.includes('database-conventions'));
  });

  it('returns null for empty skills array', () => {
    const content = `---
name: backend
skills: []
---

Body text.
`;
    const skills = extractSkillsArray(content);
    assert.equal(skills, null, 'Empty inline array should return null');
  });

  it('replaces inline empty skills with multi-line block', () => {
    const oldContent = `---
name: backend
skills:
  - my-custom-skill
  - another-skill
---

Old body.
`;

    const newContent = `---
name: backend
skills: []
---

New body.
`;

    const preserved = extractSkillsArray(oldContent);
    const result = replaceSkillsArray(newContent, preserved);
    assert.ok(result.includes('my-custom-skill'), 'Preserved skill 1');
    assert.ok(result.includes('another-skill'), 'Preserved skill 2');
    assert.ok(result.includes('New body'), 'New body retained');
    assert.ok(!result.includes('[]'), 'Empty array removed');
  });

  it('replaces multi-line skills with preserved skills', () => {
    const oldContent = `---
name: backend
skills:
  - my-custom-skill
---

Old body.
`;

    const newContent = `---
name: backend
skills:
  - default-skill
---

New body.
`;

    const preserved = extractSkillsArray(oldContent);
    const result = replaceSkillsArray(newContent, preserved);
    assert.ok(result.includes('my-custom-skill'));
    assert.ok(!result.includes('default-skill'));
    assert.ok(result.includes('New body'));
  });
});
