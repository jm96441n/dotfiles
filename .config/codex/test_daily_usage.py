import json
import os
import subprocess
import sys
import unittest
from datetime import UTC, date, datetime
from pathlib import Path
from tempfile import TemporaryDirectory

from daily_usage import URI, daily_usage


def record(response_id, timestamp, model="openai.gpt-6.2-sol"):
    return json.dumps(
        {
            "type": "token_usage_record",
            "timestamp": timestamp,
            "payload": {
                "model": model,
                "response_id": response_id,
                "usage": {
                    "input_tokens": 100,
                    "cached_input_tokens": 70,
                    "cache_write_input_tokens": 20,
                    "output_tokens": 10,
                    "reasoning_output_tokens": 3,
                },
                "thread_token_usage": {"input_tokens": 100_000},
            },
        }
    )


class DailyUsageTest(unittest.TestCase):
    def test_counts_unique_openai_responses_in_utc_day_including_cached_input(self):
        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            # A resumed session can have records on both sides of midnight.
            active = home / "sessions/2026/03/07/rollout-old.jsonl"
            active.parent.mkdir(parents=True)
            first = record("first", "2026-03-08T00:00:00Z")
            active.write_text(
                "\n".join(
                    [
                        record("yesterday", "2026-03-07T23:59:59Z"),
                        first,
                        record("other-model", "2026-03-08T15:00:00Z", "zai.glm-5"),
                        record("tomorrow", "2026-03-09T00:00:00Z"),
                        '{"type":"token_usage_record",',
                    ]
                )
            )
            archive = home / "archived_sessions/rollout-archive.jsonl"
            archive.parent.mkdir()
            archive.write_text(first + "\n" + record("last", "2026-03-08T23:59:59Z"))
            mtime = datetime(2026, 3, 9, tzinfo=UTC).timestamp()
            for path in (active, archive):
                os.utime(path, (mtime, mtime))
            self.assertEqual(daily_usage(home, date(2026, 3, 8)), (200, 20))

    def test_mcp_lists_and_reads_footer(self):
        with TemporaryDirectory() as tmp:
            requests = [
                {"jsonrpc": "2.0", "id": 1, "method": "initialize"},
                {"jsonrpc": "2.0", "method": "notifications/initialized"},
                {"jsonrpc": "2.0", "id": 2, "method": "tools/list"},
                {
                    "jsonrpc": "2.0",
                    "id": 3,
                    "method": "resources/read",
                    "params": {"uri": URI},
                },
            ]
            result = subprocess.run(
                [sys.executable, str(Path(__file__).with_name("daily_usage.py"))],
                env={**os.environ, "CODEX_HOME": tmp},
                input="\n".join(map(json.dumps, requests)),
                text=True,
                capture_output=True,
                check=True,
            )
            initialized, listed, read = map(json.loads, result.stdout.splitlines())
            self.assertEqual(initialized["result"]["protocolVersion"], "2025-06-18")
            meta = listed["result"]["tools"][0]["_meta"]["openai/ui"]
            self.assertEqual(
                meta["entrypoints"], [{"type": "statusline", "resourceUri": URI}]
            )
            content = read["result"]["contents"][0]
            self.assertEqual(content["mimeType"], "application/json")
            self.assertEqual(
                json.loads(content["text"]),
                "OpenAI today · In 0 / 35M (0.0%) · Out 0 / 5M (0.0%)",
            )
