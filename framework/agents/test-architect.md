---
name: test-architect
description: 'Scaffolds acceptance test files from scope requirements. Writes test structure without implementation knowledge. When acceptance criteria include @tags (@usecase, @ui, @cascade, @structure, @contract, @e2e, @visual, @regression), use the tag to select test strategy, runner, and file pattern — see the tag-to-strategy mapping in the delegation prompt. @regression criteria use .guard.test.ts (NOT .acceptance.*) to avoid Gate 1 conflict.'
tools: Read, Glob, Grep, Write, Bash
model: opus
permissionMode: acceptEdits
skills: []
---
