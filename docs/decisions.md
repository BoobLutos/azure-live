# Decisions

Short records of choices that shape this landing zone. Newest last.

## 1. One subscription per platform function and environment

Four subscriptions (management, connectivity, lz-dev, lz-prod) plus the original
free-account subscription as sandbox. Environments are subscriptions under the
same archetype, not separate management groups, following Azure landing zone
guidance; prod gets stricter assignments at subscription scope.
*Constraint found:* MCA accounts bought on Azure.com can create one subscription
per 24 hours and five in total, so creation was staggered over four days.

## 2. No stored secrets; OIDC everywhere

HCP Terraform dynamic credentials sign in to Entra ID per run phase. Plan runs
(including pull-request plans and the drift check) use one Reader identity; apply
runs use one identity per blast radius. GitHub Actions has no Azure access at
all. Bootstrap is the only thing run as a human, from Cloud Shell, because new
tenants block device-code sign-in under security defaults.

## 3. Least-privilege apply identities

Governance is Owner at the `alz` management group (needed to assign roles to
policy managed identities). Platform workspaces are Contributor on their own
subscription. Landing-zone identities add RBAC Administrator with a condition
that blocks granting or removing Owner, User Access Administrator and RBAC
Administrator.

## 4. Policy in three layers

The HCP free tier allows one mandatory policy, so all OPA rules are bundled
into one file. Azure Policy carries the authoritative rules inside Azure; OPA
fails plans earlier with clearer messages; CI unit-tests the OPA rules.

## 5. Cost guardrails before resources

Budgets alert but don't stop spending, and cost data lags by hours, so prevention
comes first: blocked expensive types, a single region, Defender on Free, a capped
Log Analytics workspace. Each later phase lifts a block in a reviewed pull request.

## 6. Platform and prod need confirmation; dev applies automatically

The platform has no dev copy; a governance change affects every subscription.

*Update, December 2026:* dev needs confirmation too. Auto-apply had been
switched off by hand in HCP during Phase 2, and bootstrap was brought in line
rather than switching it back: every apply, dev included, now passes a human
"Confirm & apply". The only exception is the AKS safety net's destroy run,
which applies by itself on purpose (decision 21).

## 7. Azure landing zones via AVM, with a trimmed local library

`avm-ptn-alz` with the upstream library keeps the hierarchy and policy content
aligned with Microsoft's reference. The upstream root archetype alone is about
200 resources and assumes paid services, so a local library (`lib/`) defines
`*_lite` archetypes with only the content Phase 1 can use. Bootstrap owns the
`alz` group; the architecture marks it `exists` and builds everything below it.

## 8. Upstream policies start report-only

Upstream ALZ assignments are deployed with `enforcementMode: DoNotEnforce`:
they report compliance but block nothing. Each is switched to enforcing in its
own pull request once its compliance results have been reviewed. Our own
guardrails (location, costly types, resource-group tags) enforce from day one.

## 9. Tag enforcement on resource groups only

Azure Policy denies resource groups without `env`, `owner` and `phase`. Tags on
individual resources are checked by OPA for anything Terraform creates.
Enforcing tags on every resource in Azure Policy would block resources that
Azure services create on their own. Known side effect: Azure can no longer
auto-create `NetworkWatcherRG`, so Network Watcher is created explicitly (with
tags) in the connectivity workspace. AKS node resource groups need the same
attention in Phase 3.

## 10. Each subscription's baseline is applied by its own workspace

Budgets, activity-log export, Service Health alerts and Defender pins live in one
local module, called by the workspace that owns the subscription. Each
subscription gets its own action group, so no alert depends on another
subscription. Budgets email the alert address directly. The only
cross-subscription link is the activity-log export to the central workspace:
bootstrap grants the connectivity and landing-zone identities a custom role
with just `workspaces/read` and `workspaces/sharedKeys/action` on the
management subscription. Shared names and IDs come from
`modules/platform-conventions` rather than from another workspace's state.

