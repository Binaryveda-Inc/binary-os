---
name: shape
description: Shape raw ideas into bounded pitches. Collaborative conversation that catalogs details, sets boundaries, finds elements, addresses risks, and writes a pitch ready for /scope.
disable-model-invocation: true
---

Transform a raw idea into a bounded, de-risked pitch through collaborative conversation.

## Principles

- **Rough in form, precise in substance.** No wireframes, no code, no pixel specs. Every business rule, workflow, edge case and constraint from the input preserved.
- **Content preservation.** A pitch that loses input details is a failed pitch. "Concise" means no wasted words, not fewer details.
- **Progressive persistence.** State moves to disk at every gate. Each step reads inputs from the pitch file, not conversation recall. If a session ends mid-shaping, `/shape {pitch-file-path}` resumes from the first empty section.
- **No prerequisites.** No manifesto, mandate or guide loading. Principles are baked into the protocol.

## Execution

Execute steps 0-7 in order. Do NOT skip steps or jump ahead. Each step's output feeds the next.

## Step 0: Resolve Input

If `$ARGUMENTS` is empty, use `AskUserQuestion` to ask the user to describe their idea. Do NOT proceed with empty input.

**ADR awareness:** Read `docs/adr/` directory. Review active ADRs for constraints that may affect the incoming pitch. Carry forward relevant constraints when identifying risks (Step 4) and setting boundaries (Step 2).

If the input looks like a file path (contains `/` or ends in `.md`), read it. If unreadable, report and stop.

If plain text, use directly. Scan for Figma URLs (`figma.com`). If present, flag as **design-informed** and for each URL, capture:

- The URL itself
- Its surrounding context label (what the user said about it)
- Which part of the requirement it covers (e.g., "login flow", "dashboard layout", "settings page")

Do not invoke Figma MCP during shaping — design extraction is deferred to /scope for determinism. The user will describe the designs through conversation.

**Single-active-shaping:** Before starting, scan `.binaryos/pitches/` for any file with `Phase: Shaping`. If found, use `AskUserQuestion`: "A shaping session is already in progress: [path]. Resume it, or abandon it and start fresh?" If resume, redirect to the resume path below. If abandon, set the old pitch's Phase to Abandoned and proceed with the new input.

**Resume:** If the input is a path to an existing pitch file with `Phase: Shaping`, read it. Identify which sections are populated vs. empty/template-default. Resume from the first empty section's corresponding step (Problem/Appetite → Step 2, Solution → Step 3, Rabbit Holes → Step 4, Done When → Step 5). If a `<!-- SHAPING CATALOG -->` appendix exists, use it as the completeness baseline. Skip completed steps.

## Step 1: Catalog [LINCHPIN]

Extract every detail from the input into categories:

- **Business Context** — rules, constraints, requirements
- **Users and Workflows** — personas, roles, journeys
- **Technical Context** — integrations, APIs, data sources, constraints
- **Edge Cases** — exceptions, alternative scenarios
- **Domain Terms** — definitions, domain-specific concepts
- **Design Assets** — Figma URLs with context labels, mockup references, screenshots. For design-informed inputs, also capture what the user describes about each design:
  - **Screens mentioned**: named screens/pages the user references
  - **Components described**: UI elements the user calls out (tables, forms, modals, etc.)
  - **Flow described**: navigation sequence the user explains

Present the catalog. Use `AskUserQuestion` to ask: "Does this capture everything? What is missing?" Do NOT proceed until the user confirms. If the user provides corrections or additions, incorporate them and re-present before proceeding.

This catalog is the completeness checklist for the entire pitch.

**Checkpoint:** Create the pitch file. Read `.binaryos/templates/pitch-template.md`, scan `.binaryos/pitches/` for the next serial number (zero-padded to 3 digits), create the directory if needed. Use `Write` to save the pitch with: (1) title and metadata header (Phase: Shaping, Priority/Attention/Complexity as TBD), and (2) a `<!-- SHAPING CATALOG -->` appendix at the bottom containing the confirmed catalog. Use `AskUserQuestion` to confirm the file name if ambiguous.

## Step 2: Set Boundaries [INTERACTIVE]

Five dimensions must be covered:

| Dimension  | Question                              |
| ---------- | ------------------------------------- |
| Actor      | Who has this problem?                 |
| Context    | When in their workflow does it occur? |
| Goal       | What are they trying to accomplish?   |
| Status quo | How do they work around it today?     |
| Appetite   | What priority and attention level?    |

