# Requests for the dev subscription

One file per request, `<name>.yaml`, read by the `lz-dev-requests` workspace
(`landingzones/dev/requests`). Each file becomes a resource group
`rg-req-<name>-swc` with a monthly budget.

Normally the files are written by the **Request a resource group** issue form
and removed by the **Remove a requested resource group** form or by the
`request-expiry` workflow. A hand-written file must follow the same format:

```yaml
name: team-a-sandbox        # a-z, 0-9 and -, 3 to 24 characters; = file name
team: team-a
purpose: "Testing the new reporting pipeline"
budget_sek: 20              # 10, 20 or 50
expires_on: "2027-02-28"    # at most 90 days ahead
requested_by: "octocat"     # GitHub user who asked
issue: 0                    # issue number, 0 for a hand-written request
```
