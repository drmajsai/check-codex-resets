#!/usr/bin/env bash
set -euo pipefail

AUTH_PATH="${CODEX_AUTH_PATH:-$HOME/.codex/auth.json}"
TIMEZONE="${1:-${TZ:-UTC}}"

python3 - "$AUTH_PATH" "$TIMEZONE" <<'PY'
from __future__ import annotations

import datetime as dt
import json
import sys
import urllib.error
import urllib.request
from pathlib import Path
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

ENDPOINT = "https://chatgpt.com/backend-api/wham/rate-limit-reset-credits"


def fail(message: str) -> None:
    print(f"error: {message}", file=sys.stderr)
    raise SystemExit(1)


def parse_time(value: str) -> dt.datetime:
    return dt.datetime.fromisoformat(value.replace("Z", "+00:00"))


auth_path = Path(sys.argv[1]).expanduser()
timezone_name = sys.argv[2]

try:
    timezone = ZoneInfo(timezone_name)
except ZoneInfoNotFoundError:
    fail(f"unknown timezone: {timezone_name}")

try:
    auth = json.loads(auth_path.read_text())
except FileNotFoundError:
    fail(f"missing auth file: {auth_path}")
except json.JSONDecodeError:
    fail(f"auth file is not valid JSON: {auth_path}")

tokens = auth.get("tokens") or {}
access_token = tokens.get("access_token")
account_id = tokens.get("account_id")
if not access_token or not account_id:
    fail("auth file is missing tokens.access_token or tokens.account_id")

request = urllib.request.Request(
    ENDPOINT,
    headers={
        "Authorization": f"Bearer {access_token}",
        "ChatGPT-Account-ID": account_id,
        "originator": "Codex Desktop",
    },
)

try:
    with urllib.request.urlopen(request, timeout=20) as response:
        data = json.loads(response.read().decode("utf-8"))
except urllib.error.HTTPError as exc:
    fail(f"endpoint returned HTTP {exc.code}")
except urllib.error.URLError as exc:
    fail(f"could not reach endpoint: {exc.reason}")
except json.JSONDecodeError:
    fail("endpoint returned invalid JSON")

credits = data.get("credits") or []
available_count = data.get("available_count")
if type(available_count) is not int:
    available_count = len(credits)

print(f"{available_count} reset credit{'s' if available_count != 1 else ''} available")
print(f"Timezone shown: {timezone_name}")

if not credits:
    raise SystemExit(0)

print()
for credit in credits:
    title = str(credit.get("title") or "Codex reset credit").split(" (", 1)[0]
    status = str(credit.get("status") or "unknown")
    status_suffix = "" if status == "available" else f" ({status})"
    expires_at = credit.get("expires_at")

    if not expires_at:
        print(f"{title}{status_suffix}: expires unknown")
        continue

    utc = parse_time(expires_at)
    local = utc.astimezone(timezone)
    print(
        f"{title}{status_suffix}: expires "
        f"{local.strftime('%Y-%m-%d %H:%M %Z')} / "
        f"{utc.strftime('%Y-%m-%d %H:%M UTC')}"
    )
PY
