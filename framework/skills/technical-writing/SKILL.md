---
name: technical-writing
description: Structured writing methodology for document review and editorial guidance.
user-invocable: false
---

# Technical Writing — Structured Methodology

## Writing Standards

All written output must be unambiguous, clear and free of redundancy. Do not use contractions. Never use Oxford commas.

### Code Artifacts

Commit messages, code comments, PR descriptions, CLI output, error messages.

- Spartan tone. Minimum viable words
- State what changed and why. Omit preamble

### Shape Up Documents

Pitches, scope sections, Build Log entries, ADRs.

- Preserve detail that explains _why_, _what tradeoffs exist_ and _what was considered and rejected_
- Name specific systems, endpoints, personas and failure modes — never generalize
- Include alternative flows, edge cases and risk context when they affect appetite or feasibility
- Quantify where possible: user counts, response times, frequency of occurrence
- A pitch that reads like a bullet list has failed. The reader should understand the problem deeply enough to bet on it without asking follow-up questions

## Pyramid Principle

The Pyramid Principle (Barbara Minto) is the governing framework for all structured writing. Every document answers a question. The answer comes first. Supporting arguments follow in logically grouped, mutually exclusive layers.

### Core Structure

```
         ┌─────────────┐
         │  Key Message │  ← Answer the governing question
         └──────┬──────┘
       ┌────────┼────────┐
  ┌────┴────┐ ┌─┴──┐ ┌──┴────┐
  │ Group A │ │ B  │ │  C    │  ← Supporting arguments (MECE)
  └────┬────┘ └─┬──┘ └──┬────┘
    ┌──┴──┐  ┌──┴──┐  ┌─┴───┐
    │facts│  │facts│  │facts│  ← Evidence / data
    └─────┘  └─────┘  └─────┘
```

### Three Tests

Every node in the pyramid must pass all three:

1. **Answer test** — Does this node answer the question implied by its parent?
2. **Grouping test** — Are sibling nodes at the same level of abstraction?
3. **Ordering test** — Are siblings sequenced by a single logical principle?

### Vertical Relationship

Parent nodes summarize their children. A reader should be able to read only parent-level nodes and get the full argument. Children exist to prove or elaborate, not to introduce new top-level claims.

**Test:** Cover the children — does the parent still make its claim? If not, the parent is a label, not a summary.

### Horizontal Relationship

Sibling nodes are either:

- **Deductive** — premise → premise → conclusion (use sparingly; only when the logical chain itself is the point)
- **Inductive** — grouped observations that share a property (preferred for most documents)

### Four Valid Orderings for Siblings

| Ordering      | When to Use                       | Example                                                           |
| ------------- | --------------------------------- | ----------------------------------------------------------------- |
| Chronological | Process steps, migration phases   | Build phases (shape → scope → build)                              |
| Structural    | Parts of a system, layers         | Clean Architecture layers (domain → application → infrastructure) |
| Comparative   | Ranking by importance or priority | Data quality tiers (Primary > Modeled > Default)                  |
| Causal        | Problem → cause → solution        | Pitch: problem → appetite → solution                              |

### Anti-Patterns

| Anti-Pattern                     | Symptom                                                                       | Fix                                        |
| -------------------------------- | ----------------------------------------------------------------------------- | ------------------------------------------ |
| **Buried lead**                  | Real conclusion appears in paragraph 3                                        | Move conclusion to first sentence          |
| **Category label as parent**     | Parent says "Authentication" instead of "Authentication must migrate to JWKS" | Rewrite parent as actionable claim         |
| **Mixed abstraction**            | High-level strategy and implementation detail as siblings                     | Split into separate pyramid levels         |
| **Narrative drift**              | Document starts answering one question, ends answering another                | Re-anchor to governing question            |
| **List masquerading as pyramid** | Bullet list with no grouping logic                                            | Apply MECE grouping, then summarize groups |

For extended examples and introduction construction walkthrough, see `pyramid-principle.md` in this directory.

## MECE Validation

MECE (Mutually Exclusive, Collectively Exhaustive) validates horizontal groupings — sibling nodes in the pyramid.

### Mutually Exclusive Checklist

- [ ] No item could logically belong to two groups simultaneously
- [ ] Removing any item would leave no orphaned facts assigned to it
- [ ] The boundary between adjacent groups is a clear, testable criterion (not subjective)

### Collectively Exhaustive Checklist

- [ ] Every relevant fact or argument has a home in exactly one group
- [ ] No plausible counter-argument or edge case is left unaddressed
- [ ] The groups span the full scope implied by the parent claim

### Common MECE Failure Patterns

