---
name: session-close
description: Validate and hand off a coding session with Jujutsu and Beads, and publish changes when authorized.
---

# Session Close

1. File Beads issues for identified follow-up work.
2. Run the relevant quality gates and record the results.
3. Close completed Beads issues and update issues still in progress.
4. Run `jj status` and inspect the change with `jj diff`. Describe the change if recording it is authorized.
5. If the user or repository authorizes publishing, use the repository's remote, default branch, and bookmark conventions. Fetch and rebase as appropriate, sync Beads if authorized and configured, then publish the intended bookmark with `jj git push -b <bookmark>`. Verify the push succeeded.
6. Report the changes, validation, Beads status, and publication status.
