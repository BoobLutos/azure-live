#!/usr/bin/env bash
# Start remediation for Deploy-Diag-Lite: DeployIfNotExists only acts when a
# resource is created or updated, so resources that existed before the
# assignment need a remediation task. One task per policy in the initiative.
#
# Run in Cloud Shell, as an account that can remediate at the alz management
# group (Owner there), at least 30 minutes after the assignment was created, so
# compliance has been evaluated. Safe to re-run: each run gets new task names.
#
#   scripts/remediate-diag-lite.sh            # start tasks
#   scripts/remediate-diag-lite.sh status     # show task state
set -euo pipefail

MG="alz"
ASSIGNMENT="/providers/Microsoft.Management/managementGroups/${MG}/providers/Microsoft.Authorization/policyAssignments/Deploy-Diag-Lite"
REFS=(Diag-KeyVault Diag-ContainerRegistry Diag-LogAnalytics)

# Filter on our task names: Azure returns assignment and reference IDs in
# lower case, so matching on them is case-sensitive and fragile.
if [[ "${1:-}" == "status" ]]; then
  az policy remediation list --management-group "$MG" \
    --query "[?starts_with(name, 'diaglite-')].{name:name, ref:policyDefinitionReferenceId, state:provisioningState, ok:deploymentStatus.successfulDeployments, failed:deploymentStatus.failedDeployments}" \
    -o table
  exit 0
fi

stamp="$(date -u +%Y%m%d%H%M)"
for ref in "${REFS[@]}"; do
  name="diaglite-${ref,,}-${stamp}"
  echo "== ${ref}: ${name}"
  # Management-group scope only supports the ExistingNonCompliant discovery
  # mode (the default), which uses the latest compliance results.
  az policy remediation create --management-group "$MG" --name "$name" \
    --policy-assignment "$ASSIGNMENT" --definition-reference-id "$ref" \
    --query "{state:provisioningState}" -o tsv
done

echo
echo "Check progress with: $0 status"
