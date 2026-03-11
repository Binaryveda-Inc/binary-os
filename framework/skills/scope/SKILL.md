---
name: scope
description: Break a shaped pitch into vertical slices with requirements authority. Explores codebase, assesses complexity, discovers scopes, classifies NON-NEGOTIABLE vs FLEXIBLE.
disable-model-invocation: true
---

Transform a shaped pitch into buildable vertical slices with explicit cutting authority.

## Principles

- **Trust upstream.** /shape verified completeness. Do not re-extract or re-catalog.
- **Single-pass exploration.** Explore the codebase once (Step 1). Do not re-Glob or re-Grep in later steps. Pitch re-reads at decision points are expected — the pitch file is the source of truth, not conversation recall.
- **Progressive persistence.** Checkpoints at Steps 0, 1, 2, and 5. Resume reads disk, not conversation.
- **Minimal gates.** Maximum 2 interactive gates. Attention level flows to /build.

## Execution

Execute Steps 0-5 in order. Do NOT skip steps.

## Step 0: Validate

Read `$ARGUMENTS`. If empty, `AskUserQuestion` for pitch path. If name (no `/` or `.md`), scan `.binaryos/pitches/` for match. Verify `Phase: Shaped` — other phases: reject with guidance.

**Single-active-scoping:** Scan for `Phase: Scoping`. If found, offer resume or abandon (reset to Shaped).

**Resume:** If Phase is Scoping and `<!-- SCOPE WORK -->` appendix exists → read the pitch file AND `<!-- SCOPE WORK -->` appendix from disk, then resume Step 3. No appendix → restart Step 1.

Set Phase to `Scoping`.

## Step 1: Explore [AI-LED, no interaction]

**ADR awareness:** Read `docs/adr/` directory. Note active ADRs that may affect scope complexity, task boundaries, or pattern choices. Carry forward relevant constraints when discovering scopes (Step 3) and classifying requirements (Step 4).

Read the pitch file from disk. Extract: breadboard Places, Solution entities, Spike resolutions. For each Place + entity, run parallel searches:

- Read `apps` from `.binaryos/config.json` to discover app paths and their agent types
- For each app, search for modules/features matching the entity:
  - `Glob: {app.path}/src/modules/*{entity}*/**` or `{app.path}/src/features/*{entity}*/**`
  - `Grep: "{entity}" across {app.path}/src/`
- Search patterns should follow whatever module structure your project uses

Read **minimum contract files** per affected module: controllers, use-case files, hooks/repositories, app registration files (once), router config (once), repository files for affected modules (if data changes). **Positive read list only** — do not read beyond these types.

**Conditional deep exploration:** If 3+ backend modules affected OR pitch has Spike resolutions → spawn up to **2 Explore agents**. Each prompt: pitch file path, pitch title, specific modules, what to return. Batch by app.

**Checkpoint:** Append `<!-- SCOPE WORK -->` appendix: apps affected, modules (existing/new), file counts, integration map (route → endpoint → controller → model), reference patterns, risks.

## Step 2: Assess Complexity [INTERACTIVE only on mismatch]

Three dimensions, overall = **highest**:

| Dimension              | Contained   | Moderate      | Ambitious               |
| ---------------------- | ----------- | ------------- | ----------------------- |
| Files to create/modify | 1-8         | 9-20          | 21+                     |
| Modules touched        | 1           | 2-3           | 4+                      |
| Pattern novelty        | All routine | Some unknowns | Architectural decisions |

**Mismatch gate** — fires only when: (1) Ambitious + Review once, (2) Ambitious + Nice-to-have priority, or (3) Moderate + Review once + 2+ Spikes. Everything else: no gate.

Options via `AskUserQuestion`: **(a) Simplify** — propose cuts. **(b) Accept** — upgrade Attention. **(c) Abandon** — Phase: Abandoned.

**Checkpoint:** Read the pitch file. Use `Edit` to write Complexity to the Appetite section and the metadata header.

## Step 3: Discover Scopes [AI-LED, no interaction]

Read the pitch file and `<!-- SCOPE WORK -->` appendix from disk. Use these artifacts (not conversation recall) for all scope generation below.

**Generate:** Each breadboard Place mapping to a distinct backend module = one scope candidate. New DDL/database queries/shared infrastructure → Foundation scope (Scope 001).

**Merge/split:** Merge candidates sharing >50% files. Split candidates serving 2+ independent user features. One pass.

Per scope: What (1-2 sentences), Includes, Excludes, Integration Points, Demo. Target 3-7 scopes. <3 is fine. >7: merge two most similar once.

## Step 4: Classify + Prioritize [AI-LED, no interaction]

Read the pitch file from disk. Extract: Done When items, Problem statements, No-Gos, Rabbit Hole resolutions (Patch/Cut/Bound/Spike), Solution elements, Open Questions. Classify from the pitch file below, not from conversation recall.

**Requirements Authority:**

| Pitch Source                                                | Classification |
| ----------------------------------------------------------- | -------------- |
| Done When, Problem, No-Gos, Patch behaviors                 | NON-NEGOTIABLE |
| Patch named technologies, Solution elements, Open Questions | FLEXIBLE       |
| Spike: investigation                                        | NON-NEGOTIABLE |
| Spike: resulting implementation                             | FLEXIBLE       |

**Patch disambiguation:** Proper noun or version number in resolution text → that name is FLEXIBLE. Sentence without proper nouns → NON-NEGOTIABLE.