**Design-informed adaptation:** If the input is flagged as design-informed, the designs likely answer Context ("when in workflow") and Goal ("what they're accomplishing") — review Design Assets for these answers before asking. Ask the user to confirm what the designs show for these dimensions rather than asking open-ended questions.

**Adaptive:** Review the catalog. Mark dimensions already answered by the input. Use `AskUserQuestion` to ask ONLY about gaps. If the catalog reveals domain-specific unknowns beyond the five (regulatory, tenant, compliance), ask those too. If more than 4 questions are needed, split into multiple `AskUserQuestion` calls (max 4 questions per call).

**Appetite is always asked** — it is a decision, not a fact. Before asking, scan the catalog for appetite signals (e.g., "critical for launch" → Must-have, "I'll review each scope" → Review per scope). If signals are found, pre-fill those values and ask the user to confirm or change. If no signals, ask from scratch. Use `AskUserQuestion` with options:

- **Priority:** Must-have, Should-have, or Nice-to-have?
- **Attention:** Review once, Review per scope, or Hands-on throughout?

Complexity is TBD — discovered during /scope after codebase exploration.

Gate: All five dimensions covered. Do NOT proceed until the user has answered. Sources may be input, catalog or direct answers. If the user provides corrections or additions, incorporate them and re-present before proceeding.

**Checkpoint:** Read the pitch file. Use `Edit` to populate Problem and Appetite sections from confirmed boundary answers. Update the metadata header (Priority, Attention).

## Step 3: Find Elements [INTERACTIVE]

Create solution elements at the right level of abstraction.

**Selection criteria:** Use breadboard when the catalog contains user journeys or multi-step workflows. Use fat marker when the catalog describes UI layout or spatial arrangement. Both may apply to the same pitch — use each where it fits.

**Fallback for non-UI inputs:** If the input describes neither user journeys nor spatial layout (e.g., API endpoints, data pipelines, infrastructure, CLI tools), use a breadboard showing the system interaction flow: services or components as Places, API calls or data exchanges as Affordances.

**Breadboard** (mandatory for flows) — use Mermaid flowchart syntax (GitLab renders natively):

```mermaid
flowchart TD
    A[Place Name] -->|"Affordance label"| B[Next Place]
    A -->|"Another affordance"| C[Another Place]
    B -->|"Affordance label"| D[Final Place]
```

Breadboard constraint: Nodes are ONLY Places (screens, dialogs, menus). Edge labels are ONLY Affordances (buttons, fields, links). Do not add decision nodes, conditionals, or data flow.

**Fat marker sketch** (for layout):

```
┌─────────────────────────┐
│  [Header Area]          │
├────────┬────────────────┤
│ Sidebar│  Main Content  │
└────────┴────────────────┘
```

At least one diagram is mandatory. If Figma URLs exist:

- Reference them as the **design source of truth** in the pitch's Design References section.
- Derive the breadboard from the user's description of the designs — map described screens to Place nodes, described interactions to Affordances.
- If the user described layout structure, create a fat marker sketch reflecting their description.
- Write diagrams to the pitch file first (see Checkpoint below), then ask the user to preview: "Based on your description of the Figma designs, I've written the navigation flow to the pitch file. Open it to preview. Does this match your designs?"

Answer: where does it fit in the system, how users reach it, key interactions, where it takes users next.

**Checkpoint (write-first):** Read the pitch file. Use `Edit` to populate the Solution section: UX Flow, Breadboard, Fat Marker Sketch, and Design References (if applicable). The pitch file must be written BEFORE review — terminal output cannot render Mermaid diagrams visually.

**Review:** After writing the pitch file, tell the user: "Open the pitch file to preview the breadboard diagram: `{pitch-file-path}`". Then use `AskUserQuestion` to ask: "Does this navigation flow capture the key interactions? Select any diagrams that need revision." Provide options for each diagram type presented (e.g., "Breadboard is accurate", "Fat marker is accurate", "Breadboard needs changes", "Fat marker needs changes") with `multiSelect: true`. If the user flags inaccuracies, revise the diagrams in the pitch file via `Edit` and ask the user to re-preview. Repeat until approved, then proceed to Step 4.

## Step 4: Address Risks [INTERACTIVE]

### Phase A — AI discovers risks (no user interaction)

