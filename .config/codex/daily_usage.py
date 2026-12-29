"""Read-only Codex MCP footer for the dev VM's OpenAI token budgets."""

import json
import os
import sys
from datetime import UTC, datetime, time, timedelta
from pathlib import Path
from time import monotonic

INPUT_QUOTA = 35_000_000
OUTPUT_QUOTA = 5_000_000
URI = "ui://daily-usage/footer"
TOOL = {
    "name": "statusline",
    "title": "OpenAI daily token usage",
    "inputSchema": {"type": "object"},
    "_meta": {
        "openai/ui": {"entrypoints": [{"type": "statusline", "resourceUri": URI}]}
    },
}


def daily_usage(codex_home, day):
    start = datetime.combine(day, time.min, UTC).timestamp()
    end = datetime.combine(day + timedelta(days=1), time.min, UTC).timestamp()
    seen = set()
    input_tokens = output_tokens = 0
    for directory in ("sessions", "archived_sessions"):
        for path in (codex_home / directory).rglob("rollout-*.jsonl"):
            try:
                if path.stat().st_mtime < start:
                    continue
                with path.open("rb") as stream:
                    for line in stream:
                        if b'"token_usage_record"' not in line:
                            continue
                        try:
                            record = json.loads(line)
                            if record["type"] != "token_usage_record":
                                continue
                            timestamp = datetime.fromisoformat(
                                record["timestamp"]
                            ).timestamp()
                            if not start <= timestamp < end:
                                continue
                            payload = record["payload"]
                            if not (payload.get("model") or "").startswith("openai."):
                                continue
                            response_id = payload["response_id"]
                            if not response_id or response_id in seen:
                                continue
                            usage = payload["usage"]
                            # The reported input total already includes cache hits.
                            total_input = usage["input_tokens"]
                            output = usage["output_tokens"]
                        except (ValueError, KeyError, TypeError, AttributeError):
                            # A concurrent writer can leave a partial final line.
                            continue
                        seen.add(response_id)
                        input_tokens += total_input
                        output_tokens += output
            except FileNotFoundError:
                # A session may move into the archive while we scan.
                continue
    return input_tokens, output_tokens


def render(codex_home, day):
    used_in, used_out = daily_usage(codex_home, day)
    return (
        f"OpenAI today · In {used_in:,} / {INPUT_QUOTA // 1_000_000}M ({used_in / INPUT_QUOTA:.1%})"
        f" · Out {used_out:,} / {OUTPUT_QUOTA // 1_000_000}M ({used_out / OUTPUT_QUOTA:.1%})"
    )


def main():
    codex_home = Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex")
    cached_day, refresh_at, footer = None, 0, None
    for line in sys.stdin.buffer:
        request = json.loads(line)
        if "id" not in request:
            continue
        reply = {"jsonrpc": "2.0", "id": request["id"]}
        method = request.get("method")
        if method == "initialize":
            result = {
                "protocolVersion": "2025-06-18",
                "capabilities": {"tools": {}, "resources": {}},
                "serverInfo": {"name": "daily-usage", "version": "1.0"},
            }
        elif method == "ping":
            result = {}
        elif method == "tools/list":
            result = {"tools": [TOOL]}
        elif (
            method == "tools/call"
            and request.get("params", {}).get("name") == TOOL["name"]
        ):
            result = {
                "content": [
                    {"type": "text", "text": f"The statusline resource is {URI}."}
                ]
            }
        elif method == "resources/list":
            result = {
                "resources": [
                    {"name": "footer", "uri": URI, "mimeType": "application/json"}
                ]
            }
        elif method == "resources/templates/list":
            result = {"resourceTemplates": []}
        elif method == "resources/read" and request.get("params", {}).get("uri") == URI:
            day = datetime.now(UTC).date()
            if day != cached_day or monotonic() >= refresh_at:
                try:
                    footer = render(codex_home, day)
                except OSError:
                    footer = "OpenAI today · local usage unavailable"
                cached_day, refresh_at = day, monotonic() + 10
            result = {
                "contents": [
                    {
                        "uri": URI,
                        "mimeType": "application/json",
                        "text": json.dumps(footer),
                    }
                ]
            }
        else:
            reply["error"] = {"code": -32601, "message": "Method or resource not found"}
            print(json.dumps(reply), flush=True)
            continue
        reply["result"] = result
        print(json.dumps(reply), flush=True)


if __name__ == "__main__":
    main()
