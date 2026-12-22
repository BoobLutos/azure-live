# Runbook: the dev AKS cluster (Phase 3)

The cluster lives in the HCP workspace `lz-dev-aks` (code:
`landingzones/dev/aks`). It costs about 1.5 kr/hour while it exists and
nothing once destroyed. Design: `docs/decisions.md`, decision 21.

## Create

0. The governance exemption must exist first: add `aks-dev-phase3` back in
   `platform/governance/exemptions.tf` (pull request, new expiry date). Without
   it, Azure Policy denies the cluster and its public IP.
1. In HCP, open `lz-dev-aks` and start a new run (**New run → Plan and
   apply**), or merge a change under `landingzones/dev/aks/`.
2. Check the plan, then **Confirm & apply**. The cluster takes 10–15 minutes,
   Flux and the sample app a few minutes more.
3. Optional: keep it past the next safety-net check (see Keep).

## Use

Everything goes through Azure; there is no network path to the private API.
Select the dev subscription first: a new Cloud Shell session may start in
another one, and then the resource group "isn't found".

```bash
az account set --subscription ec46c762-c980-4b77-b830-3262d9f2bde2
RG=rg-dev-aks-swc; AKS=aks-dev-swc
az aks command invoke -g $RG -n $AKS --command "kubectl get nodes,pods -A"
az aks command invoke -g $RG -n $AKS --command "kubectl get gitrepositories,kustomizations -A"
```

If `command invoke` answers "Operation returned an invalid status 'OK'" (an
Azure CLI bug), send and fetch separately:

```bash
az aks command invoke -g $RG -n $AKS --no-wait --command "kubectl get pods -A"
az aks command result -g $RG -n $AKS --command-id <id from the first command>
```

Deploy by merging changes to `apps/dev/`; Flux applies them within 5 minutes.

## Keep

The `aks-reaper` workflow checks every 8 hours (00:17, 08:17 and 16:17 UTC)
and destroys the cluster if it was applied more than an hour ago. To keep it
longer, set a UTC time:

```bash
gh variable set AKS_KEEP_UNTIL --body "2026-12-20T18:00:00Z"
gh variable delete AKS_KEEP_UNTIL     # when you're done
```

## Pause

`az aks stop -g $RG -n $AKS` stops the node (the main cost); the load
balancer and IP still cost a few kronor a day. `az aks start` resumes it.
Terraform doesn't track the power state, so this isn't drift. The safety net
still destroys a stopped cluster.

## Destroy

Any of these:

- Wait for the next safety-net check.
- `gh workflow run aks-reaper.yml -f force=true` (ignores AKS_KEEP_UNTIL).
- HCP: `lz-dev-aks` → Settings → Destruction and Deletion → Queue destroy
  plan, then confirm.

Check: `az group list --query "[?starts_with(name,'rg-dev-aks')].name" -o tsv`
returns nothing afterwards (the node resource group goes with the cluster).

Afterwards, remove the exemption again in a pull request.

## Known limits

One D2ads_v5 node can't hold the system pods plus Gatekeeper, Cilium and Flux,
so `command invoke` and podinfo may stay Pending ("Insufficient cpu"). For
interactive use, set `node_count = 2` (OPA allows up to 2; the quota of 4 vCPUs
fits, but an upgrade's surge node would need 6).

## What does not stop the cluster

The 50 kr dev budget only sends emails. The governance exemption's expiry
(2027-01-31) blocks new changes but doesn't remove an existing cluster.
