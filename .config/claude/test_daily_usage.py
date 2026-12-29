import json
import os
import subprocess
import sys
import unittest
from datetime import UTC, date, datetime
from pathlib import Path
from tempfile import TemporaryDirectory

from daily_usage import daily_usage


def record(message_id, timestamp, kind="assistant"):
    return json.dumps(
        {
            "type": kind,
            "timestamp": timestamp,
            "message": {
                "id": message_id,
                "usage": {
                    "input_tokens": 10,
                    "cache_read_input_tokens": 70,
                    "cache_creation_input_tokens": 20,
                    "output_tokens": 10,
                },
            },
        }
    )


class DailyUsageTest(unittest.TestCase):
    def test_counts_unique_messages_in_utc_day_including_cache(self):
        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            session = home / "projects/-repo/session.jsonl"
            session.parent.mkdir(parents=True)
            first = record("first", "2026-03-08T00:00:00Z")
            session.write_text(
                "\n".join(
                    [
                        record("yesterday", "2026-03-07T23:59:59Z"),
                        first,
                        first,  # same message logged once per content block
                        record("user", "2026-03-08T12:00:00Z", "user"),
                        record("tomorrow", "2026-03-09T00:00:00Z"),
                        '{"type":"assistant","usage":',
                    ]
                )
            )
            subagent = home / "projects/-repo/session/subagents/agent-1.jsonl"
            subagent.parent.mkdir(parents=True)
            subagent.write_text(first + "\n" + record("last", "2026-03-08T23:59:59Z"))
            mtime = datetime(2026, 3, 9, tzinfo=UTC).timestamp()
            for path in (session, subagent):
                os.utime(path, (mtime, mtime))
            self.assertEqual(daily_usage(home, date(2026, 3, 8)), (200, 20))

    def test_prints_statusline(self):
        with TemporaryDirectory() as tmp:
            result = subprocess.run(
                [sys.executable, str(Path(__file__).with_name("daily_usage.py"))],
                env={**os.environ, "CLAUDE_CONFIG_DIR": tmp},
                input="{}",
                text=True,
                capture_output=True,
                check=True,
            )
            self.assertEqual(
                result.stdout.strip(),
                "Claude today · In 0 / 35M (0.0%) · Out 0 / 5M (0.0%)",
            )


if __name__ == "__main__":
    unittest.main()
