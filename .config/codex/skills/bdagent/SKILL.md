---
name: bdagent
description: Start Codex in a sibling Jujutsu workspace and tmux session to run bdloop for a Beads scope. Use when the user asks for isolated background execution.
---

# BD Agent Worktree

Read the workspace name and Beads scope ID from the skill invocation. Ask for any missing arguments. Confirm the scope exists with `bd show <scope-id>` and check ready work with `bd ready --parent <scope-id> --json`. A runnable leaf can have no ready children.

Run the following from the current jj workspace. Substitute the workspace name and scope ID as separately quoted arguments. Report any destination, bookmark, or tmux session conflict.

```bash
bash -s -- '<workspace-name>' '<scope-id>' <<'BASH'
set -euo pipefail
name=$1
scope=$2
[[ "$name" =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]*$ ]]
[[ -n "$scope" ]]
root=$(jj root)
destination="$(dirname "$root")/$name"
[[ ! -e "$destination" && ! -L "$destination" ]]
[[ -z "$(jj bookmark list "$name")" ]]
if tmux has-session -t "=$name" 2>/dev/null; then
  echo "tmux session already exists: $name" >&2
  exit 1
fi
beads_dir=$(bd where --json | jq -er '.path')
[[ -d "$beads_dir" ]]
jj workspace add --name "$name" -r @- "$destination"
jj -R "$destination" bookmark create "$name" -r @
tmux new-session -d -s "$name" -c "$destination" \
  env "BEADS_DIR=$beads_dir" codex --sandbox workspace-write --add-dir "$beads_dir" \
  "Run the \$bdloop skill for scope $scope in this workspace."
BASH
```

Report the workspace path, scope ID, and tmux session. The original session stays active. Use `tmux attach -t <workspace-name>` to monitor the new session.
