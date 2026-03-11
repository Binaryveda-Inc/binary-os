# {Title}

**Phase:** Shaping
**Priority:** [Must-have | Should-have | Nice-to-have]
**Attention:** [Review once | Review per scope | Hands-on throughout]
**Complexity:** TBD — assessed during /scope after codebase exploration

---

## Problem

[What is broken, for whom, why now, and how they work around it today. 5-10 sentences that tell the story.]

## Appetite

**Priority:** [Must-have | Should-have | Nice-to-have]
**Attention:** [Review once | Review per scope | Hands-on throughout]
**Complexity:** TBD — assessed during /scope after codebase exploration.

[Why this priority level. What drives the attention choice. 2-3 sentences.]

## Solution

[High-level approach. 2-3 sentences.]

### UX Flow

[Primary flow as numbered steps. Alternative flows as bullets.]

### Breadboard

```mermaid
flowchart TD
    A[Place] -->|"Affordance"| B[Place]
```

### Fat Marker Sketch

```
[ASCII layout diagram — spatial relationships between elements]
```

### Design References

<!-- If no Figma URLs were provided, delete this section. -->

**Figma Sources:**
| URL | Context | Covers |
|-----|---------|--------|
| [figma.com/...] | [user's context label] | [which part of the requirement] |

**Screens Described:**

- [Screen name] — [user's description of what it shows]

**Flow Described:**
[Navigation flow as described by the user. Cross-reference with breadboard above.]

**/scope Contract:** When `/scope` processes this pitch, it should use Figma MCP (`get_metadata`, `get_screenshot`) to extract the actual design structure from the URLs above and validate against the screens/flow described here. Discrepancies between user description and actual design content are risks to surface.

## Rabbit Holes

### [Risk Name]

**Risk:** [What could go wrong]
**Resolution:** [Patch | Cut | Bound] — [specific action taken]

<!-- Use the Spike variant below for risks requiring technical investigation. Delete if no spikes. -->

### [Risk Name] `SPIKE`

**Risk:** [What could go wrong]
**Resolution:** Spike — requires investigation before building can commit to an approach
**Investigate:** [What specifically needs to be determined, framed as a question]
**Success Criteria:** [What finding would prove the risk is resolved]
**Boundary:** [Depth: read-only | prototype | integration] — [What's in scope / what's excluded]

## No-Gos

- [What is NOT being built] — [why excluded]

## Done When

**Primary criterion:** [The single most important success condition]

**User indicators:**

- [Observable user behavior or outcome]

**Business indicators:**

- [Measurable business impact]

## Open Questions

[Details for builders to resolve during scoping and building. These are minor unknowns, not major uncertainties.]

1. [Question]

## Dependencies

<!-- Prerequisites that must be satisfied before building can begin. Delete if none. -->

- [Dependency] — [why it blocks building]

---

<!-- /scope appends below this line -->

<!-- /build appends below this line -->

<!-- Build Log template — /build appends this section when initialized -->
<!--
## Build Log

**Branch:** build/{pitch-name}
**Started:** {date}

### Progress

| Scope | Task | Status | Hill | Notes |
|-------|------|--------|------|-------|

### Decisions

| # | Scope | Decision | Rationale | Alternative Considered |
|---|-------|----------|-----------|----------------------|

### Cuts Made

### Learnings

---

## Shipped

**Date:** {date}
**Branch:** build/{pitch-name}
**MR:** {url}
**Summary:** {one-line description of what was shipped}
-->
