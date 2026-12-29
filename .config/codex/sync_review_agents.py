#!/usr/bin/env python3
"""Generate .config/codex/agents/review*.toml from the Claude agents in .config/claude/agents/review*.md.

The Claude markdown files are the source of truth; rerun this after editing them.
Read-only enforcement for Codex reviewers comes from the PreToolUse hook in config.toml
(role files can't set sandbox_mode or hooks; Codex strips them).
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
CLAUDE_AGENTS = ROOT.parent / "claude" / "agents"
CODEX_AGENTS = ROOT / "agents"

ORCHESTRATOR_PREAMBLE = (
    "Use shell commands for read-only inspection. Use `jj --ignore-working-copy` for repository inspection "
    "and ask the caller to snapshot pending edits before delegating the review. Delegate using the Codex "
    "subagent tools with the named reviewer roles (`@review-x` below means the `review-x` role), wait for "
    "their reports, and close the reviewer threads when finished."
)
REVIEWER_PREAMBLE = (
    "Use read-only shell commands to inspect the requested scope. Read files with `cat`, `nl -ba FILE`, or "
    "`sed -n 'N,Mp' FILE`. File edits are blocked: report fixes instead of applying them."
)
# Claude-specific wording -> Codex wording
REPLACEMENTS = {
    "You have Bash, restricted by a hook to read-only commands.": "Your shell commands are restricted by a hook to read-only commands.",
}


def parse(md: str) -> tuple[dict, str]:
    _, front, body = md.split("---", 2)
    meta = {}
    for line in front.splitlines():
        if ":" in line and not line.startswith((" ", "\t")):
            key, val = line.split(":", 1)
            meta[key.strip()] = val.strip()
    return meta, body.strip()


def render(meta: dict, body: str) -> str:
    for a, b in REPLACEMENTS.items():
        body = body.replace(a, b)
    preamble = ORCHESTRATOR_PREAMBLE if meta["name"] == "review" else REVIEWER_PREAMBLE
    instructions = f"{preamble}\n\n{body}\n"
    if "'''" in instructions:
        sys.exit(f"{meta['name']}: body contains ''' which can't go in a TOML literal string")
    return (
        f"# Generated from .config/claude/agents/{meta['name']}.md by sync_review_agents.py; edit that file instead.\n"
        f"name = {json.dumps(meta['name'])}\n"
        f"description = {json.dumps(meta['description'])}\n"
        'model_reasoning_effort = "high"\n'
        f"developer_instructions = '''\n{instructions}'''\n"
    )


def main() -> None:
    for src in sorted(CLAUDE_AGENTS.glob("review*.md")):
        meta, body = parse(src.read_text())
        dst = CODEX_AGENTS / f"{meta['name']}.toml"
        dst.write_text(render(meta, body))
        print(f"wrote {dst.relative_to(ROOT.parent.parent)}")


if __name__ == "__main__":
    main()
