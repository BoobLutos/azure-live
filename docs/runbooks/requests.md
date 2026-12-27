# Runbook: self-service resource groups

Requests become resource groups `rg-req-<name>-swc` in the dev subscription,
each with a monthly budget (10, 20 or 50 kr). Workspace `lz-dev-requests`,
data in `requests/dev/`, design in `docs/decisions.md`, decision 22.

## Request (for the requester)

1. In the repository, open **Issues → New issue → Request a resource group**.
2. Fill in name, team, purpose, monthly budget and end date (at most 90 days
   ahead), and submit.
3. Within a minute a comment links the pull request that was opened for you.
   The issue closes when the request has been merged.

Removal works the same way with **Remove a requested resource group**.

## Approve (for the platform team)

1. Open the pull request from the issue comment. `hcp-plans` shows the
   `lz-dev-requests` plan: 2 to add for a request (resource group and
   budget), 2 to destroy for a removal.
2. Merge, then **Confirm & apply** the `lz-dev-requests` run in HCP.
3. A removal fails if the resource group still contains resources: check with
   the team, empty it, and run the apply again.

## End dates

Every day at 06:41 UTC, `request-expiry`:

- comments on the request's issue 7 days before its end date;
- opens a pull request "Expired: resource group <name>" once the date has
  passed (one per request; an open one isn't duplicated).

Merge and confirm it to remove the resource group, or close it and move
`expires_on` in the request file in a pull request to keep it longer (at most
90 days ahead of that change). Run it by hand with
`gh workflow run request-expiry.yml`.

## One-time setup

- GitHub App `azure-live-requests` (Contents, Pull requests and Issues: read
  and write; installed on this repository only): repository variable
  `REQUESTS_APP_ID` and secret `REQUESTS_APP_PRIVATE_KEY`.
- Repository **Settings → Moderation options → Interaction limits → Limit to
  repository collaborators**. The limit lasts at most 6 months: renew it.
- Labels `request` and `removal`. The issue forms attach them, but only if
  they already exist; without them the `requests` workflow skips the issue.
  ```bash
  gh label create request --color 0E8A16 --description "Self-service request (issue form)"
  gh label create removal --color B60205 --description "Self-service removal (issue form)"
  ```