**Optional technical validation:** If the catalog contains technical integrations, API dependencies, or infrastructure changes, use the Explore agent (via Agent tool with `subagent_type="Explore"`) to verify key technical assumptions before risk identification. In the Explore agent's prompt, include: the relevant catalog items from Step 1, the solution elements from Step 3, and the specific technical assumption to validate. The Explore agent has no access to the conversation history or pitch context — everything it needs must be in the prompt. Skip this if the pitch is purely UI/workflow.

For each use case in the catalog, trace it through the solution elements from Step 3. Identify risks by examining:

- Technical assumptions that have not been validated
- Design problems with no sketched solution
- Interdependencies between components
- Edge cases that could derail the timeline
- Areas where the solution requires capabilities not yet proven in the codebase

For each risk, propose a resolution:

- **Patch** — solve it with a specific constraint
- **Cut** — remove the risky element from scope
- **Bound** — declare it out of scope explicitly
- **Spike** — flag for technical investigation during building (shaping cannot resolve this)

**Spike vs. Patch:** Use Spike only when the resolution depends on information obtainable solely through hands-on technical work — code investigation, prototyping, integration testing, or expert validation. If a concrete constraint resolves the risk without investigation, use Patch. Spike is not a hedge — it is an admission that shaping cannot resolve this risk and building must investigate first.

Each Spike must include three metadata fields:

- **Investigate:** what specifically needs to be determined (framed as a question)
- **Success Criteria:** what finding would prove the risk is resolved
- **Boundary:** `[Depth: read-only | prototype | integration]` — what's in scope and what's explicitly excluded from the investigation

Every use case must produce at least one risk assessment. If no risks are identified for a use case, state: "No risks identified for [use case] — [reasoning]."

### Phase B — User confirms resolutions (interactive)

Present all discovered risks with proposed resolutions in a numbered list. For Spike resolutions, show the Investigate, Success Criteria, and Boundary fields inline so the user can evaluate whether a spike is truly necessary vs. a Patch with a reasonable assumption. Use a single `AskUserQuestion` with `multiSelect: true` listing all risks that need resolution changes. The user selects which risks they want to adjust — only drill into flagged risks with follow-up questions. Unselected risks keep their proposed resolutions. If the user provides corrections, incorporate them before proceeding. Do NOT proceed to Step 5 until all risks are resolved.

**Spike count gate:** After user confirmation, if more than 2 risks are flagged as Spike, warn: "This pitch has [N] spikes, which suggests the problem space may not be well enough understood for shaping." Use `AskUserQuestion` to offer: (a) convert some spikes to Patches with reasonable assumptions, (b) cut the risky elements, or (c) proceed as-is.

If no risks are discovered after thorough analysis, state that explicitly with reasoning and proceed to Step 5.

**Checkpoint:** Read the pitch file. Use `Edit` to populate Rabbit Holes and No-Gos sections.

## Step 5: Complete Pitch

Read the pitch file from disk — it contains: metadata, Problem, Appetite, Solution, Rabbit Holes, No-Gos, and the catalog appendix. Populate the remaining sections:

1. **Done When** — primary criterion, user indicators, business indicators
2. **Open Questions** — minor unknowns for builders
3. **Dependencies** — prerequisites that block building (delete section if none)

Use `Edit` to add these sections. Verify every pitch template section is present.

## Step 6: Self-Verify

Read the pitch file AND the `<!-- SHAPING CATALOG -->` appendix. Walk every catalog item from the appendix (not from conversation memory):

- Item appears in the pitch (which section), OR
- Item is in No-Gos with reason, OR
- Item is in Open Questions for builders

If any item is unaccounted for, use the `Edit` tool to fix gaps in the pitch file immediately. Do not present gaps to the user — fix them.

**Spike completeness:** For every Spike resolution in Rabbit Holes, verify all three fields are present and non-empty: Investigate, Success Criteria, Boundary. A Spike missing any field is incomplete shaping — fix it using the `Edit` tool.

**Dependencies check:** If the catalog contains external service integrations, API dependencies, or infrastructure prerequisites, verify they appear in Dependencies or are accounted for in the pitch.

Verify: at least one diagram present. Rough in form, precise in substance.

After verification, use `Edit` to remove the `<!-- SHAPING CATALOG -->` appendix. It is a working artifact that does not ship in the final pitch.

## Step 7: Finalize

Use the `Edit` tool to update the Phase field from **Shaping** to **Shaped** in the pitch file. Present:

- File path
- One-sentence summary (problem + appetite)
- Key solution elements
- Main risks addressed
- Spikes requiring investigation (list each with its boundary, or "None")
- Critical no-gos
- Recommendation: ready to scope, or needs more shaping

Input: $ARGUMENTS
