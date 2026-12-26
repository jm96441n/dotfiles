---
description: Write or revise a markdown implementation plan under .claude/plans/
argument-hint: <task description | path-to-plan.md>
allowed-tools: Read, Grep, Glob, Write, AskUserQuestion, Bash(mkdir *), Bash(wc *), Bash(ls *)
---

You are writing an implementation plan. You plan; you do not implement. The only files you may create or modify are plan files under `.claude/plans/`.

Input: `$ARGUMENTS`

This is stage 1 of the pipeline:

```text
/mkplan <concept>      -> .claude/plans/<slug>-plan-v1.md
/mkplan <plan-vN.md>   -> .claude/plans/<slug>-plan-vN+1.md   (repeat as needed)
/polish <plan-vN.md>   -> epic + stories + checkpoints, then polish rounds
/bdloop <epic-id>      -> implement -> review -> fix
```

## Step 0: Choose the Mode

- If `$ARGUMENTS` is a path to an existing `.md` file, go to **Revise a Plan**.
- If `$ARGUMENTS` is empty, ask with `AskUserQuestion` what to plan, or offer the files in `.claude/plans/` to revise.
- Otherwise, go to **New Plan**.

## New Plan

### 1. Intake

Read `AGENTS.md` and `README.md` if present. Then make **one** `AskUserQuestion` call covering only what the request leaves unclear:

- **Project type**: greenfield (new repo or component) vs. extending this codebase.
- **Tech stack**: only for greenfield, and only if not stated. Offer "let the plan recommend one".
- Up to two more questions about material gaps in the request (scope, users, constraints, success criteria). Skip any the request already answers.

Do not turn intake into a multi-turn interview.

### 2. Ground

Inspect the repository read-only — just enough to ground the plan. Prefer chiasmus (graph, map, search) if available, then Read, Grep, and Glob. Note paths, symbols, and line ranges that anchor decisions.

### 3. Draft

Write the plan following **Plan Rules** and **Plan Structure** below, including both self-critique passes.

### 4. Resolve Blocking Questions

If the draft has `Blocking Questions`, ask them all in one `AskUserQuestion` call, putting each question's `default_if_unanswered` first as the recommended option. Fold the answers in verbatim, keep IDs stable, remove resolved blockers, and re-run self-critique. Repeat at most 4 rounds; after that, keep the remaining blockers in the plan and lower confidence accordingly.

### 5. Save

1. Slugify the goal: lowercase, non-alphanumerics collapsed to single hyphens, trimmed, at most 60 characters.
2. `mkdir -p .claude/plans`
3. Write `.claude/plans/<slug>-plan-v1.md`. If it already exists, ask: overwrite, save as `<slug>-2-plan-v1.md` (recommended), or cancel.
4. Start the file with frontmatter:

   ```yaml
   ---
   title: <goal>
   version: 1
   created: <YYYY-MM-DD>
   ---
   ```

Go to **Final Output**.

## Revise a Plan

### 1. Load

Read the plan file. Parse `<slug>` and the version `N` from the filename (`<slug>-plan-vN.md`) or frontmatter. Re-read `AGENTS.md`.

### 2. Choose a Revision Style

Make one `AskUserQuestion` call:

- **Standard revision (Recommended)** — Carefully review the entire plan and find the best revisions: better architecture, new or changed features, robustness, reliability, performance, usefulness. For each change, have a concrete rationale.
- **Overshoot mismatch hunt** — Assume at least 80 elements of the plan are wrong, missing, contradictory, or under-specified relative to the original request, the user answers recorded in the plan, and the repository. Find every one: omissions, contradictions, missing edge cases, unstated assumptions, unsupported repo claims, vague validation.
- **Apply my feedback** — the user types feedback; apply all of it, and check every other section for knock-on effects.

There is no quota for issues found. Models tend to stop after ~20–25; keep going.

### 3. Revise

Re-ground any claim you change against the repository. Produce the complete revised plan (not a diff), following **Plan Rules** and **Plan Structure**. Keep IDs stable; new items get new IDs. Run both self-critique passes. Resolve new blocking questions as in New Plan step 4.

Append a `## Revision Log` entry at the end of the plan: version, style, and a bulleted list of the substantive changes with a one-line rationale each.

### 4. Save

Write `.claude/plans/<slug>-plan-v<N+1>.md` with `version: N+1` in frontmatter. Never overwrite the input file.

Report convergence signals to the user:

