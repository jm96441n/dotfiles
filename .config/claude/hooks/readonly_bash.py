#!/usr/bin/env python3
"""PreToolUse hook for review subagents: auto-allow read-only tools, block everything else.

Bash: allows pipelines of allowlisted read-only commands; blocks redirects, chaining,
command substitution, and flags that write or execute.
chiasmus MCP: allows analysis tools; blocks tools that write state or call out.
File edits (Edit/Write/apply_patch): blocked.

Claude Code: wired per agent in each review-*.md frontmatter, so it always enforces.
Codex: role files can't carry hooks or a sandbox, so it is wired globally in config.toml
with --codex and only enforces when the hook input's agent_type is a review-* role.

Reads the hook JSON on stdin. Prints an allow decision, or exits 2 with the reason on stderr.
"""
import json
import re
import shlex
import sys

ANY = None  # any subcommand, subject to FORBIDDEN_FLAGS

# command -> allowed first subcommands (ANY = no subcommand check)
ALLOWED = {
    "git": {"log", "show", "diff", "blame", "status", "grep", "ls-files", "rev-parse", "merge-base"},
    "jj": {"log", "show", "diff", "status", "file", "evolog", "interdiff"},
    "hunk": {"session", "skill"},
    "go": {"doc", "list", "vet", "version", "env"},
    "gh": {"pr"},
    "ast-grep": ANY,
    "sg": ANY,
    "rg": ANY, "grep": ANY, "fd": ANY, "find": ANY,
    "ls": ANY, "cat": ANY, "head": ANY, "tail": ANY, "wc": ANY, "nl": ANY, "pwd": ANY,
    "sed": ANY,  # print-only: see check_segment
}
NESTED = {
    ("jj", "file"): {"list", "show", "annotate"},
    ("hunk", "session"): {"list", "get", "context", "review"},
    ("hunk", "skill"): {"path"},
    ("gh", "pr"): {"view", "diff", "checks"},
}
# flags that write, execute, change config, or never return
FORBIDDEN_FLAGS = {
    "git": ("--output", "--ext-diff", "--open-files-in-pager", "-O"),
    "jj": ("--config", "--config-toml", "--config-file", "--tool"),
    "go": ("-w", "-u", "-toolexec", "-vettool", "-exec", "-overlay", "-fix"),
    "gh": ("--web", "-w", "--watch"),
    "ast-grep": ("-U", "--update-all", "-r", "--rewrite", "-i", "--interactive"),
    "rg": ("--pre",),
    "fd": ("-x", "--exec", "-X", "--exec-batch"),
    "find": ("-exec", "-execdir", "-ok", "-okdir", "-delete", "-fprint", "-fprint0", "-fprintf", "-fls"),
    "tail": ("-f", "-F", "--follow"),
}
FORBIDDEN_FLAGS["sg"] = FORBIDDEN_FLAGS["ast-grep"]
# programs whose single-dash flags are whole words, not bundles of letters
NO_BUNDLING = {"go", "find"}
# Global options before the subcommand (git -c/-C, jj --config) fail the subcommand check.

CHIASMUS_BLOCKED = {"chiasmus_craft": "writes to the template library", "chiasmus_solve": "calls an external LLM"}

OPERATOR = re.compile(r"^[;&|<>()]+$")
EDIT_TOOLS = {"Edit", "Write", "MultiEdit", "NotebookEdit", "apply_patch"}
# Codex role names the --codex mode enforces on (the orchestrator `review` keeps normal permissions)
CODEX_REVIEWERS = re.compile(r"^review-")
SED_PRINT = re.compile(r"^(\d+|\$)(,(\d+|\$))?p$")


