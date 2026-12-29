---
name: bdloop
description: execute-review-fix loop until review passes
---

# BD Execute-Review-Fix Loop

## Overview

Run a self-correcting execution loop over a BD scope. The scope can be an epic, a story, another parent issue, a leaf issue, or omitted entirely. The loop executes work through `$bdexecplan`, reviews the resulting diff, creates fix issues with the `bead-writer` agent when needed, and repeats until review passes cleanly or another stopping condition is met.

Use `jj` for all version control operations, baselines, diffs, and change inspection in this workflow. Use jj change IDs for reporting and full jj commit IDs for immutable review baselines.

## Arguments

Use the text following the skill invocation.

Optional scope ID. Passed directly through to `$bdexecplan` and used for ready-work checks.

## Loop Architecture

```text
bdloop [scope-id]
  |- Pre-loop: capture jj baseline, verify ready work exists
  |
  |- Iteration N:
  |  |- Record iteration baseline
  |  |- $bdexecplan [scope-id]
  |  |- Check for changes since baseline
  |  |- Review iteration changes
  |  |- Evaluate findings
  |  |  |- No Critical + No Recommendations -> exit success
  |  |  `- Has Critical or Recommendations -> bead-writer [findings]
  |  `- Verify new ready work exists in scope
  |
  `- Final summary report
```

## Instructions

### 1. Pre-Loop Setup

#### Inspect the Working Copy

Run `jj status` and identify any changes that predate the loop. Use `jj` for all version control in this workflow.

#### Verify Ready Work Exists

Use the scope-aware ready query for an epic or other parent. For a leaf, confirm that the issue itself appears in `bd ready --json`:

```bash
# If scoped
bd ready --parent [scope-id] --json

# If unscoped
bd ready --json
```

If nothing is ready, exit immediately with `no ready work`.

Initialize iteration counter to `0` and max iterations to `5`.

### 2. Iteration Loop

#### Step A: Record the Iteration Baseline

Increment the iteration counter and snapshot the working copy and record the full commit ID:

```bash
jj log -r @ --no-graph -T 'commit_id ++ "\n"'
```

Store as `ITER_BASELINE`.

Retain that commit ID even if the working-copy change is rewritten during execution.

Output an iteration header:

```text
----------------------------------------
ITERATION [N] of 5
----------------------------------------
```

#### Step B: Execute the Scoped Plan

Load and follow the installed `$bdexecplan` skill in this thread with the same scope.

This runs the scope through `$bdexecissue` and scope-closing logic.

#### Step C: Check Whether Anything Changed

After execution completes, inspect whether new changes were produced:

```bash
jj diff --summary --from "$ITER_BASELINE" --to @
```

If no new changes exist since the iteration baseline, exit with `no changes`.

#### Step D: Review the Iteration Diff

Spawn the `review` subagent scoped to this iteration only. Wait for its report, then close the thread:

```text
Review the code changes made since jj commit ID [ITER_BASELINE].

Use these commands:
  jj --ignore-working-copy diff --from [ITER_BASELINE] --to @

Do not use raw git commands.

Review all changed files for correctness, security, error handling, maintainability, and architectural fit.
```

#### Step E: Evaluate Findings

Count findings by category:

- Critical
- Recommendations
- Suggestions

If Critical and Recommendations are both zero, exit with `clean review`.

Output an evaluation card:

```text
REVIEW RESULT (Iteration [N])
  Critical:        [count]
  Recommendations: [count]
  Suggestions:     [count]
  Verdict:         [PASS | NEEDS FIXES]
```

#### Step F: Create Fix Issues

If there are Critical or Recommendation findings, spawn the `bead-writer` subagent, wait for its report, then close its thread. Pass only actionable findings. It already knows the epic -> story -> checkpoint rules and bead body templates:

```text
Task: file fix issues for the actionable findings below from review iteration [N].

- Add new work beneath the most relevant existing scope (parent ID: [story-or-scope-id]).
- Prefer new checkpoints within the affected story over new cross-cutting stories.
- Priority 0 for Critical findings, 1 for Recommendations.
- Chain fix checkpoints with blocked-by dependencies when sequencing matters.
- Each checkpoint body quotes the finding (file, line, problem) and uses the Goal / Deliverable / Validation template.

Findings to address (Critical and Recommendations only — ignore Suggestions):

[paste Critical and Recommendation findings here]

Report the new issue IDs created and which scope they were added under.
```

#### Step G: Verify New Ready Work Exists

Re-run the scope-aware ready query. For a leaf scope, use its parent for new fix checkpoints and restrict subsequent execution to the fixes from this run.

```bash
# If scoped
bd ready --parent [scope-id] --json

# If unscoped
bd ready --json
```

If no new ready work exists, exit with `no new issues`.

If the findings substantially repeat across consecutive iterations, exit with `oscillating fixes`.

#### Step H: Continue

Loop back to Step A.

### 3. Max Iteration Guard

If the iteration counter reaches `5`, exit with `max iterations` and report that manual attention is needed.

### 4. Final Summary Report

At the end, report:

- iterations run
- issues executed across all iterations
- exit reason
- per-iteration review counts
- remaining suggestion-level findings

## Stopping Conditions

Exit when any of these occurs:

- zero Critical and zero Recommendations in review
- no new jj changes after `$bdexecplan`
- no new ready issues after the fix-issue agent runs
- iteration counter reaches 5
- findings repeat across consecutive iterations
- no ready work at start
- review task fails or returns unusable output

## Best Practices

1. Keep the loop lightweight and delegate real execution to `$bdexecplan`.
2. Use the narrowest scope that matches the work, especially story scope for reviewable slices.
3. Scope each review to the current iteration diff, not the entire codebase.
4. Let the `bead-writer` agent create fix checkpoints or stories instead of embedding ad hoc todo lists.
5. Report clearly when the loop stopped because execution or review could not make progress.