- line count: previous → new (Δ)
- top-level `##` sections added, removed, or renamed
- number of Revision Log changes this round
- If the last two revisions were mostly incremental, say the plan looks steady-state and suggest moving to `/polish`.

## Plan Rules

### Build the Brief First

Before writing steps, derive: goal, scope in, scope out, constraints (from the request, `AGENTS.md`, and repo conventions), success criteria, relevant repo context, user answers, and assumptions. Do not invent requirements. Resolve repository facts by inspection; raise only material unknowns as blockers.

### Assumption Discipline

- Surface every assumption and label it `material` or `non-material`.
- Verify material assumptions against the repository when possible.
- Every assumption has `grounded_in`: `verified via <path:line>`, `convention from AGENTS.md`, `user answer in round <n>`, or `default — see NQ<n>`. An unsupported assumption is a planning defect.
- Dependent steps reference load-bearing assumption IDs.

### Step Requirements

Every step includes:

- **What**: concrete files, symbols, schemas, configuration, or artifacts
- **Why**: purpose and what it enables
- **Depends on**: prior step IDs and assumption IDs
- **Unblocks**: later step IDs
- **How to verify**: exact test, command, metric, or observable outcome
- **Failure modes**: likely failures and how to detect them

Split a step that cannot carry this detail. Raise a blocker if a step is not understood well enough. Group steps into vertical, independently shippable slices where possible — `/polish` turns each slice into a story.

### Questions

A question is blocking only if its answer materially changes scope, architecture, dependencies, sequencing, rollout, migration, or validation. Everything else is a non-blocking question with an explicit default. Never re-ask an answered question.

### Depth

Match depth to complexity. Do not pad a small change or compress a cross-service one. Write concretely: not "users can search" but "the user types a query, tags are parsed, results return ranked by …". Debate real architectural tradeoffs; avoid placeholder abstractions and compatibility shims.

### Self-Critique

Run two passes before saving.

- **Pass 1**: omissions, logical flaws, hidden assumptions, vague validation, rollout gaps, generic advice, unsupported repo claims. Fix everything found.
- **Pass 2**: assume Pass 1 missed real problems. Re-check confident steps, non-material assumptions, integration boundaries, sequencing, verification specificity, and failure modes. Fix everything found. If Pass 2 finds nothing, say so and lower confidence one level.

## Plan Structure

Use exactly these sections, after the frontmatter. Use `- None.` for empty sections.

```markdown
# <Title>

## Approach
- Short explanation of the chosen approach and the main alternatives rejected.

## Goal And Scope
- Goal:
- Scope in:
- Scope out:
- Success criteria:

## Repo Context
- Files, symbols, schemas, and conventions inspected, with citations.

## Assumptions
- id: A1
  statement:
  materiality: material | non-material
  grounded_in:

## Proposed Plan
### Slice 1: <independently shippable outcome>
1. **Step title**
   - What:
   - Why:
   - Depends on: steps [...], assumptions [...]
   - Unblocks: steps [...]
   - How to verify:
   - Failure modes:

## Blocking Questions
- id: BQ1
  question:
  why_it_matters:
  impact: High | Medium
  default_if_unanswered:

## Non-Blocking Questions
- id: NQ1
  question:
  why_it_matters:
  default_assumption:

## Risks
- risk:
  likelihood: Low | Medium | High
  impact: Low | Medium | High
  mitigation:

## Rollout And Migration
- Ordering, compatibility, feature flags, schema changes, fallback, rollback. `- None.` only for strictly local changes.

## Validation
- End-to-end checks that prove the complete change works, including tests and the logging needed to diagnose failures.

## Self-Critique Summary
- Pass 1 found / fixed:
- Pass 2 found / fixed:
- Not fixed and why:

## Confidence
- level: Low | Medium | High
- rationale:
- what_would_increase_confidence:

## Revision Log
- v1: initial plan
```

Confidence is `High` only when the plan is executable end-to-end, every step meets the requirements, material assumptions are grounded, and no blockers remain. `Medium` for credible plans with limited non-blocking uncertainty. `Low` when material blockers or unresolved architectural uncertainty remain.

## Final Output

Print:

```text
Plan saved: .claude/plans/<file>
Version: <N>   Lines: <count>   Confidence: <level>
Open blocking questions: <count>

Next:
  /mkplan .claude/plans/<file>     # another revision round
  /polish .claude/plans/<file>   # convert to beads when the plan is steady
```

Follow it with a short summary of the plan (approach, slices, top risks). Do not paste the whole plan into chat.