def check_segment(argv: list[str]) -> str | None:
    prog = argv[0]
    if prog == "jj":
        # read-only global flag; lets parallel reviewers skip snapshotting the working copy
        argv = [t for t in argv if t != "--ignore-working-copy"]
    if prog not in ALLOWED:
        return f"`{prog}` is not on the read-only allowlist"
    bad = FORBIDDEN_FLAGS.get(prog, ())
    short_bad = {b[1] for b in bad if len(b) == 2}
    for tok in argv[1:]:
        flag = tok.split("=", 1)[0]
        if prog == "go" and flag.startswith("--"):
            flag = flag[1:]  # go accepts -flag and --flag
        # git/jj/gh accept unambiguous long-flag abbreviations (--outp == --output)
        abbrev = flag.startswith("--") and len(flag) >= 3 and any(b.startswith(flag) for b in bad if b.startswith("--"))
        # bundled short flags: fd -Hx, git grep -nO
        bundled = prog not in NO_BUNDLING and re.match(r"^-[A-Za-z]{2,}", flag) and any(c in short_bad for c in flag[1:])
        if flag in bad or abbrev or bundled:
            return f"flag `{flag}` is not allowed for {prog}"
    if prog == "sed":
        # only `sed -n 'N,Mp' file`: sed scripts can write (w) and execute (e)
        if len(argv) < 3 or argv[1] != "-n" or not SED_PRINT.match(argv[2]):
            return "only `sed -n 'N,Mp' FILE` is allowed for sed"
        return None
    subs = ALLOWED[prog]
    if subs is ANY:
        if prog in ("ast-grep", "sg") and len(argv) > 1 and not argv[1].startswith("-") and argv[1] not in ("run", "scan"):
            return f"`{prog} {argv[1]}` is not allowed; use `run` or `scan`"
        return None
    if len(argv) < 2 or argv[1] not in subs:
        return f"`{prog} {argv[1] if len(argv) > 1 else ''}` is not allowed; allowed: {', '.join(sorted(subs))}"
    nested = NESTED.get((prog, argv[1]))
    if nested is not None and (len(argv) < 3 or argv[2] not in nested):
        return f"`{prog} {argv[1]} {argv[2] if len(argv) > 2 else ''}` is not allowed; allowed: {', '.join(sorted(nested))}"
    return None


def check(command: str) -> str | None:
    """Return None if allowed, else the reason it is blocked."""
    if "\n" in command or "`" in command or "$(" in command or "<(" in command or ">(" in command:
        return "command substitution and multi-line commands are not allowed"
    lexer = shlex.shlex(command, posix=True, punctuation_chars=True)
    lexer.whitespace_split = True
    try:
        argv = list(lexer)
    except ValueError as e:
        return f"could not parse command: {e}"
    segments, cur = [], []
    for tok in argv:
        if tok == "|":
            segments.append(cur)
            cur = []
        elif OPERATOR.match(tok):
            return "redirects and command chaining are not allowed; pipes between allowlisted commands are fine"
        else:
            cur.append(tok)
    segments.append(cur)
    if any(not seg for seg in segments):
        return "empty command"
    for seg in segments:
        reason = check_segment(seg)
        if reason:
            return reason
    return None


def check_chiasmus(tool: str, tool_input: dict) -> str | None:
    name = tool.removeprefix("mcp__chiasmus__")
    if name in CHIASMUS_BLOCKED:
        return f"{name} {CHIASMUS_BLOCKED[name]}"
    if tool_input.get("save_snapshot"):
        return "saving graph snapshots is reserved for the orchestrator"
    return None


def main() -> None:
    data = json.load(sys.stdin)
    if "--codex" in sys.argv and not CODEX_REVIEWERS.match(data.get("agent_type") or ""):
        return  # main session or a non-review subagent: no opinion
    tool = data.get("tool_name", "")
    tool_input = data.get("tool_input", {})
    if tool == "Bash":
        command = tool_input.get("command", "")
        if isinstance(command, list):  # argv form, e.g. ["bash", "-lc", "git log"]
            command = command[2] if len(command) == 3 and command[1] in ("-c", "-lc") else shlex.join(command)
        reason = check(command)
    elif tool in EDIT_TOOLS:
        reason = "reviewers are read-only; report the fix instead of applying it"
    elif tool.startswith("mcp__chiasmus__"):
        reason = check_chiasmus(tool, tool_input)
    else:
        return
    if reason:
        print(f"Blocked by read-only reviewer policy: {reason}", file=sys.stderr)
        sys.exit(2)
    print(json.dumps({"hookSpecificOutput": {
        "hookEventName": "PreToolUse",
        "permissionDecision": "allow",
        "permissionDecisionReason": "read-only reviewer tool",
    }}))


if __name__ == "__main__":
    main()
