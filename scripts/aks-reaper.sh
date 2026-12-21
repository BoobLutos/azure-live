#!/usr/bin/env bash
# Safety net for the Phase 3 AKS cluster: if lz-dev-aks has resources, queue
# an auto-applied destroy run in HCP Terraform and wait for it. Run by
# .github/workflows/aks-reaper.yml every 8 hours.
#
# Skips when:
#   - the workspace holds no resources (cluster already destroyed),
#   - KEEP_UNTIL (repository variable AKS_KEEP_UNTIL, UTC, e.g.
#     2026-12-20T18:00:00Z) is in the future,
#   - the last apply is younger than MIN_AGE_MINUTES (a cluster being tested
#     right now gets at least that long),
#   - a run is in progress or the workspace is locked.
#
# Env: TFE_TOKEN, HCP_ORG, WORKSPACE (default lz-dev-aks), KEEP_UNTIL,
#      MIN_AGE_MINUTES (default 60), FORCE (true: ignore keep and age),
#      SUMMARY (file for the markdown summary).
set -euo pipefail

: "${TFE_TOKEN:?TFE_TOKEN is required}"
: "${HCP_ORG:?HCP_ORG is required}"
WORKSPACE="${WORKSPACE:-lz-dev-aks}"
KEEP_UNTIL="${KEEP_UNTIL:-}"
MIN_AGE_MINUTES="${MIN_AGE_MINUTES:-60}"
FORCE="${FORCE:-false}"
SUMMARY="${SUMMARY:-/dev/stdout}"
TIMEOUT_SECONDS="${TIMEOUT_SECONDS:-2700}"
API="https://app.terraform.io/api/v2"

api() { # method path [body]
  local method=$1 path=$2 body=${3:-}
  curl -sS --fail-with-body -X "$method" \
    -H "Authorization: Bearer ${TFE_TOKEN}" \
    -H "Content-Type: application/vnd.api+json" \
    ${body:+--data "$body"} \
    "${API}${path}"
}

report() { echo "$*"; echo "$*" >> "$SUMMARY"; }

now=$(date -u +%s)
ws_json="$(api GET "/organizations/${HCP_ORG}/workspaces/${WORKSPACE}")"
ws_id="$(jq -r .data.id <<< "$ws_json")"
resources="$(jq -r '.data.attributes["resource-count"] // 0' <<< "$ws_json")"
locked="$(jq -r '.data.attributes.locked' <<< "$ws_json")"
current_run="$(jq -r '.data.relationships["current-run"].data.id // empty' <<< "$ws_json")"
ws_url="https://app.terraform.io/app/${HCP_ORG}/workspaces/${WORKSPACE}"

report "### AKS safety net: ${WORKSPACE}"
report ""

if (( resources == 0 )); then
  report "No resources in the workspace: nothing to destroy."
  exit 0
fi
report "Resources in state: ${resources}."

if [[ "$FORCE" != "true" && -n "$KEEP_UNTIL" ]]; then
  keep=$(date -u -d "$KEEP_UNTIL" +%s 2>/dev/null || echo 0)
  if (( keep > now )); then
    report "Kept: AKS_KEEP_UNTIL is ${KEEP_UNTIL}. Delete or move the variable to let the next check destroy it."
    exit 0
  fi
fi

if [[ "$locked" == "true" ]]; then
  report "Workspace is locked (a run or a person holds it): skipped; the next check retries."
  exit 0
fi

if [[ -n "$current_run" ]]; then
  status="$(api GET "/runs/${current_run}" | jq -r .data.attributes.status)"
  case " applied planned_and_finished errored discarded canceled force_canceled policy_soft_failed " in
    *" ${status} "*) ;;
    *) report "A run is in progress (${current_run}: ${status}): skipped; the next check retries."; exit 0 ;;
  esac
fi

if [[ "$FORCE" != "true" ]]; then
  created="$(api GET "/workspaces/${ws_id}/current-state-version" | jq -r '.data.attributes["created-at"]')"
  age_min=$(( (now - $(date -u -d "$created" +%s)) / 60 ))
  if (( age_min < MIN_AGE_MINUTES )); then
    report "Last apply was ${age_min} minutes ago (under ${MIN_AGE_MINUTES}): skipped; the next check destroys it unless AKS_KEEP_UNTIL is set."
    exit 0
  fi
  report "Last apply was ${age_min} minutes ago."
fi

# refresh: false - a destroy needs only the state, not a fresh read of every
# resource. That keeps the safety net working even when reading something
# fails (the first scheduled destroy failed on a 403 while refreshing the
# cluster). Decision 21.
body="$(jq -n --arg ws "$ws_id" '{
  data: {
    type: "runs",
    attributes: {
      "is-destroy": true,
      "auto-apply": true,
      refresh: false,
      message: "AKS safety net: scheduled destroy (GitHub Actions aks-reaper)"
    },
    relationships: { workspace: { data: { type: "workspaces", id: $ws } } }
  }
}')"
run_id="$(api POST "/runs" "$body" | jq -r .data.id)"
report "Queued destroy run [${run_id}](${ws_url}/runs/${run_id})."

status="pending"
waited=0
until [[ " applied planned_and_finished errored discarded canceled force_canceled " == *" ${status} "* ]]; do
  if (( waited >= TIMEOUT_SECONDS )); then status="timeout"; break; fi
  sleep 30
  waited=$(( waited + 30 ))
  status="$(api GET "/runs/${run_id}" | jq -r .data.attributes.status)"
done

report "Destroy run finished: **${status}** after $(( waited / 60 )) minutes."
[[ "$status" == "applied" || "$status" == "planned_and_finished" ]]
