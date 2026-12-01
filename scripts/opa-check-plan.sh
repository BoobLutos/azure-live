#!/usr/bin/env bash
# Mandatory guardrails gate: evaluates policies/opa/guardrails.rego against the
# JSON of an HCP Terraform plan. Exits 1 if any rule denies.
#
# Usage: opa-check-plan.sh <plan-id>     Env: TF_API_TOKEN
# Writes opa-violations.json (array of messages) for the PR comment.
set -euo pipefail

plan_id=$1
# json-output redirects to a pre-signed URL; curl drops the token on the redirect.
curl -sSfL -H "Authorization: Bearer ${TF_API_TOKEN}" \
  "https://app.terraform.io/api/v2/plans/${plan_id}/json-output" -o plan.json
jq '{plan: .}' plan.json > opa-input.json

opa eval --format json -d policies/opa/guardrails.rego -i opa-input.json 'data.alz.guardrails.deny' > opa-eval.json
jq '[.result[0].expressions[0].value[]?]' opa-eval.json > opa-violations.json

count="$(jq length opa-violations.json)"
if (( count > 0 )); then
  echo "::error::${count} guardrail violation(s):"
  jq -r '.[] | "::error::" + .' opa-violations.json
  exit 1
fi
echo "OPA guardrails: no violations ($(jq '.resource_changes | length' plan.json) resource changes checked)"
