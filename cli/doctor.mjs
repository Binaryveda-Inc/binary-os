import { readFileSync, existsSync } from 'node:fs';
import { join } from 'node:path';
import { execSync } from 'node:child_process';

export async function doctor() {
  const projectDir = process.cwd();
  let errors = 0;
  let warnings = 0;

  console.log('\n  BinaryOS Doctor\n');

  // 1. Check jq
  check('jq installed', () => {
    execSync('command -v jq', { stdio: 'pipe' });
    return true;
  });

  // 2. Check config.json
  const configPath = join(projectDir, '.binaryos', 'config.json');
  check('config.json exists', () => existsSync(configPath));

  let config = null;
  if (existsSync(configPath)) {
    check('config.json is valid JSON', () => {
      config = JSON.parse(readFileSync(configPath, 'utf8'));
      return true;
    });

    if (config) {
      check('config.json has apps[]', () => Array.isArray(config.apps) && config.apps.length > 0);
      check('config.json has commands', () => config.commands && typeof config.commands === 'object');
      check('config.json has base_branch', () => typeof config.base_branch === 'string');
      check('config.json has forge', () => ['github', 'gitlab', 'bitbucket'].includes(config.forge));

      // Check each app has required fields
      for (const app of (config.apps || [])) {
        check(`app "${app.name}" has agent field`, () => typeof app.agent === 'string');
      }
    }
  }

  // 3. Check settings.json hooks
  const settingsPath = join(projectDir, '.claude', 'settings.json');
  check('settings.json exists', () => existsSync(settingsPath));

  if (existsSync(settingsPath)) {
    let settings = null;
    check('settings.json is valid JSON', () => {
      settings = JSON.parse(readFileSync(settingsPath, 'utf8'));
      return true;
    });

    if (settings) {
      check('PreToolUse boundary hook wired', () =>
        settings.hooks?.PreToolUse?.some(h => h.hooks?.some(hh => hh.command?.includes('enforce-boundary')))
      );

      check('SubagentStop gate hook wired', () =>
        settings.hooks?.SubagentStop?.some(h => h.hooks?.some(hh => hh.command?.includes('subagent-stop')))
      );

      // Check SubagentStop matcher includes all configured agents
      if (config) {
        const agentNames = [...new Set(config.apps.map(a => a.agent))];
        const matcher = settings.hooks?.SubagentStop?.[0]?.matcher || '';
        for (const agent of agentNames) {
          check(`SubagentStop matcher includes "${agent}"`, () => matcher.includes(agent));
        }
      }
    }
  }

  // 4. Check framework files exist
  const requiredFiles = [
    '.binaryos/scripts/auto-build.sh',
    '.binaryos/scripts/compute-waves.sh',
    '.binaryos/scripts/port-slots.sh',
    '.binaryos/scripts/pre-build-gate.sh',
    '.binaryos/scripts/run-final-tests.sh',
    '.binaryos/scripts/setup-worktree.sh',
    '.binaryos/scripts/status.sh',
    '.claude/hooks/_resolve-pitch.sh',
    '.claude/hooks/enforce-boundary.sh',
    '.claude/hooks/orchestrator-edit-guard.sh',
    '.claude/hooks/subagent-stop.sh',
    '.claude/hooks/statusline-context.sh',
    '.claude/skills/build/SKILL.md',
    '.claude/skills/scope/SKILL.md',
    '.claude/skills/shape/SKILL.md',
  ];

  for (const file of requiredFiles) {
    check(`${file} exists`, () => existsSync(join(projectDir, file)));
  }

  // 5. Check version
  const versionFile = join(projectDir, '.binaryos', '.version');
  if (existsSync(versionFile)) {
    const version = readFileSync(versionFile, 'utf8').trim();
    console.log(`\n  Installed version: ${version}`);
  }

  // Summary
  console.log(`\n  ${errors === 0 ? 'PASS' : 'FAIL'} ${errors} errors, ${warnings} warnings\n`);

  if (errors > 0) process.exit(1);

  function check(label, fn) {
    try {
      const result = fn();
      if (result) {
        console.log(`  PASS ${label}`);
      } else {
        console.log(`  FAIL ${label}`);
        errors++;
      }
    } catch (e) {
      console.log(`  FAIL ${label}: ${e.message}`);
      errors++;
    }
  }
}
