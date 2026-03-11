#!/usr/bin/env node

import { Command } from 'commander';
import { init } from './init.mjs';
import { update } from './update.mjs';
import { doctor } from './doctor.mjs';

const program = new Command();

program
  .name('binaryos')
  .description('AI build orchestration framework for Claude Code')
  .version('1.0.0');

program
  .command('init')
  .description('Initialize BinaryOS in the current project')
  .action(init);

program
  .command('update')
  .description('Update framework files to the latest version')
  .option('--dry-run', 'Show changes without applying them')
  .action(update);

program
  .command('doctor')
  .description('Validate BinaryOS installation')
  .action(doctor);

program.parse();
