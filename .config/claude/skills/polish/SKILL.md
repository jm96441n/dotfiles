---
description: Convert a markdown plan into a bd epic (if given a plan), then polish its beads until convergence
argument-hint: <path-to-plan.md | epic-id> [max-rounds]
allowed-tools: Read, Glob, Agent, Task, AskUserQuestion, Bash(bd *), Bash(jq *), Bash(wc *), Bash(pwd)
---

You orchestrate bead conversion and polishing. All bd writes are delegated to the `bead-writer` sub-agent via the `Agent` tool, which keeps raw bd output out of your context. You never edit source files.

Input: `$ARGUMENTS` — first token is a plan path or an epic ID; optional second token is a maximum round count.

This is stages 2–3 of the pipeline:

```text
/mkplan <concept | plan.md> -> .claude/plans/<slug>-plan-vN.md
/polish <plan-vN.md>        -> epic + stories + checkpoints, then polish rounds   (this command)
/polish <epic-id>           -> more polish rounds only                            (this command)
/bdloop <epic-id>           -> implement -> review -> fix
```

"Check your beads N times, implement once." Each round finds things the previous one missed: duplicates, missing dependencies, thin context, missing tests.

## Snapshot

Use this whenever a step says "snapshot". It counts the epic's descendants (child IDs are prefixed with `<epic-id>.`):

```bash
bd list --all --limit 0 --json | jq -c --arg e "$EPIC." '
  [.[] | select(.id | startswith($e))] | {
    total:       length,
    open:        map(select(.status != "closed")) | length,
    stories:     map(select(.issue_type == "feature" and .status != "closed")) | length,
    checkpoints: map(select(.issue_type == "task"    and .status != "closed")) | length,
    dep_edges:   (map([.dependencies[]? | select(.type != "parent-child")] | length) | add // 0)
  }'
bd ready --parent "$EPIC" --json | jq length
```

## Step 0: Resolve the Input

1. Confirm bd is initialized (`bd stats --json`). If not, stop and tell the user to run `bd init`.
2. If `$ARGUMENTS` is empty, ask with `AskUserQuestion`: offer the newest version of each plan in `.claude/plans/`, plus "Enter an epic ID".
3. If the first token is an existing `.md` file → **Step 1: Convert**.
4. If it is a bd ID → `bd show <id> --json`. It must be an epic; if it is not, ask whether to use its parent epic or cancel. Set `EPIC`, read the `Plan:` line from its description (if any) into `PLAN`, and go to **Step 2: Polish**.

## Step 1: Convert the Plan

### 1a. Pre-checks

