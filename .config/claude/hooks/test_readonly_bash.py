import json, subprocess, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
from readonly_bash import check

ALLOW = [
    "git log -M --oneline -20", "git diff master...HEAD -- lib/auth", "git blame -C -w lib/x.go",
    "git show HEAD~1:go.mod", "git grep -n 'CheckAccessToKind' -- lib/", "git log --oneline --stat",
    "git grep -n 'a && b' -- lib/", "git log --grep='x|y'",
    "jj log -r '::@'", "jj diff -r @-", "jj file show -r @ go.mod", "jj --ignore-working-copy diff -r @",
    "hunk session review --repo . --include-patch --json", "hunk skill path",
    "ast-grep run -p 'authCtx.CheckAccessToKind($$$A)' -l go lib/", "ast-grep -p 'if err != nil { return $X }' -l go",
    "sg scan --json", "ast-grep run -p 'x := <-ch' -l go", "ast-grep run -p 'a && b' -l go",
    "go doc github.com/gravitational/trace.Wrap", "go list -deps ./lib/auth", "go vet ./lib/auth/...",
    "gh pr view 123 --json body", "gh pr diff 123",
    "rg -n 'InsecureSkipVerify' lib/", "rg -l foo | head -20", "git log -5 | head -1", "fd -e go auth lib/",
    "find lib -name '*.go' -newer go.mod", "grep -rn TODO lib/auth", "ls -la lib", "cat go.mod", "wc -l lib/auth/*.go",
    "tail -n 50 CHANGELOG.md", "git diff --stat | tail -1", "rg -r '$1' 'func (\\w+)' lib/x.go", "sed -n '1,200p' lib/x.go", "sed -n '40p' a", "nl -ba lib/x.go", "pwd",
]
BLOCK = [
    "git log; rm -rf /", "git diff > out.patch", "git diff --output=x.patch", "git -c core.pager=sh log",
    "git -C /tmp log", "git checkout master", "git push", "git diff --ext-diff", "git grep -Ovim foo", "git grep -nOvim foo",
    "git diff --outp=x", "git diff --ext", "jj describe -m x", "jj squash", "jj --config ui.diff.tool=x diff",
    "jj diff --tool sh", "jj diff --to sh", "jj file chmod x a",
    "hunk session comment add --repo . --file a --new-line 1 --summary x", "hunk session reload --repo . -- diff", "hunk diff",
    "ast-grep run -p a -r b -U", "ast-grep new rule", "sg run -p a --rewrite b", "ast-grep scan -U",
    "go test ./...", "go env -w GOFLAGS=x", "go vet -vettool=/bin/sh ./...", "go vet --vettool=/bin/sh ./...", "go run main.go",
    "gh api repos/x/y -X POST", "gh pr merge 1", "gh pr view 1 --web", "gh pr checks 1 --watch",
    "rm -rf /", "echo $(id)", "git log `id`", 'git log "$(id)"', "git log\nrm x", "FOO=1 git log",
    "cd /tmp && git log", "bash -c 'git log'", "git log &", "git log --format=%H <(echo)", "git log || rm x",
    "rg --pre=sh foo", "fd -x rm", "fd -Hx rm", "fd --exec rm", "find . -exec rm {} ;", "find . -delete",
    "find . -fprint /tmp/x", "tail -f log", "rg foo | sh", "rg foo | xargs rm", "cat x | tee y", "git log |",
    "rg foo >> x", "sed -i s/a/b/ x", "sed -n '1w /tmp/x' a", "sed -n 1e a", "sed 's/a/b/' x", "sed -n '1,5p;w x' a",
]
for c in ALLOW:
    assert check(c) is None, (c, check(c))
for c in BLOCK:
    assert check(c) is not None, c

hook = Path(__file__).parent / "readonly_bash.py"
def run(tool, tool_input):
    return subprocess.run([sys.executable, str(hook)], input=json.dumps({"tool_name": tool, "tool_input": tool_input}),
                          capture_output=True, text=True)
allowed = lambda r: r.returncode == 0 and json.loads(r.stdout)["hookSpecificOutput"]["permissionDecision"] == "allow"
assert allowed(run("Bash", {"command": "git log"}))
r = run("Bash", {"command": "rm -rf /"}); assert r.returncode == 2 and "not on the read-only allowlist" in r.stderr
assert allowed(run("mcp__chiasmus__chiasmus_graph", {"files": ["/x.go"], "analysis": "callers", "target": "f"}))
assert allowed(run("mcp__chiasmus__chiasmus_map", {"files": ["/x.go"]}))
assert run("mcp__chiasmus__chiasmus_graph", {"files": ["/x.go"], "analysis": "summary", "cache": True, "save_snapshot": "s"}).returncode == 2
assert run("mcp__chiasmus__chiasmus_craft", {}).returncode == 2
assert run("mcp__chiasmus__chiasmus_solve", {"problem": "x"}).returncode == 2
r = run("Read", {"file_path": "/x"}); assert r.returncode == 0 and r.stdout == ""  # other tools: no opinion
def runc(agent, tool, tool_input):
    payload = {"tool_name": tool, "tool_input": tool_input}
    if agent: payload["agent_type"] = agent
    return subprocess.run([sys.executable, str(hook), "--codex"], input=json.dumps(payload), capture_output=True, text=True)
assert run("apply_patch", {"input": "x"}).returncode == 2
assert runc(None, "Bash", {"command": "rm -rf x"}).stdout == ""          # codex main session: untouched
assert runc("review", "Bash", {"command": "rm -rf x"}).stdout == ""      # orchestrator: untouched
assert runc("worker", "apply_patch", {"input": "x"}).returncode == 0
assert runc("review-go", "Bash", {"command": "rm -rf x"}).returncode == 2
assert runc("review-go", "apply_patch", {"input": "x"}).returncode == 2
assert allowed(runc("review-go", "Bash", {"command": ["bash", "-lc", "git log -1"]}))
assert runc("review-go", "Bash", {"command": ["bash", "-lc", "git log; rm x"]}).returncode == 2
assert allowed(runc("review-security", "mcp__chiasmus__chiasmus_map", {"files": ["/x"]}))
print("ok", len(ALLOW), "allowed,", len(BLOCK), "blocked")
