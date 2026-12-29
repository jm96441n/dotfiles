"""Claude Code statusline for the dev VM's daily token budgets."""

import json
import os
from datetime import UTC, datetime, time, timedelta
from pathlib import Path

INPUT_QUOTA = 35_000_000
OUTPUT_QUOTA = 5_000_000


def daily_usage(claude_home, day):
    start = datetime.combine(day, time.min, UTC).timestamp()
    end = datetime.combine(day + timedelta(days=1), time.min, UTC).timestamp()
    seen = set()
    input_tokens = output_tokens = 0
    # rglob also covers subagent transcripts nested under each session.
    for path in (claude_home / "projects").rglob("*.jsonl"):
        try:
            if path.stat().st_mtime < start:
                continue
            with path.open("rb") as stream:
                for line in stream:
                    if b'"usage"' not in line:
                        continue
                    try:
                        record = json.loads(line)
                        if record.get("type") != "assistant":
                            continue
                        timestamp = datetime.fromisoformat(
                            record["timestamp"]
                        ).timestamp()
                        if not start <= timestamp < end:
                            continue
                        message = record["message"]
                        # Each content block is logged with the same id and usage;
                        # resumed sessions also copy earlier messages.
                        message_id = message["id"]
                        if not message_id or message_id in seen:
                            continue
                        usage = message["usage"]
                        total_input = (
                            usage["input_tokens"]
                            + (usage.get("cache_read_input_tokens") or 0)
                            + (usage.get("cache_creation_input_tokens") or 0)
                        )
                        output = usage["output_tokens"]
                    except (ValueError, KeyError, TypeError, AttributeError):
                        # A concurrent writer can leave a partial final line.
                        continue
                    seen.add(message_id)
                    input_tokens += total_input
                    output_tokens += output
        except FileNotFoundError:
            continue
    return input_tokens, output_tokens


def render(claude_home, day):
    used_in, used_out = daily_usage(claude_home, day)
    return (
        f"Claude today · In {used_in:,} / {INPUT_QUOTA // 1_000_000}M ({used_in / INPUT_QUOTA:.1%})"
        f" · Out {used_out:,} / {OUTPUT_QUOTA // 1_000_000}M ({used_out / OUTPUT_QUOTA:.1%})"
    )


def main():
    claude_home = Path(os.environ.get("CLAUDE_CONFIG_DIR") or Path.home() / ".claude")
    try:
        print(render(claude_home, datetime.now(UTC).date()))
    except OSError:
        print("Claude today · local usage unavailable")


if __name__ == "__main__":
    main()