## 11. Resource providers are registered at apply time

The plan identity is Reader and can't register providers, so registration is an
`azapi_resource_action` (POST `.../register`) that only runs during apply. The
azurerm provider has automatic registration switched off.

## 12. API-driven workspaces: GitHub Actions uploads, HCP no longer pulls

From 2026-11-21, HCP could no longer fetch any commit for this organization
(`SIC-001` on every run). The same repository and GitHub App worked in another
organization, so the fault was inside HCP; reinstalling the GitHub App didn't
help (reported on the HashiCorp forum). The workspaces became API-driven:
`hcp-runs` uploads the code with HashiCorp's `tfc-workflows-github` actions,
speculatively for pull requests and for real on merge. Identities, policy,
run triggers and confirmations are unchanged. Bootstrap keeps the GitHub App
link behind `vcs_driven`, so switching back is one variable.

Trade-off: GitHub Actions now holds an HCP token (owners team token; the free
tier has no narrower team). It is a repository and Dependabot secret, never
exposed to forks.

## 13. The landing zone moved into the `zimba` organization

Recreating `azure_moln` was refused (free-tier limit on organizations created
per user, deleted ones included), so the landing zone became a second project
in `zimba`, next to the Linode pilot. Before deleting `azure_moln`, every
workspace state was backed up and the Entra federated credentials were
removed, because the trust matches on the organization *name*, which becomes
free on deletion. Bootstrap then recreated the trust for `zimba`.

## 14. OPA guardrails enforced in GitHub Actions, not as an HCP policy set

The free tier allows one mandatory policy per organization and the pilot
already uses it. `hcp-runs` therefore downloads HCP's plan JSON and evaluates
`guardrails.rego` itself: on pull requests, and before every real run (a gated
speculative plan comes first). HCP run triggers are off for the same reason:
a triggered run would skip that gate, and `hcp-runs` already orders the runs.
Bootstrap keeps both features behind switches (`hcp_policy_set_enabled`,
`run_triggers_enabled`).

## 15. One HCP token shared by the pilot and azure-live

The free tier has only the owners team, with a single token (creating another
revokes the first). `azure-live` therefore reuses the pilot's owners token.
When rotating it, update the pilot repo's secret and `azure-live`'s
`TFE_TOKEN` Actions and Dependabot secrets together.

## 16. Hub and spoke without paid components

The hub holds only a shared subnet and room for a firewall or gateway later;
peering is hub-to-spoke only, so dev and prod can't reach each other. Subnets
are declared inline in the virtual network, so each subnet is created together
with its NSG: `Deny-Subnet-Without-Nsg` (report-only today) would otherwise
block the moment between creating a subnet and attaching its NSG once it's
enforced. The spoke workspaces create both peering links; bootstrap gives
their identities a "Hub Peering Operator" role on the connectivity
subscription (read networks, manage peerings, nothing else). Network Watcher
is created explicitly, with tags, in each subscription that has a network,
because the resource-group tag policy stops Azure from creating
`NetworkWatcherRG` on its own.

## 17. Budgets are in the billing currency (SEK)

`azurerm_consumption_budget_subscription` takes a bare number in the
account's billing currency, which is SEK here, not USD. The first budgets
(2/5/10) were meant as dollars and fired at about 1 kr of spend. They are now
20 kr for management, connectivity and sandbox, 50 kr for dev and 100 kr for
prod, roughly the intended USD amounts.

