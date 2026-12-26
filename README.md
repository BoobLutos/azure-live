# azure-live

Live configuration for a multi-environment Azure landing zone, deployed through
API-driven HCP Terraform workspaces from GitHub Actions. Each folder below is
the working directory of exactly one workspace. Subscriptions, management
groups, identities and the workspaces themselves come from a separate, private
bootstrap configuration.

| Folder | HCP workspace | Subscription | Apply |
|---|---|---|---|
| `platform/governance` | plat-governance | (management groups at `alz`) | Confirm |
| `platform/management` | plat-management | management | Confirm |
| `platform/connectivity` | plat-connectivity | connectivity | Confirm |
| `landingzones/dev/baseline` | lz-dev-baseline | lz_dev | Confirm |
| `landingzones/dev/network` | lz-dev-network | lz_dev | Confirm |
| `landingzones/dev/aks` | lz-dev-aks | lz_dev | Confirm (normally empty; [runbook](docs/runbooks/aks.md)) |
| `landingzones/dev/requests` | lz-dev-requests | lz_dev | Confirm (one resource group per file in `requests/dev/`) |
| `landingzones/prod/baseline` | lz-prod-baseline | lz_prod | Confirm |
| `landingzones/prod/network` | lz-prod-network | lz_prod | Confirm |

A merged change runs only in the workspaces it affects
(`.github/hcp-workspaces.json`), in apply order:
governance → management → connectivity → {dev, prod} baseline → dev requests, network → dev AKS.

## How a change flows

```mermaid
flowchart LR
  pr["Pull request"] --> checks["pr-checks<br/>fmt · validate · tflint<br/>OPA unit tests · gitleaks"]
  pr --> plan["hcp-runs<br/>speculative plan in HCP<br/>(Reader identity)"]
  plan --> opa["OPA guardrails<br/>on HCP's plan JSON"]
  checks --> merge{"protect-main<br/>ruleset"}
  opa --> merge
  merge -->|squash merge| run["hcp-runs<br/>gated plan, then real run<br/>in apply order"]
  run --> confirm["Confirm & apply<br/>in HCP"]
  confirm --> azure["Azure<br/>(apply identity, OIDC)"]
  azure -.-> drift["drift-check, nightly"]
```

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
   real run, in apply order. Every run waits for **Confirm & apply** in HCP
   (decision 6). Confirm upstream workspaces first (management before
   connectivity before the spokes).
6. Every night, `drift-check` queues plan-only runs and opens a `drift` issue if
   live Azure differs from `main`. Every 8 hours, `aks-reaper` destroys the dev
   AKS cluster if one is still running.

Which workspaces a change affects is defined once, in
`.github/hcp-workspaces.json`. To re-run workspaces by hand: Actions →
`hcp-runs` → Run workflow (names, or `all`).

Why uploads instead of HCP pulling from GitHub: see decision 12.

## Guardrails

| Layer | Where | What it stops |
|---|---|---|
| Azure Policy | Azure, at the `alz` management group | Anything, however it's created (portal, CLI, Terraform) |
| OPA `guardrails.rego` | GitHub Actions (`hcp-runs`), on HCP's plan JSON, before any run that can apply | A Terraform change before it reaches Azure |
| OPA unit tests | GitHub Actions | A broken or weakened guardrail before it's merged |
| Constrained delegation | Azure RBAC conditions on the landing-zone identities | Granting any role outside an allow-list of workload roles |

OPA rules: no Firewall, Bastion, gateways, DDoS plan, Application Gateway,
NAT gateway or extra AKS node pools; public IPs only for AKS egress; AKS only
private, Free tier, small and with ephemeral disks; Sweden Central only;
`env`, `owner` and `phase` tags; Defender plans on Free; Log Analytics capped
at 0.15 GB/day and 30 days.

In Azure Policy, `Enforce-Locations`, `Enforce-RG-Locations`,
`Deny-Costly-Resources` and `Require-RG-Tags` at `alz` are enforced, and so
are the upstream Azure landing zones assignments except the Key Vault
guardrails (decisions 18 and 21). `Deploy-Diag-Lite` deploys diagnostic
settings (decision 19). See [lib/README.md](lib/README.md) for what was kept
from the library and what was left out.

Exceptions are policy exemptions owned by governance, never by the landing
zone that needs them (`platform/governance/exemptions.tf`, none active): one
assignment, one subscription, resource selectors by type, category Waiver and
an expiry date, added and removed in pull requests.

### Management groups

```mermaid
flowchart TB
  tenant["Tenant Root Group"] --> mg_alz["alz: Enforce-Locations, Enforce-RG-Locations,<br/>Deny-Costly-Resources, Require-RG-Tags, Deploy-Diag-Lite"]
  mg_alz --> mg_platform["platform"]
  mg_alz --> mg_lz["landingzones"]
  mg_alz --> mg_sandbox["sandbox<br/>Azure subscription 1"]
  mg_alz --> mg_decom["decommissioned"]
  mg_platform --> mg_mgmt["management<br/>sub-platform-management-001"]
  mg_platform --> mg_conn["connectivity<br/>sub-platform-connectivity-001"]
  mg_platform --> mg_ident["identity"]
  mg_lz --> mg_corp["corp (no public endpoints)"]
  mg_lz --> mg_online["online"]
  mg_corp --> sub_dev["sub-lz-corp-dev-001"]
  mg_corp --> sub_prod["sub-lz-corp-prod-001"]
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

```mermaid
flowchart LR
  vnet_dev["vnet-dev-swc<br/>10.20.0.0/20<br/>sub-lz-corp-dev-001"] <-->|peering| vnet_hub["vnet-hub-swc<br/>10.10.0.0/22<br/>sub-platform-connectivity-001"]
  vnet_hub <-->|peering| vnet_prod["vnet-prod-swc<br/>10.30.0.0/20<br/>sub-lz-corp-prod-001"]
