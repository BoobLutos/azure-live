#!/usr/bin/env python3
"""List requests in requests/dev/ by expiry state, for request-expiry.yml.

Writes to $GITHUB_OUTPUT:
  expired=<names whose expires_on is before today, space-separated>
  soon=<name:issue pairs that expire in exactly REMIND_DAYS days>
Request files are read as simple 'key: value' lines (the format the requests
workflow writes); values may be JSON-quoted or plain.
"""
import datetime
import glob
import json
import os
import re

REQUEST_DIR = "requests/dev"
REMIND_DAYS = 7
NAME = re.compile(r"^[a-z][a-z0-9-]{1,22}[a-z0-9]$")


def read(path):
    data = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.split("#", 1)[0] if not line.lstrip().startswith(("\"", "'")) else line
            if ":" not in line:
                continue
            key, value = line.split(":", 1)
            value = value.strip()
            try:
                data[key.strip()] = json.loads(value)
            except ValueError:
                data[key.strip()] = value.strip("\"'")
    return data


def main():
    today = datetime.date.today()
    expired, soon = [], []
    for path in sorted(glob.glob(f"{REQUEST_DIR}/*.yaml")):
        request = read(path)
        name = str(request.get("name", ""))
        if not NAME.match(name):
            continue  # the workspace's checks reject such a file anyway
        try:
            expires = datetime.date.fromisoformat(str(request.get("expires_on", "")))
        except ValueError:
            continue
        if expires < today:
            expired.append(name)
        elif expires - today == datetime.timedelta(days=REMIND_DAYS):
            issue = request.get("issue", 0)
            if isinstance(issue, int) and issue > 0:
                soon.append(f"{name}:{issue}")
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as f:
        f.write(f"expired={' '.join(expired)}\n")
        f.write(f"soon={' '.join(soon)}\n")
    print("expired:", expired or "none", "| expiring in", REMIND_DAYS, "days:", soon or "none")


if __name__ == "__main__":
    main()