The first real charge was the Azure Copilot Observability Agent ("Azure
Monitor Observability Agent", billed in Azure Agent Credits since July 2026),
not log ingestion. A KQL query pasted into the Logs blade without switching
to KQL mode went to the agent's natural-language chat, which is billable.
Run queries in KQL mode (or with `az monitor log-analytics query`), don't use
the Observability Agent button or "Investigate" on alerts, and keep
autonomous agent operations off.

## 18. Enforcing the ALZ policies in waves

A compliance snapshot at the start of Phase 2 showed that none of the 18
report-only ALZ assignments flagged a single resource. Wave 1 therefore
enforces the 11 that don't depend on later design choices:

| Scope | Now enforced |
|---|---|
| alz | Deny-Classic-Resources, Deny-UnmanagedDisk, Audit-ResourceRGLocation, Audit-UnusedResources |
| identity | Deny-MgmtPorts-Internet, Deny-Public-IP, Deny-Subnet-Without-Nsg |
| landingzones | Deny-IP-forwarding, Deny-MgmtPorts-Internet, Deny-Subnet-Without-Nsg, Deny-Storage-http |
| sandbox | Enforce-ALZ-Sandbox |
| decommissioned | Enforce-ALZ-Decomm |

(The two Audit assignments only report; enforcing them changes nothing
visible but removes the "report-only" exception.)

The seven that stay report-only are the AKS, Key Vault and corp
public-endpoint guardrails. "Compliant" there only means no AKS cluster,
registry or vault exists yet, so they are decided together with the Phase 3
cluster design: enforcing Deny-Public-Endpoints, for example, means a private
cluster and private endpoints.

All the remaining non-compliance comes from Defender for Cloud's own
`SecurityCenterBuiltIn` (Microsoft cloud security benchmark) assignment on
each subscription, which is audit-only:

- **Paid features, accepted:** Defender plans (servers, storage, SQL,
  containers, App Service, Key Vault, APIs, CSPM, …) and DDoS Network
  Protection stay off for cost; see the Free pinning in the subscription
  baseline.
- **Custom RBAC roles, accepted:** the two flagged roles are this project's
  deliberately narrow "Log Analytics Workspace Linker" and "Hub Peering
  Operator".
- **Owner and external-account checks, accepted:** each subscription has two
  owners: the personal Microsoft account that owns this free-account tenant
  (it appears as an external `#EXT#` user, which trips the external-account
  rules) and the governance identity, Owner at `alz` so that it can grant
  roles to policy managed identities. The governance identity also holds
  Owner on each child management group, which Azure grants automatically to
  whoever creates a management group. A real organization would use member
  accounts with PIM; narrowing the governance identity is a later hardening
  step.
- **Fixed in the next pull request:** a Defender security contact per
  subscription (the alert address, plus owners, for high-severity alerts),
  and Network Watcher moved to `NetworkWatcherRG` / `NetworkWatcher_<region>`,
  the only place the benchmark rule looks. This replaces decision 16's
  placement in the network resource group; the reason for creating it
  explicitly (Require-RG-Tags) still holds.

## 19. Diagnostic settings by policy, audit logs only

Resource logs reach the central workspace through Azure Policy
(DeployIfNotExists), so no workspace has to write diagnostic settings by hand.
The ALZ library's `Deploy-Diag-LogsCat` uses the allLogs initiative (about 140
resource types, every category). Once AKS and storage exist that is gigabytes
a day, and the 0.15 GB/day cap would then stop ingestion, losing the logs
that matter. Instead `Deploy-Diag-Lite` (our initiative in `lib/`) uses
Microsoft's per-type built-in policies with the **audit** category group, for
only the types this project will have:

| Type | Logs | Table |
|---|---|---|
| Key Vault | AuditEvent | AZKVAuditLogs |
| Container Registry | login and repository events | ContainerRegistryLoginEvents, ContainerRegistryRepositoryEvents |
| Log Analytics workspace | query audit | LAQueryLogs |

- NSGs are left out: their logs record traffic decisions for VM NICs and stay
  empty here; NSG/VNet flow logs are a separate, paid feature.
- AKS is left out on purpose. In Phase 3 the cluster gets its own diagnostic
  setting in Terraform, with `kube-audit-admin` and `guard` only; `kube-audit`
  alone can be gigabytes a day.
- The activity log stays in Terraform (subscription baseline).
- Assigned once, at `alz`, in Default mode: it only adds settings and never
  blocks. The workspace ID is set in `platform/governance/main.tf` from
  `modules/platform-conventions`; the library JSON keeps a placeholder.
