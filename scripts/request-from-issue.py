#!/usr/bin/env python3
"""Turn a request or removal issue into a change under requests/dev/.

Reads the issue only from the event file GitHub provides (GITHUB_EVENT_PATH):
no issue text is ever placed in a shell command. Every field is checked against
a fixed pattern or list. Writes the outcome for the workflow to $GITHUB_OUTPUT:
  ok=true|false, action=create|remove, name=<name>, branch=<branch>,
  message=<text for the issue comment>
"""
import datetime
import json
import os
import re
import sys

REQUEST_DIR = "requests/dev"
ALLOWED_AUTHORS = {"OWNER", "MEMBER", "COLLABORATOR"}
NAME = re.compile(r"^[a-z][a-z0-9-]{1,22}[a-z0-9]$")
TEAM = re.compile(r"^[a-z][a-z0-9-]{1,30}$")
BUDGETS = {"10", "20", "50"}
MAX_DAYS = 90


def out(**values):
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as f:
        for key, value in values.items():
            value = str(value).replace("\r", " ").replace("\n", " ")
            f.write(f"{key}={value}\n")


def fail(message):
    out(ok="false", message=message)
    sys.exit(0)


def fields(body):
    """Issue-form bodies are '### Label' headings, each followed by its value."""
    result, label = {}, None
    for line in (body or "").splitlines():
        heading = re.match(r"^###\s+(.*)$", line)
        if heading:
            label = heading.group(1).strip()
            result[label] = []
        elif label is not None:
            result[label].append(line)
    return {k: "\n".join(v).strip() for k, v in result.items()}


def main():
    with open(os.environ["GITHUB_EVENT_PATH"], encoding="utf-8") as f:
        event = json.load(f)
    issue = event["issue"]

    # 1. Who is asking: decided before any field is read.
    if issue.get("author_association") not in ALLOWED_AUTHORS:
        fail("Requests are accepted from repository collaborators only. Closing this issue.")

    labels = {l["name"] for l in issue.get("labels", [])}
    data = fields(issue.get("body"))
    name = data.get("Name", "")
    if not NAME.match(name):
        fail("Name must be 3–24 characters: lowercase letters, digits and dashes, starting with a letter.")
    path = f"{REQUEST_DIR}/{name}.yaml"
    number = int(issue["number"])

    if "removal" in labels:
        if not os.path.exists(path):
            fail(f"There is no request named {name}.")
        out(ok="true", action="remove", name=name, branch=f"removal/{name}-{number}",
            message=f"Removal of {name} proposed.")
        os.remove(path)
        return

    if "request" not in labels:
        fail("This issue is neither a request nor a removal.")
    if os.path.exists(path):
        fail(f"A request named {name} already exists. Choose another name.")

    team = data.get("Team", "")
    if not TEAM.match(team):
        fail("Team must be lowercase letters, digits and dashes, starting with a letter.")
    purpose = " ".join(data.get("Purpose", "").split())
    if not purpose or len(purpose) > 200:
        fail("Purpose must be 1–200 characters.")
    budget = data.get("Monthly budget (SEK)", "")
    if budget not in BUDGETS:
        fail("Monthly budget must be 10, 20 or 50.")
    try:
        expires = datetime.date.fromisoformat(data.get("End date", ""))
    except ValueError:
        fail("End date must be a date in the form YYYY-MM-DD.")
    today = datetime.date.today()
    if not today < expires <= today + datetime.timedelta(days=MAX_DAYS):
        fail(f"End date must be after today and at most {MAX_DAYS} days ahead.")

    request = {
        "name": name,
        "team": team,
        "purpose": purpose,
        "budget_sek": int(budget),
        "expires_on": expires.isoformat(),
        "requested_by": issue["user"]["login"],
        "issue": number,
    }
    # JSON is valid YAML, and json.dumps quotes every string safely.
    with open(path, "w", encoding="utf-8") as f:
        f.write(f"# Request from issue #{number}. Written by .github/workflows/requests.yml.\n")
        for key, value in request.items():
            f.write(f"{key}: {json.dumps(value, ensure_ascii=False)}\n")
    out(ok="true", action="create", name=name, branch=f"request/{name}-{number}",
        message=f"Request for {name} prepared.")


if __name__ == "__main__":
    main()
