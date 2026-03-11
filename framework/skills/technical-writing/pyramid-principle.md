# Pyramid Principle — Extended Reference

Supporting file for the `technical-writing` skill. Contains examples and introduction construction walkthrough.

> **Note:** The examples below use illustrative technology names (Keycloak, NestJS, JWT, etc.) to demonstrate writing patterns. Replace with your project's technologies as needed.

## Before/After Examples

### Example 1: ADR Introduction

**Before (buried lead):**

> We have been using jsonwebtoken for JWT validation in the analytics portal service. The library requires manual key rotation and does not support JWKS discovery. We evaluated three alternatives. After testing, we decided to migrate to nest-keycloak-connect with JWKS offline validation.

**After (Pyramid Principle):**

> The analytics API must migrate JWT validation from jsonwebtoken to nest-keycloak-connect with JWKS offline validation. The current library requires manual key rotation, creating operational risk and blocking automated key discovery. nest-keycloak-connect eliminates both issues while aligning with the auth stack already used by the portal.

**What changed:** The decision (key message) moved to the first sentence. The complication (manual key rotation) now supports the decision rather than preceding a buried conclusion.

### Example 2: Scope Section Task Grouping

**Before (flat list, no grouping):**

> Tasks:
>
> 1. Create AuthModule with Keycloak config
> 2. Write TenantEnrichmentGuard
> 3. Add unit tests for guard
> 4. Update docker-compose for test env
> 5. Migrate existing endpoints
> 6. Add E2E tests
> 7. Update README

**After (grouped pyramid):**

> Tasks are organized into three groups:
>
> **Foundation** (must complete first):
>
> 1. Create AuthModule with Keycloak config
> 2. Write TenantEnrichmentGuard
>
> **Migration** (depends on Foundation):
>
> 3. Migrate existing endpoints to new guard
> 4. Update docker-compose for test environment
>
> **Verification** (depends on Migration):
>
> 5. Add unit tests for TenantEnrichmentGuard
> 6. Add E2E tests for auth flows
> 7. Update README with new auth setup

**What changed:** Tasks grouped by phase (structural ordering). Dependencies are explicit. A reader can assess scope at the group level without reading every task.

### Example 3: Pitch Problem Statement

**Before (narrative drift):**

> Currently, third-party logistics providers send emission data via email. Our team manually enters it into a spreadsheet. The spreadsheet is then imported. We have been doing this for six months. The process takes about two hours per provider per week. We also have accuracy issues. Sometimes the data format changes without notice.

**After (focused pyramid):**

> Manual emission data ingestion costs 14 hours/week across seven providers and produces a 12% error rate. Three problems drive this cost: format inconsistency across providers (no schema enforcement), manual transcription from email to spreadsheet (no automation) and undetected data quality issues until calculation time (no validation). An automated ingestion pipeline with schema validation would eliminate all three.

**What changed:** Quantified impact first. Three problems presented as MECE group. Solution previewed. No narrative chronology.

## Introduction Construction Walkthrough

### For a Pitch Document

1. **Ask:** What does the reader already know? → They know the system exists and roughly what it does (Situation)
2. **Ask:** What tension forces a decision? → Something is broken, missing or risky (Complication)
3. **Ask:** What does this pitch propose? → The shaped solution within appetite (Resolution)
4. **Write Resolution first** — this is the key message
5. **Write Situation** — minimum context for the complication to land
6. **Write Complication** — the bridge between known context and the proposed change
7. **Reorder** to S → C → R for the reader

### For an ADR

1. **Resolution:** The architectural decision taken
2. **Situation:** Current architecture and active forces
3. **Complication:** The specific decision point and why it cannot be deferred
4. Reorder to S → C → R

### For a README

1. **Resolution:** What this project/module enables the reader to do
2. **Situation:** The system context (what exists, where this fits)
3. **Complication:** What the reader needs to know or set up to use it
4. Reorder to S → C → R

### For a Changelog Entry

1. **Resolution:** What changed (new behavior)
2. **Situation:** Previous behavior
3. **Complication:** Why the change was necessary
4. Reorder to S → C → R (often compressed to 1-2 sentences)

## The Elevator Test

Read only the top two levels of the pyramid (key message + group summaries). If a reader cannot make the core decision or understand the core argument from these alone, the pyramid needs restructuring.

**Application:** Before submitting any document for review, cover all content below the second level. Read what remains. If the argument collapses, the top two levels are summaries without substance — they need to carry the weight of the argument independently.

## Common Structural Anti-Patterns — Extended

### The Frankenstein Document

**Symptom:** Document has clear quality variation between sections — some are well-structured, others are rough notes.
**Cause:** Multiple authors or multiple editing sessions with no structural reconciliation.
**Fix:** Re-derive the governing question. Rebuild the pyramid from scratch using the best content from each section. Delete duplicates.

### The Reverse Pyramid

**Symptom:** Document builds to a crescendo. The most important point appears in the last paragraph.
**Cause:** The author wrote in the order they thought, not the order the reader needs.
**Fix:** Move the last paragraph to the first position. The rest of the document now supports it. Delete any preamble that the promoted conclusion makes redundant.

### The Symmetric Trap

**Symptom:** Three sections with exactly the same structure (intro, details, conclusion) repeated three times.
**Cause:** The author applied a template mechanically without testing whether each section needs the same depth.
**Fix:** Vary section depth based on the argument weight. A strong, uncontroversial point needs less evidence than a surprising or counterintuitive one. Proportionality, not symmetry.

### The Missing Parent

**Symptom:** A list of points that are all valid but have no summarizing claim.
**Cause:** The author collected evidence but never articulated what the evidence proves.
**Fix:** Write a one-sentence claim that all list items support. If they do not all support one claim, they need to be regrouped under multiple parent claims.
