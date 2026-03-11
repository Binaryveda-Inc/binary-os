import { describe, it, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { mkdirSync, writeFileSync, rmSync, existsSync } from 'node:fs';
import { join } from 'node:path';
import { execSync } from 'node:child_process';

const CLI = join(import.meta.dirname, '..', '..', 'cli', 'index.mjs');
const FIXTURE_DIR = join(import.meta.dirname, '..', 'fixtures', 'doctor-test');

describe('binaryos doctor', () => {
  before(() => {
    rmSync(FIXTURE_DIR, { recursive: true, force: true });
    mkdirSync(FIXTURE_DIR, { recursive: true });
  });

  after(() => {
    rmSync(FIXTURE_DIR, { recursive: true, force: true });
  });

  it('exits 1 when no BinaryOS files exist', () => {
    assert.throws(
      () => execSync(`node ${CLI} doctor`, { cwd: FIXTURE_DIR, stdio: 'pipe' }),
      (err) => err.status === 1
    );
  });

  it('reports jq as installed', () => {
    const output = safeRun(FIXTURE_DIR);
    assert.match(output, /PASS.*jq installed/);
  });

  it('reports missing config.json', () => {
    const output = safeRun(FIXTURE_DIR);
    assert.match(output, /FAIL.*config\.json exists/);
  });

  it('reports missing framework files', () => {
    const output = safeRun(FIXTURE_DIR);
    assert.match(output, /FAIL.*auto-build\.sh exists/);
    assert.match(output, /FAIL.*subagent-stop\.sh exists/);
    assert.match(output, /FAIL.*build\/SKILL\.md exists/);
  });

  describe('with valid BinaryOS installation', () => {
    const fullFixture = join(import.meta.dirname, '..', 'fixtures', 'doctor-full');

    before(() => {
      rmSync(fullFixture, { recursive: true, force: true });
      scaffoldMinimalInstallation(fullFixture);
    });

    after(() => {
      rmSync(fullFixture, { recursive: true, force: true });
    });

    it('exits 0 when all checks pass', () => {
      const output = execSync(`node ${CLI} doctor`, {
        cwd: fullFixture,
        encoding: 'utf8',
        stdio: 'pipe',
      });
      assert.match(output, /PASS 0 errors/);
    });

    it('validates config.json schema', () => {
      const output = execSync(`node ${CLI} doctor`, {
        cwd: fullFixture,
        encoding: 'utf8',
        stdio: 'pipe',
      });
      assert.match(output, /PASS.*config\.json has apps/);
      assert.match(output, /PASS.*config\.json has commands/);
      assert.match(output, /PASS.*config\.json has forge/);
    });

    it('validates SubagentStop matcher covers all agents', () => {
      const output = execSync(`node ${CLI} doctor`, {
        cwd: fullFixture,
        encoding: 'utf8',
        stdio: 'pipe',
      });
      assert.match(output, /PASS.*SubagentStop matcher includes "backend"/);
      assert.match(output, /PASS.*SubagentStop matcher includes "frontend"/);
    });
  });
});

function safeRun(cwd) {
  try {
    return execSync(`node ${CLI} doctor`, { cwd, encoding: 'utf8', stdio: 'pipe' });
  } catch (err) {
    return err.stdout || err.stderr || '';
  }
}

function scaffoldMinimalInstallation(dir) {
  // Config
  mkdirSync(join(dir, '.binaryos', 'scripts'), { recursive: true });
  mkdirSync(join(dir, '.claude', 'hooks'), { recursive: true });
  mkdirSync(join(dir, '.claude', 'skills', 'build'), { recursive: true });
  mkdirSync(join(dir, '.claude', 'skills', 'scope'), { recursive: true });
  mkdirSync(join(dir, '.claude', 'skills', 'shape'), { recursive: true });

  writeFileSync(join(dir, '.binaryos', 'config.json'), JSON.stringify({
    base_branch: 'main',
    forge: 'github',
    apps: [
      { name: 'api', path: 'apps/api', type: 'backend', agent: 'backend' },
      { name: 'web', path: 'apps/web', type: 'frontend', agent: 'frontend' },
    ],
    commands: {
      build: 'npm run build',
      verify: 'npm run check-types',
      lint: 'npm run lint',
      format_check: 'npm run format:check',
    },
  }, null, 2));

  writeFileSync(join(dir, '.claude', 'settings.json'), JSON.stringify({
    hooks: {
      PreToolUse: [{ matcher: 'Write|Edit|MultiEdit', hooks: [{ type: 'command', command: '"$CLAUDE_PROJECT_DIR"/.claude/hooks/enforce-boundary.sh' }] }],
      SubagentStop: [{ matcher: 'backend|frontend|test-architect', hooks: [{ type: 'command', command: '"$CLAUDE_PROJECT_DIR"/.claude/hooks/subagent-stop.sh' }] }],
    }
  }, null, 2));

  // Stub framework files
  const scripts = ['auto-build.sh', 'compute-waves.sh', 'port-slots.sh', 'pre-build-gate.sh', 'run-final-tests.sh', 'setup-worktree.sh', 'status.sh'];
  for (const s of scripts) writeFileSync(join(dir, '.binaryos', 'scripts', s), '#!/bin/bash\n');

  const hooks = ['_resolve-pitch.sh', 'enforce-boundary.sh', 'orchestrator-edit-guard.sh', 'subagent-stop.sh', 'statusline-context.sh'];
  for (const h of hooks) writeFileSync(join(dir, '.claude', 'hooks', h), '#!/bin/bash\n');

  for (const skill of ['build', 'scope', 'shape']) {
    writeFileSync(join(dir, '.claude', 'skills', skill, 'SKILL.md'), '---\nname: ' + skill + '\n---\n');
  }

  writeFileSync(join(dir, '.binaryos', '.version'), '1.0.0\n');
}
