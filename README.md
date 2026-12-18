# azure-live

Live configuration for a multi-environment Azure landing zone, deployed through
VCS-driven HCP Terraform workspaces. Each folder below is the working directory
of exactly one workspace.

| Folder | HCP workspace | Subscription | Apply |
|---|---|---|---|
| `platform/governance` | plat-governance | (management groups at `alz`) | Confirm |
| `platform/management` | plat-management | management | Confirm |
| `platform/connectivity` | plat-connectivity | connectivity | Confirm |
| `landingzones/dev/baseline` | lz-dev-baseline | lz_dev | Auto |
| `landingzones/dev/network` | lz-dev-network | lz_dev | Auto |
| `landingzones/prod/baseline` | lz-prod-baseline | lz_prod | Confirm |
| `landingzones/prod/network` | lz-prod-network | lz_prod | Confirm |

A merged change in a folder queues a run only in that folder's workspace. A
successful apply then triggers the next workspace in the chain:
governance → management → connectivity → {dev, prod} baseline → network.

## How a change flows

1. Branch from a freshly pulled `main`, change, open a pull request.
2. GitHub Actions `pr-checks`: `terraform` (fmt, validate, tflint), `policy-tests`
   (OPA unit tests), `secrets` (gitleaks).
3. GitHub Actions `hcp-runs` uploads the code to every affected HCP workspace
   as a speculative plan (Reader identity), runs the OPA guardrails against
   HCP's plan JSON, and comments each result on the PR. `hcp-plans` sums them up.
4. All four checks are required by the `protect-main` ruleset. Merge with
   squash; history stays linear.
5. On merge, `hcp-runs` repeats the guarded speculative plan for each affected
   workspace and, only if the guardrails pass, uploads the code and starts the
   real run, in apply order. Dev applies automatically; platform and prod wait
   for **Confirm & apply** in HCP. Confirm upstream workspaces first
   (management before connectivity before the spokes).
6. Every night, `drift-check` queues plan-only runs and opens a `drift` issue if
   live Azure differs from `main`.

Which workspaces a change affects is defined once, in
`.github/hcp-workspaces.json`. To re-run workspaces by hand: Actions →
`hcp-runs` → Run workflow (names, or `all`).

Why uploads instead of HCP pulling from GitHub: see decision 12.

## Guardrails (three layers)

| Layer | Where | What it stops |
|---|---|---|
| Azure Policy | Azure, at the `alz` management group | Anything, however it's created (portal, CLI, Terraform) |
| OPA `guardrails.rego` | GitHub Actions (`hcp-runs`), on HCP's plan JSON, before any run that can apply | A Terraform change before it reaches Azure |
| OPA unit tests | GitHub Actions | A broken or weakened guardrail before it's merged |

Phase 1 rules: no Firewall, Bastion, gateways, DDoS plan, Application Gateway,
NAT gateway, public IPs or AKS; Sweden Central only; `env`, `owner` and `phase`
tags; Defender plans on Free; Log Analytics capped at 0.15 GB/day and 30 days.

In Azure Policy these are `Enforce-Locations`, `Enforce-RG-Locations`,
`Deny-Costly-Resources` and `Require-RG-Tags` at `alz`, all enforced. The
upstream Azure landing zones assignments are deployed report-only; see
[lib/README.md](lib/README.md) for what was kept, what was left out and how to
start enforcing.

### Management groups

```
Tenant Root Group
└── alz                       Enforce-Locations, Enforce-RG-Locations, Deny-Costly-Resources, Require-RG-Tags
    ├── platform
    │   ├── management        sub-platform-management-001
    │   ├── connectivity      sub-platform-connectivity-001
    │   └── identity
    ├── landingzones
    │   ├── corp              sub-lz-corp-dev-001, sub-lz-corp-prod-001
    │   └── online
    ├── sandbox               Azure subscription 1
    └── decommissioned
```

## Network

Hub and spoke, free tier only: no firewall, gateways, Bastion, NAT gateway or
public IPs (blocked by policy). Every subnet has its own NSG with an explicit
`Deny-Internet-Inbound` rule.

| Network | Subscription | Address space | Subnets |
|---|---|---|---|
| `vnet-hub-swc` | connectivity | 10.10.0.0/22 | `snet-shared` 10.10.0.0/24 (rest reserved for a firewall or gateway) |
| `vnet-dev-swc` | lz_dev | 10.20.0.0/20 | `snet-workload` 10.20.0.0/24, `snet-aks` 10.20.4.0/22 (Phase 3) |
| `vnet-prod-swc` | lz_prod | 10.30.0.0/20 | `snet-workload` 10.30.0.0/24, `snet-aks` 10.30.4.0/22 (Phase 3) |

Each spoke peers with the hub in both directions (`modules/spoke-network`);
dev and prod are not peered with each other. Each subscription with a network
has its own tagged Network Watcher.

## Every subscription's baseline

`modules/subscription-baseline` gives each subscription a monthly budget (alerts
at 50/80/100% actual and 100% forecast), activity-log export to the central Log
Analytics workspace, Defender for Cloud plans pinned to Free, a Defender
security contact, and four free activity log alerts that email the alert
address: Service Health, policy denials, role assignment changes, and NSG or
route table changes. Budgets (in the billing currency, SEK): management, connectivity and
sandbox 20 kr, dev 50 kr, prod 100 kr.

The management subscription also holds the **Landing zone compliance**
workbook (Azure Monitor → Workbooks): enforcement modes per management group,
non-compliant resources, requests denied by policy, and Deploy-Diag-Lite
coverage.

| Subscription | Applied by |
|---|---|
| management, sandbox | plat-management |
| connectivity | plat-connectivity |
| lz_dev / lz_prod | lz-dev-baseline / lz-prod-baseline |

`modules/platform-conventions` holds the names and IDs several workspaces need
(region, central workspace ID), so no workspace reads another's state.

## Secrets and identifiers

There are none in this repo. Azure sign-in is OIDC (HCP dynamic credentials).
Tenant, subscription and client IDs live in the HCP variable set
`azure-alz-common`, and so does the alert address (`TF_VAR_alert_email`,
sensitive). The only GitHub secret is `TFE_TOKEN` (an Actions secret and, for Dependabot
PRs, a Dependabot secret), used by `hcp-runs` and the drift check.

## Repository settings (one-time)

- Repository variable `HCP_ORG` and secret `TFE_TOKEN` (an owners-team API token;
  organization tokens can't queue runs).
- Ruleset: `scripts/apply-ruleset.sh` (needs `gh` signed in as the owner).
- Squash merging only: Settings → General → Pull Requests.

## Layout

```
platform/ landingzones/   workspace folders (one per HCP workspace)
modules/                  local modules: platform-conventions, subscription-baseline, spoke-network
lib/                      ALZ library overrides (archetypes, policy assignments)
policies/opa/             guardrails.rego + unit tests
scripts/                  ruleset and drift-check helpers
docs/decisions.md         why things are the way they are
```
