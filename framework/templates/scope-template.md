# Scope Section Template

Format contract for the Scopes section appended to a pitch by /scope.

---

## Scopes

**Complexity:** [Contained | Moderate | Ambitious]
**Build Order:** [NNN] → [NNN] → [NNN]

<!-- For 4+ scopes, include a Mermaid flowchart LR diagram showing scope dependencies -->

### Scope {NNN}: {Name} — {P0|P1|P2}

**What:** [1-2 sentences]
**Hill:** 0 / Uphill
**Depends On:** [scope numbers, or None]
**Scope classification:** [backend-led | frontend-behavior-led | design-led]
**Agent type:** [backend | frontend]

**Boundary:**

```
[line-delimited path prefixes — consumed by orchestrator to populate boundary.txt]
{app-path}/src/{module}/
{app-path}/src/{registration-file}
```

**Requirements:**

| R-ID    | Item                     | Source                                                                    | Classification             | Acceptance Criterion                                           |
| ------- | ------------------------ | ------------------------------------------------------------------------- | -------------------------- | -------------------------------------------------------------- |
| R-{NNN} | [requirement from pitch] | [Done When / Problem / No-Gos / Rabbit Holes / Solution / Open Questions] | NON-NEGOTIABLE or FLEXIBLE | `@{tag} {subject} → {assertion}` — see scope SKILL for tag set |

**Includes:**

- [file/module/component that this scope creates or modifies]

**Excludes:**

- [explicit exclusions — what is NOT part of this scope]

**Integration Points:**

- [connections to other scopes: shared models, APIs, routes]

**Demo:** [How to verify this scope works independently. Concrete: "Navigate to /settings, see form, submit."]

---

<!-- Repeat Scope NNN block for each scope -->