- `avm-ptn-alz` grants the assignment's managed identity exactly the roles
  the built-in policies declare. For these policies that is only Log
  Analytics Contributor (it includes `Microsoft.Insights/diagnosticSettings/*`
  and deployments), granted once at `alz`, which also covers the workspace in
  the management subscription.
- Existing resources need a remediation task:
  `scripts/remediate-diag-lite.sh`.
- Cost: the free ingestion allowance is 5 GB a month and the workspace cap
  holds ingestion to about 4.5 GB, so this stays at 0 kr.

## 20. Alerts and the compliance workbook, at no cost

Azure Monitor bills metric alerts per monitored series and log search alerts
per rule, by how often they run. Activity log alerts are free, so the
subscription baseline uses only those, each sending to the subscription's
action group:

| Alert | Fires on | Why |
|---|---|---|
| Service Health (Phase 1) | Azure incidents and maintenance in Sweden Central | Know when Azure, not our code, is the problem |
| Policy denial | `Microsoft.Authorization/policies/deny/action` | Shows the guardrails at work, whoever was blocked |
| Role assignment | Successful role assignment writes and deletes | Access changes are rare under GitOps; each should match a pull request |
| Network security change | NSGs, NSG rules, route tables, routes | Portal changes show up in minutes instead of at the next drift check |

Activity log alerts see subscription events only. Management-group changes,
such as policy assignments at `alz`, arrive only through pull requests and
HCP Terraform runs, which are their audit trail. Terraform applies also fire
the role and network alerts; an email without a matching run is the signal.

The **Landing zone compliance** workbook in the management subscription
(`platform/management/workbook.tf`, content in
`platform/management/workbooks/`) shows enforcement modes, non-compliance,
policy denials over 7 days and Deploy-Diag-Lite coverage. It queries Resource
Graph (free) and the `AzureActivity` table, whose ingestion is free. Its
Terraform name is a fixed UUIDv5, so it never changes between plans.

Lesson from the first apply: Azure rejects a subscription-scoped
`Administrative` activity log alert whose only filter besides the category is
a list (`resource_types`, sent as an anyOf condition). The network alert
therefore also sets the single `resource_provider = "Microsoft.Network"`.

## 21. Phase 3: a private AKS cluster through a governed exception

The guardrails block what Phase 3 needs: `Deny-Costly-Resources` (Azure
Policy, at `alz`) denies AKS clusters and public IPs, and OPA blocked both in
every plan. Rather than loosening the guardrails, Phase 3 goes through the
route an enterprise would use:

- **A time-limited exemption owned by governance**
  (`platform/governance/exemptions.tf`). Category Waiver, scoped to the dev
  subscription, and narrowed with resource selectors to exactly
  `managedClusters` and `publicIPAddresses`. Every other type in the deny list
  stays blocked in dev, and nothing changes elsewhere. It expires on
  2027-01-31; after that Azure keeps the record but no longer honours it.
- **OPA limits the shape and size** of what the exemption lets through
  (rule 6): private API server, Free tier, local accounts disabled, a 2-vCPU
  D-series node size from an allow-list, at most 2 nodes, no extra node pools.
  Public IPs pass only with the tag `purpose = aks-egress`, and neither type
  may be created through azapi, where these checks can't look inside.
- **The landing-zone identity can delegate only workload roles**
  (bootstrap, `local.delegable_roles`): Network Contributor, the AKS RBAC
  roles, AcrPull and Key Vault Secrets User. It can't hand itself or anyone
  else broader access.
- **The policies kept report-only in Phase 2 are now enforced** on `corp`
  (`Deny-Public-Endpoints`, `Deny-Public-IP-On-NIC`, `Deny-HybridNetworking`)
  and on `landingzones` (`Deny-Privileged-AKS`, `Deny-Priv-Esc-AKS`,
  `Enforce-AKS-HTTPS`, enforced inside the cluster by the Azure Policy
  add-on). Only the Key Vault guardrails remain report-only, until a vault
  exists.