```

Each spoke peers with the hub in both directions (`modules/spoke-network`);
dev and prod are not peered with each other. Each subscription with a network
has a Network Watcher in `NetworkWatcherRG`.

## Every subscription's baseline

`modules/subscription-baseline` gives each subscription a monthly budget (alerts
at 50/80/100% actual and 100% forecast), activity-log export to the central Log
Analytics workspace, Defender for Cloud plans pinned to Free, a Defender
security contact, and four free activity log alerts that email the alert
address: Service Health, policy denials, role assignment changes, and NSG or
route table changes. Budgets (in the billing currency, SEK): management, connectivity and
sandbox 20 kr, dev 50 kr, prod 100 kr.

Resource logs reach the central workspace through Azure Policy:
`Deploy-Diag-Lite` (DeployIfNotExists, audit category group) covers Key Vault,
Container Registry and Log Analytics workspaces; `scripts/remediate-diag-lite.sh`
brings existing resources in line.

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

## Self-service requests

People who don't work in Git can request a resource group in the dev
subscription through an issue form (**Issues → New issue → Request a
resource group**). The `requests` workflow checks that the author is a
collaborator, validates every field, writes a request file under
`requests/dev/` and opens a pull request through the `azure-live-requests`
GitHub App. From there the normal pipeline applies: checks, HCP plan, OPA,
merge and Confirm & apply in the `lz-dev-requests` workspace.

```mermaid
flowchart LR
  form["Issue form"] --> wf["requests workflow<br/>collaborators only, fields validated"]
  wf --> pr["Pull request<br/>requests/dev/name.yaml"]
  pr --> pipe["Checks, HCP plan, OPA"]
  pipe --> apply["Merge, Confirm & apply"]
  apply --> rg["rg-req-name-swc<br/>with a monthly budget"]
```

Each request is data only: name, team, purpose, budget (10, 20 or 50 kr) and
an end date at most 90 days ahead. Removal uses a second form, and the daily
`request-expiry` workflow proposes removal for every request past its end
date. The repository
limits interactions to collaborators. Runbook:
[docs/runbooks/requests.md](docs/runbooks/requests.md).

## Dev AKS cluster (on demand)

`landingzones/dev/aks` describes a private AKS cluster in `snet-aks`. The
workspace is normally empty; the cluster is created for a test and destroyed
afterwards ([runbook](docs/runbooks/aks.md)).

- Private API server, Free tier, Entra ID sign-in with Azure RBAC, local
  accounts disabled; access with `az aks command invoke`, no VPN or jump box.
- One Standard_D2ads_v5 node with an ephemeral OS disk, Azure CNI Overlay with
  Cilium, egress through a tagged public IP on the AKS load balancer.
- Azure Policy add-on enforcing the pod-security policies inside the cluster;
  `kube-audit-admin` and `guard` logs to the central workspace.
- Workloads through Flux, pulling `apps/dev` from this repository. HCP
  Terraform manages the cluster only through Azure Resource Manager.
- Needs the governance exemption `aks-dev-phase3` while it exists, because
  `Deny-Costly-Resources` blocks clusters and public IPs.
- `aks-reaper` destroys it every 8 hours unless the repository variable
  `AKS_KEEP_UNTIL` is in the future. About 1.5 kr/hour while it exists.

## Secrets and identifiers

There are none in this repo. Azure sign-in is OIDC (HCP dynamic credentials).
Tenant, subscription and client IDs live in the HCP variable set
`azure-alz-common`, and so does the alert address (`TF_VAR_alert_email`,
sensitive). The only GitHub secret is `TFE_TOKEN` (an Actions secret and, for Dependabot
PRs, a Dependabot secret), used by `hcp-runs`, the drift check and
`aks-reaper`. Bootstrap (private, not in this repo) keeps its own values in a
local `terraform.tfvars`.

## Repository settings (one-time)

- Repository variable `HCP_ORG` and secret `TFE_TOKEN` (an owners-team API token;
  organization tokens can't queue runs). Optional variable `AKS_KEEP_UNTIL`
  (UTC timestamp) keeps the dev cluster past the safety net.
- Ruleset: `scripts/apply-ruleset.sh` (needs `gh` signed in as the owner).
- Squash merging only: Settings → General → Pull Requests.

## Layout

```
platform/ landingzones/   workspace folders (one per HCP workspace)
modules/                  local modules: platform-conventions, subscription-baseline, spoke-network
lib/                      ALZ library overrides (archetypes, policy assignments)
policies/opa/             guardrails.rego + unit tests
apps/dev/                 workloads Flux applies to the dev AKS cluster
scripts/                  ruleset, drift-check, OPA gate, remediation and AKS safety-net helpers
docs/decisions.md         why things are the way they are (decisions 1–22)
requests/dev/             self-service request files, one per resource group
docs/runbooks/            step-by-step procedures (AKS, requests)
```