| Failure                 | Where It Appears         | Root Cause                                                 | Fix                                           |
| ----------------------- | ------------------------ | ---------------------------------------------------------- | --------------------------------------------- |
| Overlapping scopes      | Pitch scope boundaries   | Two scopes both include "error handling" for the same flow | Define explicit inclusion/exclusion per scope |
| Missing edge case group | ADR alternatives section | Only happy-path alternatives considered                    | Add "rejected because of edge case X" group   |
| Ambiguous audience      | README sections          | Section serves both developers and operators               | Split into audience-specific sections         |
| Mixed granularity       | Scope task lists         | Some tasks are 2 hours, others are 2 days                  | Normalize to consistent time horizon          |

### Applying MECE to Document Structure

1. State the parent claim
2. List all supporting points
3. Group by a single, explicit dimension
4. Test ME: challenge each boundary — find one fact that could belong to two groups
5. Test CE: name what is missing — if you cannot, the grouping is exhaustive
6. If grouping fails, choose a different dimension and repeat

## SCR Framework

SCR (Situation-Complication-Resolution) structures introductions. It replaces ad-hoc openings with a predictable pattern that orients the reader before the pyramid begins.

### Elements

| Element          | Purpose                                            | Length Guide  |
| ---------------- | -------------------------------------------------- | ------------- |
| **Situation**    | Uncontroversial context the reader already accepts | 1-2 sentences |
| **Complication** | The change, problem or tension that demands action | 1-2 sentences |
| **Resolution**   | The answer (becomes the pyramid's key message)     | 1 sentence    |

### Document Type Mapping

| Document Type | Situation                                        | Complication                                     | Resolution                                |
| ------------- | ------------------------------------------------ | ------------------------------------------------ | ----------------------------------------- |
| **Pitch**     | Current state of the system or user experience   | What is broken, missing or risky                 | The shaped solution (appetite + approach) |
| **ADR**       | Current architecture and the forces acting on it | The technical decision that must be made         | The chosen option with rationale          |
| **Scope**     | What the pitch decided                           | What must be true for the scope to ship          | Ordered task list with requirements       |
| **Build Log** | Previous scope state                             | What changed during execution                    | Decisions, cuts, learnings recorded       |
| **README**    | What the project/module does                     | What a reader needs to know to use or contribute | Setup instructions or API reference       |
| **Changelog** | Previous state                                   | What changed and why                             | New behavior or capability                |

### SCR Anti-Patterns

| Anti-Pattern             | Symptom                                                 | Fix                                                                      |
| ------------------------ | ------------------------------------------------------- | ------------------------------------------------------------------------ |
| **Situation overload**   | Three paragraphs of background before the point         | Cut to what the reader _must_ know to understand the complication        |
| **Missing complication** | Document jumps from context to solution                 | Ask: "What changed? What is the tension?"                                |
| **Resolution mismatch**  | SCR introduces topic A; body discusses topic B          | Realign resolution to match the pyramid's key message                    |
| **Reversed SCR**         | Document opens with the solution, then explains context | Acceptable in code artifacts (spartan style); wrong for pitches and ADRs |

## "So What?" Test

The "So What?" test filters noise. Apply at three levels:

### Sentence Level

Read each sentence and ask: "So what?" If the answer is "nothing actionable," the sentence is filler. Delete it or merge its fact into a sentence that passes.

### Section Level

After reading a section, ask: "What should the reader do or decide differently because of this section?" If the answer is unclear, the section needs a stronger topic sentence or should be cut.

### Document Level

After reading the entire document, ask: "Does this document change a decision, enable an action or transfer necessary knowledge?" If no, the document should not exist.

### Verdict Scale

| Verdict    | Meaning                                        | Action                                             |
| ---------- | ---------------------------------------------- | -------------------------------------------------- |
| **PASS**   | Clear actionable takeaway                      | No change needed                                   |
| **WEAK**   | Takeaway exists but is buried or diluted       | Sharpen; move to topic position                    |
| **FAIL**   | No actionable takeaway                         | Rewrite or delete                                  |
| **ORPHAN** | Valid information with no home in the argument | Move to correct section or promote to new argument |

## Audience Analysis

Documents serve five audiences with different needs.

### Audience Matrix

| Audience                           | Reads                                             | Needs                                                                          | Calibration                                                          |
| ---------------------------------- | ------------------------------------------------- | ------------------------------------------------------------------------------ | -------------------------------------------------------------------- |
| **Builder (AI agent)**             | Scope sections, ADRs, code comments               | Precise boundaries, acceptance criteria, file paths, architectural constraints | Maximum specificity. No ambiguity. Machine-parseable where possible. |
| **Orchestrator (lead agent)**      | Pitches, scopes, Build Logs, verification reports | Decision context, risk signals, progress indicators, delegation instructions   | Structured format. Actionable summaries. Clear escalation triggers.  |
| **Developer (human)**              | READMEs, ADRs, changelogs, API docs               | Setup steps, architectural rationale, migration guides, debugging context      | Balance depth with scannability. Assume technical competence.        |
| **Stakeholder (product/business)** | Pitches, retrospectives                           | Business impact, timelines, tradeoffs, costs                                   | No jargon. Quantified outcomes. Decision-ready framing.              |
| **Auditor (CTO/QA)**               | Verification reports, ADRs, test plans            | Evidence of correctness, coverage gaps, risk residuals                         | Structured evidence. Traceable claims. Falsifiable assertions.       |

### Calibration Rules

1. **Identify primary audience before writing.** Every document has one primary and at most one secondary audience.
2. **Do not mix calibrations.** A document that explains database migrations to stakeholders while also serving as a developer guide serves neither well.
3. **When in doubt, calibrate for the builder.** Builders are the most frequent consumers of documentation. Precision prevents rework.
4. **Mark audience explicitly** in document metadata or introduction when the audience is not obvious from document type.

## Document Review Workflow

When reviewing a document, follow these six steps in order.

### Step 1 — Identify Governing Question

What single question does this document answer? If you cannot state it in one sentence, the document may be trying to answer multiple questions (split it) or no clear question (redefine scope).

### Step 2 — Validate Pyramid Structure

- Does the key message appear in the first paragraph (or equivalent)?
- Are supporting arguments grouped into 2-5 groups?
- Does each group pass the three tests (answer, grouping, ordering)?
- Can you read only top-level nodes and understand the full argument?

### Step 3 — MECE Audit

For each horizontal grouping:

- Test mutual exclusivity — find boundary challenges
- Test collective exhaustiveness — name what is missing
- Flag common failure patterns (see table above)

### Step 4 — SCR Check

- Is there an introduction? Does it follow SCR?
- Does the resolution match the pyramid's key message?
- Is the situation proportionate (not overloaded)?

### Step 5 — "So What?" Sweep

- Apply at document level first (does it justify its existence?)
- Then section level (does each section earn its place?)
- Then sentence level for flagged sections only (targeted pruning)
- Assign verdicts: PASS / WEAK / FAIL / ORPHAN

### Step 6 — Audience Calibration

- Identify stated or implied primary audience
- Check: Is the vocabulary, detail level and structure appropriate?
- Flag calibration mismatches (developer jargon in stakeholder doc, vague language in builder doc)

### Output Format

```
## Document Review: [Document Name]

**Governing Question:** [stated question]
**Primary Audience:** [audience from matrix]
**Overall Verdict:** [PASS / NEEDS REVISION / MAJOR REWRITE]

### Pyramid Structure
- Key message position: [first paragraph / buried / missing]
- Group count: [N] — [adequate / too many / too few]
- Findings: [specific issues with locations]

### MECE Issues
- [issue]: [location] — [fix]

### SCR Assessment
- Situation: [adequate / overloaded / missing]
- Complication: [clear / vague / missing]
- Resolution: [aligned / mismatched]

### "So What?" Verdicts
- [section/sentence]: [PASS/WEAK/FAIL/ORPHAN] — [note]

### Audience Calibration
- Target: [audience] — [matched / mismatched]
- Specific calibration issues: [list]

### Recommended Actions (Priority Order)
1. [highest impact fix]
2. [next fix]
...
```

## Shape Up Integration

This skill reviews document quality. It does not create Shape Up artifacts.

| Action                             | This Skill | Shape Up Skills |
| ---------------------------------- | ---------- | --------------- |
| Review pitch structure and clarity | Yes        | —               |
| Create a new pitch from scratch    | —          | `/shape`        |
| Review scope section organization  | Yes        | —               |
| Create scope sections from a pitch | —          | `/scope`        |
| Validate ADR argument structure    | Yes        | —               |
| Make architectural decisions       | —          | Builder agents  |

### When to Invoke Shape Up Skills After Review

If a review finds structural defects in a Shape Up artifact:

1. Complete the review and document findings
2. Recommend invoking the appropriate Shape Up skill with specific revision instructions
3. Do NOT directly modify the artifact — let the owning skill handle template compliance

### What to Preserve During Review

- Shape Up template structure (sections, headers, required fields)
- Hill chart positions and their rationale
- Appetite declarations and their justification
- Rabbit hole and no-go decisions

Review the _writing quality within_ these structures, not the structures themselves.