### The cluster (`landingzones/dev/aks`, workspace `lz-dev-aks`)

- **Own workspace and state**, Confirm-only. Destroying it (HCP: Queue
  destroy plan) never touches the network or the baseline. It isn't in the
  nightly drift check, because "not deployed" is a normal state for it.
- **Private API server, no outside access path.** HCP Terraform runs on the
  internet, so the workspace uses only Azure Resource Manager (no kubernetes
  or helm provider). Workloads arrive through Flux, which runs in the cluster
  and pulls `apps/dev` from GitHub. People use `az aks command invoke`.
  Entra ID sign-in with Azure RBAC; local accounts disabled.
- **One Standard_D2ads_v5 node, ephemeral OS disk.** The cheapest suitable
  size in Sweden Central (1.13 kr/hour, December 2026; B-series isn't
  supported for system pools). The ephemeral disk avoids both the managed
  disk cost and `Deny-ManagedDisk-Public-Network-Access`. The DADSv5 family
  started with a quota of 0; it was raised to 4 vCPUs (one node plus one
  surge node during upgrades) with `az quota create`, which needed the
  `Microsoft.Quota` provider.
- **Egress through our own public IP** (tag `purpose = aks-egress`) on the
  AKS load balancer; a NAT gateway or a firewall would cost far more.
- **Azure CNI Overlay with Cilium.** Pods (192.168.0.0/16) and services
  (172.16.0.0/16) use no VNet addresses; network policies come free.
- **Logs:** `kube-audit-admin` and `guard` only; no Container Insights.

### Keeping the cost bounded

The `aks-reaper` workflow is the safety net: every 8 hours it queues an
auto-applied destroy run in `lz-dev-aks` if the workspace holds resources,
unless the repository variable `AKS_KEEP_UNTIL` is in the future or the last
apply is less than an hour old. A forgotten cluster therefore lives at most
about 9 hours (roughly 14 kr). It uses the same HCP token as the drift check,
and a failed destroy fails the workflow, which GitHub reports by email.
Runbook: `docs/runbooks/aks.md`.

### Lesson from the first cluster: the guardrail blocked the access path

The first `az aks command invoke` was refused by Gatekeeper: the helper pod
that command invoke starts in the AKS-managed namespace `aks-command` allows
privilege escalation, which `Deny-Priv-Esc-AKS` denies. The fix is a
parameter, not an exemption: the assignment's `excludedNamespaces` keeps the
policy's default exclusions and adds `aks-command`. Only people with the
`runcommand` permission on the cluster can start pods there, and every
command still shows in the activity log and in `kube-audit-admin`.

### Lesson: the first scheduled destroy failed

The first scheduled `aks-reaper` run found the cluster and queued the destroy,
but the destroy plan failed with 403: when azurerm refreshes an existing
cluster it also fetches the user kubeconfig (`listClusterUserCredential`),
which the Reader plan identity lacks. Every plan of an existing cluster had
the same problem; the PR plans before the cluster existed didn't. Two fixes:

- Bootstrap grants the plan identity the built-in "Azure Kubernetes Service
  Cluster User Role" on the landing-zone subscriptions. It adds only that
  action; with local accounts disabled the kubeconfig carries no secret, and
  Kubernetes access still needs an AKS RBAC role.
- The safety net queues its destroy with `refresh: false`: a destroy needs
  only the state, so a failing read can no longer stop it.

GitHub also skipped the first scheduled run (01:17) entirely; scheduled
workflows are best-effort, which is why the check runs every 8 hours rather
than once a day.


### Outcome and closing (22 December 2026)

Phase 3's goal was to prove that an enterprise landing zone can provision a
costly, locked-down resource through its normal workflow, not to run
workloads. Proven:

- The cluster was requested in a pull request, passed the OPA gate and an HCP
  plan, and was created only after a manual confirmation.