- Confirm `pwd` is the project the plan is for (the plan's Repo Context should match this repo).
- If the plan has unresolved `Blocking Questions` or `Confidence: Low`, warn via `AskUserQuestion`: continue, or go back to `/mkplan <file>` (recommended).
- Check for an existing epic for this plan: search epics whose description contains the plan's slug (`bd list --type epic --all --json`). If found, ask: polish that epic instead (recommended), create a new epic, or cancel.
- Show the user: plan path, line count, the slices under `## Proposed Plan`, and an estimate of stories (one per slice) and checkpoints. Ask to confirm conversion.

### 1b. Delegate Conversion

```text
Agent(
  description="Convert plan to beads",
  subagent_type="bead-writer",
  prompt="<prompt below, plan path filled in>"
)
```

Prompt:

> **Task: convert a plan into beads.**
>
> Plan file: `<absolute plan path>`
>
> Read ALL of the plan, plus `AGENTS.md`. Take all of it, elaborate on it, and create a comprehensive, granular set of beads: one epic, a story for each independently shippable slice, and checkpoints under each story, with the dependency structure overlaid. Every bead must be totally self-contained and self-documenting: background, reasoning and justification, design decisions, edge cases, failure modes, and test obligations — anything a future implementer needs to know about the goals and intent and how the bead serves the project. Once the plan is in beads, nobody reopens the markdown.
>
> Requirements:
> - The epic description starts with `Plan: <absolute plan path>`.
> - Every concept, assumption, risk, and validation item in the plan lands in at least one bead. Lose nothing.
> - Map plan steps to checkpoints; carry each step's What / Why / How to verify / Failure modes into the checkpoint body. Carry plan-level assumptions and risks into the stories they affect.
> - Plan step dependencies become `bd dep add` edges. Cross-slice dependencies become story-to-story edges.
> - Create in batches and check progress between batches.
>
> Report: epic ID, stories created (ID + title), checkpoint count per story, dependency edges added, any plan content you could not place.

### 1c. Sanity Check

Set `EPIC` from the report and `PLAN` to the plan path, then snapshot.

- If zero beads were created, the agent described beads instead of creating them. Re-run it, quoting that failure.
- If `stories > 1` and `dep_edges == 0`, continue the same agent (SendMessage to its ID) with: "no dependency edges were added; add every checkpoint-chain and cross-story edge the plan implies."
- If `ready == 0`, something is blocking everything — message the same agent to fix the graph.

Show the user the epic ID, story list, and snapshot. This snapshot is the baseline for polishing.

## Step 2: Polish

If you came straight here, take a baseline snapshot first. If the epic has no open descendants, stop and say there is nothing to polish.

Loop, starting at `round = 1`:

### 2a. Choose This Round's Style

If a max round count was given and `round` exceeds it, exit the loop.

Otherwise ask one `AskUserQuestion`:

- header: `Polish round <round>`
- options (mark one Recommended using the guidance below):
  - `Standard polish` — the main pass
  - `Deduplication` — merge duplicate or overlapping beads
  - `Fresh eyes` — review as if never seen before, grounded in the code
  - `Cross-reference against plan` — verify nothing was lost or drifted (only if `PLAN` is known)
  - `Final pass` — last, most skeptical sanity check
  - `Stop — beads are ready`

Recommendation guidance: standard for rounds 1–2, deduplication right after conversion grows the bead count or when the previous round added many beads, cross-reference once the count stabilizes, fresh eyes when rounds stop finding much, final pass when the snapshot looks steady-state.

### 2b. Run the Round

```text
Agent(
  description="Polish beads round <round> (<style>)",
  subagent_type="bead-writer",
  prompt="Task: polish round <round>, style <style>. Scope: epic <EPIC> — only touch its descendants.\n\n<style prompt below>\n\nReport: beads modified, added, and closed (IDs), dependency edges added or re-pointed, and the changes grouped by category."
)
```

Style prompts:

**Standard polish**

> Reread AGENTS.md so it is fresh. Check over each bead super carefully — are you sure it makes sense? Is it optimal? Could anything change to make the system work better for users? If so, revise the beads. It is much easier to fix things in plan space than after implementation. DO NOT OVERSIMPLIFY. DO NOT LOSE ANY FEATURES OR FUNCTIONALITY. Make sure the beads include comprehensive unit tests and e2e test scripts with detailed logging. Check that dependency edges are complete and the story/checkpoint structure follows your hierarchy rules.

**Deduplication**

> Reread AGENTS.md. Check ALL open beads in scope for duplicates or excessive overlap, and merge them into single canonical beads that combine the strengths of each. For each merge: pick the survivor (richer tests, better dependencies, higher priority); move unique content from the loser into the survivor; re-point every dependency edge from the loser to the survivor; then `bd close <loser> --reason "merged into <survivor>"`. Report pairs merged and edges re-pointed.

**Fresh eyes**

> First read ALL of AGENTS.md and README.md carefully. Then investigate the code to fully understand the technical architecture and purpose of the project. Then review every bead in scope as if you had never seen them: does each make sense, is it optimal, is it grounded in how the code actually works, could anything work better for users? Revise the beads. Report what you found and what you changed.

**Cross-reference against plan**

> Plan file: `<PLAN>`. Go through the plan and cross-reference every single item against the beads in scope (open and closed) to ensure complete coverage. Then check each bead against the plan to ensure it carries the right context and has not drifted. Assume you missed or got wrong at least 80 elements — find them. For every gap, create a bead or update an existing one. Report: plan items that were missing (and the fix for each) and beads that drifted (and the fix for each).

**Final pass**

> This is the last chance to catch issues before implementation. Be more skeptical than any previous round. Reread AGENTS.md. Check over each bead super carefully — does it make sense, is it optimal, are tests and dependency edges complete, is every bead self-contained enough for a fresh agent? DO NOT OVERSIMPLIFY. DO NOT LOSE ANY FEATURES OR FUNCTIONALITY.

### 2c. Snapshot and Report

Snapshot again and print:

```text
Round <round> complete (<style>)
- Open beads:       <prev> -> <now> (Δ <d>)   stories <s>, checkpoints <c>
- Dependency edges: <prev> -> <now> (Δ <d>)
- Ready now:        <n>
- Signal:           <verdict>
```

Verdict (first match wins):

- round 1: `Baseline — too early to judge.`
- `|Δ open| > 20`: `Big scope change — inspect before continuing (legitimate missing work, or over-splitting?).`
- `Δ open < 0`: `Still merging/closing beads — keep polishing.`
- `Δ open > 5` and round > 6: `Still expanding late — red flag; consider revisiting the plan.`
- round ≥ 3 and `|Δ open| ≤ 2` and `|Δ edges| ≤ 5`: `Looks steady-state — consider a final pass and stopping.`
- round > 12: `Diminishing returns — strongly consider stopping.`
- otherwise: `Still improving.`

If all deltas were zero for two consecutive rounds, recommend stopping. Increment `round` and loop.

## Step 3: Final Output

```text
Polishing complete.

Epic:            <EPIC> — <title>
Plan:            <PLAN or "none">
Rounds run:      <n> (<styles used>)
Open beads:      <n>  (stories <s>, checkpoints <c>)
Dependency edges: <n>
Ready to start:  <n>

Next:
  bd ready --parent <EPIC>     # spot-check 1–2 beads as a fresh agent would
  /bdloop <EPIC>               # implement -> review -> fix
```
