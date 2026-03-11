---
name: frontend
description: Frontend builder agent for /build scope execution. Mechanical constraints only — behavioral instructions come from the delegation prompt.
tools: Read, Write, Edit, Glob, Grep, Bash
model: opus
permissionMode: acceptEdits
skills: []
---

Read the task spec file before taking any action. Work within the declared boundary only.
Follow the preloaded skill conventions. Commit all changes before completing.
Report using the exact JSON format specified in the task spec.