- It was possible only through a time-limited, narrow exemption owned by
  governance, and the dev identity could delegate only allow-listed roles.
- It satisfied the enforced guardrails: private API (Deny-Public-Endpoints),
  Free tier, ephemeral OS disk, no public IPs on NICs, and Azure Policy
  enforcing the pod-security policies inside the cluster.
- The safety net destroyed it unattended (`aks-reaper`, force run:
  12 resources, destroy applied in 10 minutes).

What the first deployment into the locked-down landing zone surfaced, each
fixed in code:

1. Resource providers not registered in dev (Compute, ContainerService,
   KubernetesConfiguration, ManagedIdentity, Quota).
2. VM family quota of 0 for DADSv5, raised to 4 vCPUs on request.
3. The Reader plan identity couldn't refresh an existing cluster
   (`listClusterUserCredential`): fixed with the Cluster User Role, and the
   safety net destroys without refresh.
4. `Deny-Priv-Esc-AKS` blocked `az aks command invoke`: fixed by excluding the
   AKS-managed `aks-command` namespace.
5. One 2-vCPU node can't hold the system pods plus Gatekeeper, Cilium and
   Flux, so interactive use needs two nodes or a larger one. Left as is:
   running workloads was out of scope.
6. GitHub skipped one scheduled safety-net run: scheduled workflows are
   best-effort, hence a check every 8 hours.

Closing: the exemption `aks-dev-phase3` was removed once the cluster was
gone, rather than left open until it expired. While it existed, anyone with
rights in dev could have created clusters and public IPs outside Terraform.
The cluster code stays in `landingzones/dev/aks`; repeating the test starts
with a governance pull request that adds the exemption back (see
`platform/governance/exemptions.tf`). Dev cost for the whole phase: about
27 kr.

## 22. Self-service requests through GitHub issue forms

People who don't work in Git request resources through an issue form; a
workflow turns the issue into a pull request that changes a data file under
`requests/dev/`, and the normal pipeline does the rest. The front door can
later be replaced (Backstage, a service catalog) without touching anything
behind it: the request file is the contract.

- **Data, not code.** A request is a small YAML file (name, team, purpose,
  budget, end date, who asked, issue number). The `lz-dev-requests`
  workspace reads every file with `for_each`, and the
  `request-resource-group` module decides what a request may create: a
  tagged resource group and a monthly budget. Its preconditions repeat the
  form's checks, because a file can also arrive in a hand-written pull
  request.
- **The repository is public, so the front door is guarded.** The workflow
  checks the issue author's relationship to the repository before reading
  any field and accepts only owners, members and collaborators; everyone
  else's issue is closed with a comment. Repository interaction limits are
  set to collaborators only as well (renewed every 6 months).
- **Issue text is data, never code.** A Python script reads the issue from the
  event file, checks each field against a fixed pattern or list, and writes
  the request as JSON-quoted values. No issue text is placed in a shell
  command or in the pull request's text.
- **A GitHub App opens the pull request**, because a pull request opened with
  the workflow's own token doesn't start the required checks. The App can
  write only branches, pull requests and issue comments in this repository;
  it has no Azure or HCP access.
- **Nothing merges or applies by itself.** A request becomes a resource group
  only after a merge and Confirm & apply, like every other change.
- **No access role yet.** Giving the team Contributor on its resource group
  would need Contributor on the dev identity's delegation allow-list, which
  can't be limited to these resource groups; that is a separate decision.
- **Every request ends.** The daily `request-expiry` workflow opens a removal
  pull request for each request past its end date, and reminds the requester
  on their issue 7 days before. It only proposes: the removal still needs a
  merge and Confirm & apply, and keeping a resource group longer is a
  one-line pull request that moves `expires_on` (at most 90 days ahead).
- **Removal keeps what teams added by hand.** The workspace's provider refuses
  to delete a resource group that still contains resources, so a removal
  fails visibly instead of deleting someone's work.
