import { readFileSync, writeFileSync, existsSync, readdirSync, cpSync, chmodSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const FRAMEWORK_DIR = join(__dirname, '..', 'framework');

export async function update(options) {
  const projectDir = process.cwd();
  const versionFile = join(projectDir, '.binaryos', '.version');

  if (!existsSync(versionFile)) {
    console.error('  Error: BinaryOS not initialized. Run `binaryos init` first.');
    process.exit(1);
  }

  const currentVersion = readFileSync(versionFile, 'utf8').trim();
  const newVersion = JSON.parse(readFileSync(join(__dirname, '..', 'package.json'), 'utf8')).version;

  console.log(`\n  BinaryOS Update: ${currentVersion} -> ${newVersion}\n`);

  if (currentVersion === newVersion && !options.dryRun) {
    console.log('  Already up to date.');
    return;
  }

  // Framework-owned files: overwrite
  const frameworkFiles = {
    scripts: { src: 'scripts', dst: '.binaryos/scripts' },
    hooks: { src: 'hooks', dst: '.claude/hooks' },
    templates: { src: 'templates', dst: '.binaryos/templates' },
  };

  // Framework skills (overwrite SKILL.md, not delegation-template.md)
  const frameworkSkills = ['build', 'scope', 'shape', 'auto-build', 'quick-fix', 'technical-writing'];

  for (const [name, { src, dst }] of Object.entries(frameworkFiles)) {
    const srcDir = join(FRAMEWORK_DIR, src);
    const dstDir = join(projectDir, dst);
    if (!existsSync(srcDir)) continue;

    for (const file of readdirSync(srcDir)) {
      const srcPath = join(srcDir, file);
      const dstPath = join(dstDir, file);

      if (options.dryRun) {
        const changed = !existsSync(dstPath) || readFileSync(srcPath, 'utf8') !== readFileSync(dstPath, 'utf8');
        if (changed) console.log(`  Would update: ${dst}/${file}`);
        continue;
      }

      cpSync(srcPath, dstPath);
      try { chmodSync(dstPath, 0o755); } catch { /* ignore */ }
    }
    if (!options.dryRun) console.log(`  Updated ${dst}/`);
  }

  // Update framework skills (SKILL.md only, preserve delegation-template.md)
  for (const skill of frameworkSkills) {
    const srcDir = join(FRAMEWORK_DIR, 'skills', skill);
    const dstDir = join(projectDir, '.claude', 'skills', skill);
    if (!existsSync(srcDir)) continue;

    for (const file of readdirSync(srcDir)) {
      if (file === 'delegation-template.md') continue; // User-owned
      const srcPath = join(srcDir, file);
      const dstPath = join(dstDir, file);

      if (options.dryRun) {
        const changed = !existsSync(dstPath) || readFileSync(srcPath, 'utf8') !== readFileSync(dstPath, 'utf8');
        if (changed) console.log(`  Would update: .claude/skills/${skill}/${file}`);
        continue;
      }

      cpSync(srcPath, dstPath);
    }
  }

  // Update agents: replace body, preserve skills: array
  const agentsSrcDir = join(FRAMEWORK_DIR, 'agents');
  if (existsSync(agentsSrcDir)) {
    for (const file of readdirSync(agentsSrcDir)) {
      const srcPath = join(agentsSrcDir, file);
      const dstPath = join(projectDir, '.claude', 'agents', file);

      if (existsSync(dstPath)) {
        // Preserve skills: array from existing agent
        const existingContent = readFileSync(dstPath, 'utf8');
        const newContent = readFileSync(srcPath, 'utf8');

        const existingSkills = extractSkillsArray(existingContent);
        if (existingSkills) {
          // Replace skills in new content with preserved skills
          const updated = replaceSkillsArray(newContent, existingSkills);
          if (options.dryRun) {
            if (updated !== existingContent) console.log(`  Would update: .claude/agents/${file} (skills preserved)`);
          } else {
            writeFileSync(dstPath, updated);
          }
        } else {
          if (!options.dryRun) cpSync(srcPath, dstPath);
        }
      } else {
        if (!options.dryRun) cpSync(srcPath, dstPath);
      }
    }
    if (!options.dryRun) console.log('  Updated .claude/agents/ (skills arrays preserved)');
  }

  // Update version marker
  if (!options.dryRun) {
    writeFileSync(versionFile, newVersion + '\n');
    console.log(`\n  Updated to v${newVersion}`);
  }
}

export function extractSkillsArray(content) {
  // Multi-line YAML list format:
  //   skills:
  //     - skill-name
  const multiLine = content.match(/^skills:\s*\n((?:\s+-\s+.+\n)*)/m);
  if (multiLine && multiLine[1].trim()) return multiLine[0];
  return null;
}

export function replaceSkillsArray(content, skillsBlock) {
  // Replace multi-line skills block
  if (/^skills:\s*\n(?:\s+-\s+.+\n)*/m.test(content)) {
    return content.replace(/^skills:\s*\n((?:\s+-\s+.+\n)*)/m, skillsBlock);
  }
  // Replace inline empty array: skills: []
  if (/^skills:\s*\[\s*\]/m.test(content)) {
    return content.replace(/^skills:\s*\[\s*\]/m, skillsBlock.trimEnd());
  }
  return content;
}
