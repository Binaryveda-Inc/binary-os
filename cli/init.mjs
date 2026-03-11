import { readFileSync, writeFileSync, mkdirSync, cpSync, existsSync, readdirSync, chmodSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { execSync } from 'node:child_process';
import { input, select, confirm } from '@inquirer/prompts';

const __dirname = dirname(fileURLToPath(import.meta.url));
const FRAMEWORK_DIR = join(__dirname, '..', 'framework');

export async function init() {
  const projectDir = process.cwd();

  console.log('\n  BinaryOS — AI Build Orchestration Framework\n');

  // 1. Check prerequisites
  if (!existsSync(join(projectDir, '.git'))) {
    console.error('  Error: Not a git repository. Run `git init` first.');
    process.exit(1);
  }

  if (existsSync(join(projectDir, '.binaryos', 'config.json'))) {
    const overwrite = await confirm({ message: 'BinaryOS is already initialized. Reinitialize?', default: false });
    if (!overwrite) {
      console.log('  Aborted.');
      return;
    }
  }

  // 2. Detect project type
  const detected = detectProject(projectDir);
  console.log(`  Detected: ${detected.type || 'unknown project type'}`);
  if (detected.packageManager) console.log(`  Package manager: ${detected.packageManager}`);

  // 3. Configure base branch
  const baseBranch = await input({
    message: 'Base branch for builds:',
    default: detected.defaultBranch || 'main'
  });

  // 4. Configure forge
  const forge = await select({
    message: 'Git forge:',
    choices: [
      { name: 'GitHub', value: 'github' },
      { name: 'GitLab', value: 'gitlab' },
      { name: 'Bitbucket', value: 'bitbucket' },
    ],
    default: detected.forge || 'github'
  });

  // 5. Configure apps
  const apps = [];
  let addMore = true;

  while (addMore) {
    const appName = await input({ message: 'App name (e.g., api, web, mobile):' });
    const appPath = await input({ message: `Path for ${appName}:`, default: appName === '.' ? '.' : `apps/${appName}` });
    const appType = await input({ message: `Type for ${appName} (e.g., backend, frontend, flutter, cli):` });
    const agentName = await input({
      message: `Agent for ${appName} (e.g., backend, frontend, or custom):`,
      default: appType === 'frontend' ? 'frontend' : 'backend'
    });
    const devCommand = await input({ message: `Dev command for ${appName} (or "null" for none):`, default: 'dev' });
    const testCommand = await input({ message: `Test command for ${appName}:`, default: 'test' });
    const envFiles = await input({ message: `Env files for ${appName} (comma-separated, or empty):`, default: '.env.local' });

    apps.push({
      name: appName,
      path: appPath,
      type: appType,
      agent: agentName,
      env_files: envFiles ? envFiles.split(',').map(s => s.trim()).filter(Boolean) : [],
      dev_command: devCommand === 'null' ? null : devCommand,
      test_command: testCommand
    });

    addMore = await confirm({ message: 'Add another app?', default: false });
  }

  // 6. Configure commands
  const commands = await configureCommands(detected);

  // 7. Configure type bridge
  const needsBridge = await confirm({ message: 'Does this project need a type generation bridge (e.g., OpenAPI -> frontend types)?', default: false });
  let typeBridge = [];
  if (needsBridge) {
    let addBridge = true;
    while (addBridge) {
      const filter = await input({ message: 'App filter for bridge step:' });
      const command = await input({ message: 'Bridge command:' });
      typeBridge.push({ filter, command });
      addBridge = await confirm({ message: 'Add another bridge step?', default: false });
    }
  }

  // 8. Generate config
  const config = {
    wave_verification: 'final',
    simplify: 'off',
    models: { default: 'opus', explore: 'haiku' },
    escalation: { max_scope_retries: 2, scope_timeout_minutes: 30 },
    concurrency: { max_sessions: 20, max_parallel: 2 },
    quality: { coverage_threshold: 70, max_task_files: 30, max_tasks_per_scope: 6 },
    base_branch: baseBranch,
    forge,
    timeouts: { server_startup_seconds: 90, git_mutex_seconds: 120 },
    apps,
    type_bridge: typeBridge,
    commands
  };

  // 9. Scaffold directories
  console.log('\n  Scaffolding...\n');

  const dirs = [
    '.binaryos/pitches',
    '.binaryos/laundry',
    '.binaryos/build-state',
    '.binaryos/scripts',
    '.binaryos/templates',
    '.claude/hooks',
    '.claude/agents',
    '.claude/skills/build',
    '.claude/skills/scope',
    '.claude/skills/shape',
    '.claude/skills/auto-build',
    '.claude/skills/quick-fix',
    '.claude/skills/technical-writing',
  ];

  for (const dir of dirs) {
    mkdirSync(join(projectDir, dir), { recursive: true });
  }

  // 10. Write config
  writeFileSync(
    join(projectDir, '.binaryos', 'config.json'),
    JSON.stringify(config, null, 2) + '\n'
  );
  console.log('  Created .binaryos/config.json');

  // 11. Copy framework files
  copyFrameworkFiles(projectDir);

  // 12. Merge settings.json
  mergeSettings(projectDir, config);

  // 13. Write .gitignore for build-state
  writeFileSync(
    join(projectDir, '.binaryos', 'build-state', '.gitignore'),
    '# Build state is ephemeral — do not commit\n*\n!.gitignore\n'
  );
  console.log('  Created .binaryos/build-state/.gitignore');

  // 14. Write version marker
  const version = JSON.parse(readFileSync(join(__dirname, '..', 'package.json'), 'utf8')).version;
  writeFileSync(join(projectDir, '.binaryos', '.version'), version + '\n');
  console.log('  Created .binaryos/.version');

  // 15. Generate delegation template skeleton
  generateDelegationTemplate(projectDir, config);

  console.log('\n  BinaryOS initialized successfully.');
  console.log('  Run /shape in Claude Code to create your first pitch.\n');
}

export function detectProject(dir) {
  const result = { type: null, packageManager: null, defaultBranch: 'main', forge: 'github' };

  if (existsSync(join(dir, 'package.json'))) {
    result.type = 'node';
    if (existsSync(join(dir, 'pnpm-workspace.yaml')) || existsSync(join(dir, 'pnpm-lock.yaml'))) {
      result.packageManager = 'pnpm';
    } else if (existsSync(join(dir, 'yarn.lock'))) {
      result.packageManager = 'yarn';
    } else if (existsSync(join(dir, 'bun.lockb'))) {
      result.packageManager = 'bun';
    } else {
      result.packageManager = 'npm';
    }
  } else if (existsSync(join(dir, 'pubspec.yaml'))) {
    result.type = 'flutter';
    result.packageManager = 'flutter';
  } else if (existsSync(join(dir, 'pyproject.toml')) || existsSync(join(dir, 'setup.py'))) {
    result.type = 'python';
  } else if (existsSync(join(dir, 'go.mod'))) {
    result.type = 'go';
  } else if (existsSync(join(dir, 'Cargo.toml'))) {
    result.type = 'rust';
  }

  // Detect forge from git remote
  try {
    const remote = execSync('git remote get-url origin 2>/dev/null', { cwd: dir, encoding: 'utf8' }).trim();
    if (remote.includes('gitlab')) result.forge = 'gitlab';
    else if (remote.includes('bitbucket')) result.forge = 'bitbucket';
    else result.forge = 'github';
  } catch {
    // No remote configured
  }

  return result;
}

async function configureCommands(detected) {
  const pm = detected.packageManager || 'npm';

  const defaults = {
    pnpm: {
      build: 'pnpm build',
      install: 'pnpm install --frozen-lockfile',
      verify: 'pnpm check-types',
      lint: 'pnpm lint',
      format_check: 'pnpm format:check',
      format_write: 'pnpm format --write',
      test: 'pnpm test',
      run_filter: 'pnpm --filter {name}'
    },
    npm: {
      build: 'npm run build',
      install: 'npm ci',
      verify: 'npm run check-types',
      lint: 'npm run lint',
      format_check: 'npm run format:check',
      format_write: 'npm run format --',
      test: 'npm test',
      run_filter: 'cd {path} &&'
    },
    yarn: {
      build: 'yarn build',
      install: 'yarn install --frozen-lockfile',
      verify: 'yarn check-types',
      lint: 'yarn lint',
      format_check: 'yarn format:check',
      format_write: 'yarn format --write',
      test: 'yarn test',
      run_filter: 'yarn workspace {name}'
    },
    flutter: {
      build: 'flutter build',
      install: 'flutter pub get',
      verify: 'dart analyze',
      lint: 'dart analyze',
      format_check: 'dart format --set-exit-if-changed .',
      format_write: 'dart format .',
      test: 'flutter test',
      run_filter: 'cd {path} &&'
    }
  };

  const d = defaults[pm] || defaults.npm;

  const useDefaults = await confirm({
    message: `Use default ${pm} commands? (${d.build}, ${d.verify}, etc.)`,
    default: true
  });

  if (useDefaults) return d;

  return {
    build: await input({ message: 'Build command:', default: d.build }),
    install: await input({ message: 'Install command:', default: d.install }),
    verify: await input({ message: 'Verify/compile command:', default: d.verify }),
    lint: await input({ message: 'Lint command:', default: d.lint }),
    format_check: await input({ message: 'Format check command:', default: d.format_check }),
    format_write: await input({ message: 'Format write command:', default: d.format_write }),
    test: await input({ message: 'Test command:', default: d.test }),
    run_filter: await input({ message: 'Per-app run template (use {name} or {path}):', default: d.run_filter })
  };
}

function copyFrameworkFiles(projectDir) {
  // Scripts
  const scriptsDir = join(FRAMEWORK_DIR, 'scripts');
  if (existsSync(scriptsDir)) {
    for (const file of readdirSync(scriptsDir)) {
      const src = join(scriptsDir, file);
      const dst = join(projectDir, '.binaryos', 'scripts', file);
      cpSync(src, dst);
      try { chmodSync(dst, 0o755); } catch { /* ignore */ }
    }
    console.log('  Copied scripts -> .binaryos/scripts/');
  }

  // Hooks
  const hooksDir = join(FRAMEWORK_DIR, 'hooks');
  if (existsSync(hooksDir)) {
    for (const file of readdirSync(hooksDir)) {
      const src = join(hooksDir, file);
      const dst = join(projectDir, '.claude', 'hooks', file);
      cpSync(src, dst);
      try { chmodSync(dst, 0o755); } catch { /* ignore */ }
    }
    console.log('  Copied hooks -> .claude/hooks/');
  }

  // Agents
  const agentsDir = join(FRAMEWORK_DIR, 'agents');
  if (existsSync(agentsDir)) {
    for (const file of readdirSync(agentsDir)) {
      const src = join(agentsDir, file);
      const dst = join(projectDir, '.claude', 'agents', file);
      cpSync(src, dst);
    }
    console.log('  Copied agents -> .claude/agents/');
  }

  // Framework skills
  const skillsDir = join(FRAMEWORK_DIR, 'skills');
  if (existsSync(skillsDir)) {
    for (const skillName of readdirSync(skillsDir)) {
      const skillSrcDir = join(skillsDir, skillName);
      const skillDstDir = join(projectDir, '.claude', 'skills', skillName);
      mkdirSync(skillDstDir, { recursive: true });
      for (const file of readdirSync(skillSrcDir)) {
        cpSync(join(skillSrcDir, file), join(skillDstDir, file));
      }
    }
    console.log('  Copied skills -> .claude/skills/');
  }

  // Templates
  const templatesDir = join(FRAMEWORK_DIR, 'templates');
  if (existsSync(templatesDir)) {
    for (const file of readdirSync(templatesDir)) {
      cpSync(join(templatesDir, file), join(projectDir, '.binaryos', 'templates', file));
    }
    console.log('  Copied templates -> .binaryos/templates/');
  }
}

export function mergeSettings(projectDir, config) {
  const settingsPath = join(projectDir, '.claude', 'settings.json');
  let settings = {};

  if (existsSync(settingsPath)) {
    try {
      settings = JSON.parse(readFileSync(settingsPath, 'utf8'));
    } catch {
      console.warn('  Warning: Could not parse existing settings.json. Creating new one.');
    }
  }

  // Build SubagentStop matcher from configured agents
  const agentNames = [...new Set(config.apps.map(a => a.agent))];
  agentNames.push('test-architect');
  const agentMatcher = agentNames.join('|');

  // Resolve forge CLI command for format command
  const formatCmd = config.commands.format_write || 'echo "no formatter configured"';

  // Merge hooks (additive — preserve existing)
  if (!settings.hooks) settings.hooks = {};

  // PreToolUse: boundary enforcement
  if (!settings.hooks.PreToolUse) settings.hooks.PreToolUse = [];
  const hasBoundaryHook = settings.hooks.PreToolUse.some(h =>
    h.hooks?.some(hh => hh.command?.includes('enforce-boundary'))
  );
  if (!hasBoundaryHook) {
    settings.hooks.PreToolUse.push({
      matcher: 'Write|Edit|MultiEdit',
      hooks: [{
        type: 'command',
        command: '"$CLAUDE_PROJECT_DIR"/.claude/hooks/enforce-boundary.sh'
      }]
    });
  }

  // PostToolUse: auto-format
  if (!settings.hooks.PostToolUse) settings.hooks.PostToolUse = [];
  const hasFormatHook = settings.hooks.PostToolUse.some(h =>
    h.hooks?.some(hh => hh.command?.includes('format'))
  );
  if (!hasFormatHook) {
    settings.hooks.PostToolUse.push({
      matcher: 'Write|Edit|MultiEdit',
      hooks: [{
        type: 'command',
        command: `FILE_PATH=$(jq -r '.tool_input.file_path // empty' < /dev/stdin); [[ "$FILE_PATH" == *.md ]] && exit 0; cd "$CLAUDE_PROJECT_DIR" && ${formatCmd} "$FILE_PATH" 2>/dev/null; exit 0`
      }]
    });
  }

  // SubagentStop: quality gates
  if (!settings.hooks.SubagentStop) settings.hooks.SubagentStop = [];
  const hasGateHook = settings.hooks.SubagentStop.some(h =>
    h.hooks?.some(hh => hh.command?.includes('subagent-stop'))
  );
  if (!hasGateHook) {
    settings.hooks.SubagentStop.push({
      matcher: agentMatcher,
      hooks: [{
        type: 'command',
        command: '"$CLAUDE_PROJECT_DIR"/.claude/hooks/subagent-stop.sh'
      }]
    });
  }

  // StatusLine
  if (!settings.statusLine) {
    settings.statusLine = {
      type: 'command',
      command: '"$CLAUDE_PROJECT_DIR"/.claude/hooks/statusline-context.sh'
    };
  }

  writeFileSync(settingsPath, JSON.stringify(settings, null, 2) + '\n');
  console.log('  Merged hooks -> .claude/settings.json');
}

function generateDelegationTemplate(projectDir, config) {
  const appList = config.apps.map(a =>
    `${a.path}${a.path.endsWith('/') ? '' : '/'}     -> ${a.type} (${a.name})`
  ).join('\n');

  const template = `# Builder Sub-Agent — Static Instructions

Read these instructions once. They apply to every task you execute.

## Project Structure

\`\`\`
${appList}
\`\`\`

## Working Directory

All your work MUST happen in the worktree path specified in the task spec. \`cd\` there before any Bash commands. All \`Write\`/\`Edit\` file paths must be absolute within this directory. The main repository directory is on ${config.base_branch} — do NOT modify files there.

## Coding Conventions

<!-- Add your project-specific coding conventions here -->
<!-- These conventions should match your domain skills -->

## Test Patterns

- **Acceptance tests** (\`.acceptance.*\`) are IMMUTABLE. Read them to understand requirements. Write implementation that makes them pass. Do not modify them.
- **Unit tests** (\`*.spec.ts\`, \`*.test.ts\`) are supplementary. Write them for complex logic.

## Commit Message Format

\`\`\`
scope({pitch-name}): {task description}
\`\`\`

One commit per task. Commit all changes before completing.

## Report Format

When completing your task, write a report file at the path specified in your task spec file. Write valid JSON — the file is validated by \`jq\` at gate time.

\`\`\`json
{
  "requirements_addressed": ["R-1", "R-2"],
  "additional_behavior": "none",
  "files_changed": ["src/foo.ts", "src/bar.ts"],
  "commit_sha": "abc1234def5678"
}
\`\`\`

- \`requirements_addressed\`: array of R-ID strings you implemented (must be a subset of assigned R-IDs)
- \`additional_behavior\`: anything beyond the task description, or \`"none"\`
- \`files_changed\`: array of file path strings you created or modified
- \`commit_sha\`: the commit SHA of your work

## What NOT to Do

- Do not modify files outside your boundary
- Do not modify or create \`.acceptance.*\` or \`.visual.spec.ts\` files
- Do not modify files listed in \`test-infrastructure.txt\`
- Do not leave debugging artifacts, console.log statements, or TODO comments
- Do not modify the pitch file or build state files
`;

  const dstDir = join(projectDir, '.claude', 'skills', 'build');
  mkdirSync(dstDir, { recursive: true });
  writeFileSync(join(dstDir, 'delegation-template.md'), template);
  console.log('  Generated .claude/skills/build/delegation-template.md');
}
