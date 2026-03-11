import { describe, it, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { mkdirSync, writeFileSync, readFileSync, rmSync, existsSync, cpSync, readdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { execSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const CLI = join(import.meta.dirname, '..', '..', 'cli', 'index.mjs');
const FRAMEWORK_DIR = join(import.meta.dirname, '..', '..', 'framework');
const FIXTURE_DIR = join(import.meta.dirname, '..', 'fixtures', 'update-test');

describe('binaryos update', () => {
  before(() => {
    rmSync(FIXTURE_DIR, { recursive: true, force: true });
    scaffoldForUpdate(FIXTURE_DIR);
  });

  after(() => {
    rmSync(FIXTURE_DIR, { recursive: true, force: true });
  });

  it('exits 1 when not initialized', () => {
    const emptyDir = join(import.meta.dirname, '..', 'fixtures', 'update-empty');
    mkdirSync(emptyDir, { recursive: true });
    try {
      assert.throws(
        () => execSync(`node ${CLI} update`, { cwd: emptyDir, stdio: 'pipe' }),
        (err) => err.status === 1
      );
    } finally {
      rmSync(emptyDir, { recursive: true, force: true });
    }
  });

  it('reports "already up to date" when version matches', () => {
    const output = execSync(`node ${CLI} update`, {
      cwd: FIXTURE_DIR,
      encoding: 'utf8',
      stdio: 'pipe',
    });
    assert.match(output, /Already up to date/);
  });

  it('--dry-run shows what would change', () => {
    // Set old version to trigger update
    writeFileSync(join(FIXTURE_DIR, '.binaryos', '.version'), '0.0.1\n');

    const output = execSync(`node ${CLI} update --dry-run`, {
      cwd: FIXTURE_DIR,
      encoding: 'utf8',
      stdio: 'pipe',
    });
    assert.match(output, /0\.0\.1 -> 1\.0\.0/);

    // Restore
    writeFileSync(join(FIXTURE_DIR, '.binaryos', '.version'), '1.0.0\n');
  });

  it('preserves agent skills: array during update', () => {
    // Set old version
    writeFileSync(join(FIXTURE_DIR, '.binaryos', '.version'), '0.0.1\n');

    // Write agent with domain skills
    const agentDir = join(FIXTURE_DIR, '.claude', 'agents');
    mkdirSync(agentDir, { recursive: true });
    writeFileSync(join(agentDir, 'backend.md'), `---
name: backend
description: Backend builder
skills:
  - backend-conventions
  - database-conventions
  - monorepo-conventions
---

Backend agent body.
`);

    execSync(`node ${CLI} update`, {
      cwd: FIXTURE_DIR,
      encoding: 'utf8',
      stdio: 'pipe',
    });

    const updated = readFileSync(join(agentDir, 'backend.md'), 'utf8');
    assert.ok(updated.includes('backend-conventions'), 'Should preserve backend-conventions skill');
    assert.ok(updated.includes('database-conventions'), 'Should preserve database-conventions skill');
    assert.ok(updated.includes('monorepo-conventions'), 'Should preserve monorepo-conventions skill');
  });

  it('overwrites framework scripts', () => {
    // Write stale script
    writeFileSync(join(FIXTURE_DIR, '.binaryos', 'scripts', 'auto-build.sh'), '#!/bin/bash\n# stale\n');
    writeFileSync(join(FIXTURE_DIR, '.binaryos', '.version'), '0.0.1\n');

    execSync(`node ${CLI} update`, {
      cwd: FIXTURE_DIR,
      encoding: 'utf8',
      stdio: 'pipe',
    });

    const updated = readFileSync(join(FIXTURE_DIR, '.binaryos', 'scripts', 'auto-build.sh'), 'utf8');
    assert.ok(!updated.includes('# stale'), 'Should overwrite stale script');
    assert.ok(updated.includes('BinaryOS'), 'Should contain BinaryOS header');
  });

  it('does NOT overwrite delegation-template.md', () => {
    const templatePath = join(FIXTURE_DIR, '.claude', 'skills', 'build', 'delegation-template.md');
    writeFileSync(templatePath, '# My Custom Template\nProject-specific content.\n');
    writeFileSync(join(FIXTURE_DIR, '.binaryos', '.version'), '0.0.1\n');

    execSync(`node ${CLI} update`, {
      cwd: FIXTURE_DIR,
      encoding: 'utf8',
      stdio: 'pipe',
    });

    const content = readFileSync(templatePath, 'utf8');
    assert.ok(content.includes('My Custom Template'), 'Should preserve user delegation template');
  });
});

function scaffoldForUpdate(dir) {
  mkdirSync(join(dir, '.binaryos', 'scripts'), { recursive: true });
  mkdirSync(join(dir, '.binaryos', 'templates'), { recursive: true });
  mkdirSync(join(dir, '.claude', 'hooks'), { recursive: true });
  mkdirSync(join(dir, '.claude', 'agents'), { recursive: true });
  mkdirSync(join(dir, '.claude', 'skills', 'build'), { recursive: true });
  mkdirSync(join(dir, '.claude', 'skills', 'scope'), { recursive: true });
  mkdirSync(join(dir, '.claude', 'skills', 'shape'), { recursive: true });
  mkdirSync(join(dir, '.claude', 'skills', 'auto-build'), { recursive: true });
  mkdirSync(join(dir, '.claude', 'skills', 'quick-fix'), { recursive: true });
  mkdirSync(join(dir, '.claude', 'skills', 'technical-writing'), { recursive: true });

  // Stub all expected files
  const scripts = ['auto-build.sh', 'compute-waves.sh', 'port-slots.sh', 'pre-build-gate.sh', 'run-final-tests.sh', 'setup-worktree.sh', 'status.sh'];
  for (const s of scripts) writeFileSync(join(dir, '.binaryos', 'scripts', s), '#!/bin/bash\n');

  const hooks = ['_resolve-pitch.sh', 'enforce-boundary.sh', 'orchestrator-edit-guard.sh', 'subagent-stop.sh', 'statusline-context.sh'];
  for (const h of hooks) writeFileSync(join(dir, '.claude', 'hooks', h), '#!/bin/bash\n');

  writeFileSync(join(dir, '.binaryos', '.version'), '1.0.0\n');
  writeFileSync(join(dir, '.binaryos', 'config.json'), '{}');
}