**Acceptance Criteria:** After classification, for each requirement:

- **NON-NEGOTIABLE:** MUST have an Acceptance Criterion — a concrete, testable assertion with a type tag. These drive the test-architect's acceptance test scaffolding in /build.
- **FLEXIBLE:** MAY have an Acceptance Criterion (recommended but not required).

Criteria format: `@{tag} {subject} → {assertion}`. The tag is a closed set of 8 values that maps directly to a test strategy, runner, and Gate 1 lifecycle:

| Tag           | Tier | Meaning                                                     | Test Strategy                                        | Runner                   | Gate 1 |
| ------------- | ---- | ----------------------------------------------------------- | ---------------------------------------------------- | ------------------------ | ------ |
| `@structure`  | 1    | Source file validation (existence, imports, exports)        | fs.readFileSync + regex / fs.existsSync              | Vitest                   | Red    |
| `@usecase`    | 2    | Backend business logic + I/O contract                       | NestJS TestingModule + mocked repos                  | Jest                     | Red    |
| `@ui`         | 3    | Component DOM rendering                                     | RTL render + screen.getBy/queryBy                    | Vitest                   | Red    |
| `@contract`   | 4    | Live API response shape validation                          | ky HTTP client + PKCE auth, no mocks                 | Vitest (contract config) | Green  |
| `@cascade`    | 5    | Interaction → state chain (implies MSW)                     | RTL userEvent/renderHook + MSW                       | Vitest                   | Red    |
| `@e2e`        | 6    | Live stack structural UI                                    | Playwright navigation + DOM assertions               | Playwright               | Green  |
| `@visual`     | 7    | Design token / layout compliance                            | Playwright getComputedStyle() + toHaveScreenshot()   | Playwright               | Green  |
| `@regression` | —    | Green-state preservation guard (must pass before AND after) | Any framework (`.guard.test.ts` NOT `.acceptance.*`) | Any                      | Green  |

**Cost-tier guidance:** Prefer the lowest-cost-tier tag that verifies the requirement. Use `@structure` for existence and import assertions. Escalate to `@ui` only when DOM rendering behavior matters. Escalate to `@visual` only when pixel-level design compliance matters. The tier is advisory — correctness always wins over cost.

Subject = the entity under test (endpoint, component, file path). Assertion = observable outcome. No WHEN/THEN — the arrow `→` separates subject from assertion.

Examples:

- `@usecase GetMonthlyComparison(year=2026) → monthlyData for years 2024-2026`
- `@ui /dashboard → ChartPanel + ComparisonPanel render vertically`
- `@cascade Region filter selected → Country, Marketplace narrow; Region changed → descendants clear`
- `@structure DataTable.tsx → imports DataTableCardLayout from shared; renders <DataTableCardLayout`
- `@regression Chart.tsx → DashedLinesLayer still imported and rendered`

**Tag lifecycle notes:**

- `@usecase`, `@ui`, `@cascade`, `@structure` → Gate 1 expects FAIL (red pre-implementation)
- `@contract`, `@e2e`, `@visual` → Green-state tests, Gate 1 does not apply
- `@regression` → MUST use `.guard.test.ts` file extension (NOT `.acceptance.*`) to avoid Gate 1 "tautological green" rejection

Old-format criteria without tags still work — the test-architect falls back to interpretation.

**Priority:** >50% NON-NEGOTIABLE → P0. ≤50% with at least 1 → P1. Zero → P2.

**Build order:** Foundation → P0 with Spikes → remaining P0 → P1 → P2. All start Hill: 0 (Uphill).

**v3.0 pre-computed metadata — for each scope, write:**

- **Boundary:** Line-delimited path prefixes that define the scope's file boundary. These are consumed by the orchestrator to populate `boundary.txt` at build time. Include: source directories, shared registration files, build-state paths, and the pitch file path.
- **Agent type:** Read `apps[].agent` from `.binaryos/config.json` to determine agent type per app path. Each app entry maps a filesystem path to an agent type (e.g., `backend`, `frontend`). The scope's primary directory determines its agent type.
- **Scope classification:** `backend-led`, `frontend-behavior-led`, or `design-led` — determined by the scope's dominant concern.

## Step 5: Present + Write [1 gate]

**Completeness check (autonomous):** Read the pitch file from disk. Walk every Done When, Problem, No-Go, Rabbit Hole, and Solution element from the file (not from conversation memory). Each must appear in a scope's Includes, Excludes, or Requirements table. Unaccounted → assign to best-fit scope. Fix inline.

Present summary table (`| # | Scope | P | NON-NEG | FLEX | Depends On |`). If 4+ scopes, add Mermaid dependency diagram.

**One `AskUserQuestion`:** (a) **Approved** — write. (b) **Adjust** — user describes changes. (c) **Rethink** — patch draft once; still unsatisfied → Adjust or Abandon.

**Write:** Read the pitch file and `.binaryos/templates/scope-template.md` from disk. Append `## Scopes` below `<!-- /scope appends below this line -->` following the template format. Each scope section must include: What, Hill, Depends On, Scope classification, Agent type, Boundary (as fenced code block with path prefixes), Requirements table (with R-ID column), Includes, Excludes, Integration Points, Demo. Remove `<!-- SCOPE WORK -->`. Set Phase: `Scoped`. Present: path, complexity, scope count, P0/P1/P2 breakdown, totals, build order, recommendation.

Input: $ARGUMENTS
