#!/bin/bash
# Import (create/update) n8n workflows from wf-server/n8n/workflows/*.json
# onto prod, gated by deployment.f_n8n_diff so only workflows that changed
# since the last push are touched.
#
# Reads from the git-committed files, NOT a live source API - that is the
# actual portability fix task 270 exists for. The old version read straight
# from dev's live API, which meant "deployed" was whatever happened to be in
# dev's editor at that exact moment, not a reviewable, diffable artifact.
# Run export-n8n-workflows.sh and commit before running this - if dev has
# changed since the last export, this script has no way to know and will
# happily deploy the stale file. That is deliberate: git is the record, and
# staying current with dev is a separate, visible step, not something this
# script should paper over.
#
# Counterpart to export-n8n-workflows.sh.
#
# Usage: import-n8n-workflows.sh [--run-id N] [workflow-name]
#   --run-id N: join an existing holistic deployment run (started with
#   start_run.sh ... all) instead of creating and finishing a run of its own.
#   The caller owns the run lifecycle (start/finish); this script only logs
#   its deploy_n8n step into run N. Run N must be open and target prod.
#   With no argument: imports every workflow deployment.f_n8n_diff('prod')
#   marks needs_deploy=true.
#   With a workflow name: imports just that one, regardless of diff state -
#   for testing a single workflow before running the full batch.
#   --worker is internal, not for direct use - see the deployment_run_steps
#   note below.
#
# Requires: curl, jq, git
# Requires in .env: N8N_PROD_API_KEY, N8N_PROD_BASE_URL (target/prod)
#
# Task 285/287: the actual import work runs as one deploy_n8n step under
# scripts/deploy-lib/run_step.sh, which re-invokes this same script with
# --worker to do it. That is what creates deployment.deployment_runs +
# deployment_run_steps rows - previously this script wrote only to
# deployment.deployments directly and n8n had zero run rows despite
# deploy_steps step 8 claiming coverage.

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(dirname "$SCRIPT_DIR")"
WORKFLOWS_DIR="$REPO_DIR/n8n/workflows"
SELF="$SCRIPT_DIR/import-n8n-workflows.sh"

if [ -f "$REPO_DIR/.env" ]; then
  export $(grep -v '^#' "$REPO_DIR/.env" | grep -E '^N8N_(PROD_API_KEY|PROD_BASE_URL|WEBHOOK_SECRET)=' | xargs)
fi

TGT_URL="${N8N_PROD_BASE_URL:?N8N_PROD_BASE_URL not set in .env}"
TGT_KEY="${N8N_PROD_API_KEY:?N8N_PROD_API_KEY not set in .env}"

# Dev's credential name -> prod's credential id/name. Static by design (see
# deployment.f_n8n_diff's header comment) - update this pair if prod's
# credential is ever recreated with a new id.
#
# FIXED 2026-09-30 (task 441 fallout): this was still "postgres-cred", the
# name from before the wf-v2-dev migration (task 427-430) renamed the dev
# credential to "Postgres Dev2". The jq match on .credentials.postgres.name
# had therefore been silently failing for EVERY node on EVERY workflow
# imported since that rename - any node using a Postgres credential got
# dev's raw credential id pushed to prod verbatim instead of being remapped.
# Login's L01 (pre-existing, previously fine via an earlier manual UI fix)
# and L02 (new, added this session for last_login) both got clobbered back
# to dev's id the moment this script next touched login.json, breaking
# login on prod entirely (n8n error: "Credential with ID ... does not exist
# for type postgres") until caught live. Audit every OTHER prod workflow
# for the same silent corruption - this bug affected all of them equally,
# it just only surfaces the moment a workflow with a postgres node is
# next re-imported.
SRC_CRED_NAME="Postgres Dev2"
TGT_CRED_ID="cqQBJ3dwZJrFkefC"
TGT_CRED_NAME="Postgres Prod"

# Fourth remap, added 2026-09-01: task 334's headerAuth credential on webhook
# trigger nodes, discovered missing here when this script hadn't been run
# since that task landed. Both dev and prod name it identically
# ("wf-webhook-secret") so only the id needs remapping. id looked up via
# GET /api/v1/credentials on prod - metadata only, never the secret value.
SRC_HEADERAUTH_CRED_NAME="wf-webhook-secret"
TGT_HEADERAUTH_CRED_ID="teZn2ZQi9tFaJlyI"
TGT_HEADERAUTH_CRED_NAME="wf-webhook-secret"

# Fifth remap, added 2026-10-25 (task 660): the SMTP credential on send-email. Dev's id is not portable, so the
# target id is looked up by type+name from prod's credential list (GET /api/v1/credentials, metadata only, never
# the secret) at import time instead of being hardcoded. If a workflow uses an SMTP credential and prod has none by
# that name, that workflow FAILS with a clear message (below) rather than being pushed with dev's id verbatim,
# which is how the other remaps broke before. Create it on prod first: n8n editor, Credentials, SMTP, same name.
SRC_SMTP_CRED_NAME="Gmail SMTP (personal)"
TGT_SMTP_CRED_NAME="Gmail SMTP (personal)"
TGT_CREDS=$(curl -s -H "X-N8N-API-KEY: $TGT_KEY" "$TGT_URL/api/v1/credentials?limit=250")
if ! echo "$TGT_CREDS" | jq -e '.data | type == "array"' >/dev/null 2>&1; then
  echo "[import] FAIL: could not read the credential list from $TGT_URL - nothing imported" >&2
  exit 1
fi
TGT_SMTP_CRED_ID=$(echo "$TGT_CREDS" \
  | jq -r --arg n "$TGT_SMTP_CRED_NAME" '.data[] | select(.type == "smtp" and .name == $n) | .id' | head -1)

# Slack (task 1137): the failure alert on server-query. n8n refuses to publish a workflow that names a credential the
# target does not have, so Release 75 saved the new version while the old code stayed live. With a Slack credential
# of the same name on the target its id is used; without one the Slack nodes are switched off there, since the alert
# is best effort. f_n8n_diff leaves "disabled" on Slack nodes out of its comparison for the same reason.
SRC_SLACK_CRED_NAME="Slack account"
TGT_SLACK_CRED_ID=$(echo "$TGT_CREDS" \
  | jq -r --arg n "$SRC_SLACK_CRED_NAME" '.data[] | select(.type == "slackOAuth2Api" and .name == $n) | .id' | head -1)

JOIN_RUN_ID=""
if [ "$1" = "--run-id" ]; then
  JOIN_RUN_ID="${2:?--run-id needs a value}"
  shift 2
fi

WORKER_MODE=0
if [ "$1" = "--worker" ]; then
  WORKER_MODE=1
  NEEDED="$2"
else
  ONLY_WF="$1"
  if [ -n "$ONLY_WF" ]; then
    NEEDED="$ONLY_WF"
    echo "[import] Single-workflow mode: $ONLY_WF"
  else
    echo "[import] Checking deployment.f_n8n_diff('prod') for workflows needing deploy..."
    DIFF_PAYLOAD=$(jq -n --arg q "SELECT workflow_name FROM deployment.f_n8n_diff('prod') WHERE needs_deploy = true" \
      '{query: $q, params: {}, source: "direct"}')
    NEEDED=$(curl -s -X POST https://n8n.whatsfresh.app/webhook/server-query \
      -H "Content-Type: application/json" -H "X-Webhook-Secret: ${N8N_WEBHOOK_SECRET:-}" -d "$DIFF_PAYLOAD" | jq -r '.[].workflow_name // empty')

    if [ -z "$NEEDED" ]; then
      echo "[import] Nothing to do - prod already in sync."
      # A joined run still needs its deploy_n8n step recorded, or the monitor
      # shows it pending forever.
      if [ -n "$JOIN_RUN_ID" ]; then
        "$SCRIPT_DIR/deploy-lib/check_run.sh" "$JOIN_RUN_ID" prod
        "$SCRIPT_DIR/deploy-lib/run_step.sh" "$JOIN_RUN_ID" deploy_n8n -- echo "[import] Nothing to do - prod already in sync"
      fi
      exit 0
    fi
    echo "[import] Workflows needing deploy:"
    echo "$NEEDED" | sed 's/^/  - /'
  fi

  # Diff resolved (or single-workflow mode chosen) - hand off to a worker
  # invocation of this same script wrapped in run_step.sh, so the actual
  # import work is logged as one deploy_n8n step rather than running
  # untracked. NEEDED is passed through explicitly rather than letting the
  # worker recompute the diff, so both invocations act on the same list.
  if [ -n "$JOIN_RUN_ID" ]; then
    "$SCRIPT_DIR/deploy-lib/check_run.sh" "$JOIN_RUN_ID" prod
    RUN_ID="$JOIN_RUN_ID"
    echo "[import] joining deployment_run $RUN_ID"
  else
    RELEASE_PAYLOAD=$(jq -n --arg q "SELECT id FROM deployment.releases WHERE status='pending'" \
      '{query: $q, params: {}, source: "direct"}')
    RELEASE_ID=$(curl -s -X POST https://n8n.whatsfresh.app/webhook/server-query \
      -H "Content-Type: application/json" -H "X-Webhook-Secret: ${N8N_WEBHOOK_SECRET:-}" -d "$RELEASE_PAYLOAD" | jq -r '.[0].id // empty')
    if [ -z "$RELEASE_ID" ]; then
      echo "[import] No pending release found - create one in deployment.releases before deploying" >&2
      exit 1
    fi

    GIT_SHA=$(git -C "$REPO_DIR" rev-parse HEAD)
    RUN_ID=$("$SCRIPT_DIR/deploy-lib/start_run.sh" n8n prod "$RELEASE_ID" "$GIT_SHA" import-n8n-workflows.sh)
    echo "[import] deployment_run $RUN_ID started"
  fi

  set +e
  "$SCRIPT_DIR/deploy-lib/run_step.sh" "$RUN_ID" deploy_n8n -- "$SELF" --worker "$NEEDED"
  STEP_EXIT=$?
  set -e

  # A joined run is finished by whoever started it (more legs may follow).
  if [ "$STEP_EXIT" -eq 0 ]; then
    [ -z "$JOIN_RUN_ID" ] && "$SCRIPT_DIR/deploy-lib/finish_run.sh" "$RUN_ID"
  else
    echo "[import] deployment_run $RUN_ID failed - see deployment.deployment_run_steps"
  fi
  exit "$STEP_EXIT"
fi

IMPORTED=0
FAILED=0

# One workflow name per line: names can hold spaces ("stripe-events (billing POC, dev only)" was split
# into five names and failed Release 50, task 1009). Read from fd 3 so nothing in the loop body that
# reads stdin (curl, jq) can consume the list.
while IFS= read -r WF_NAME <&3; do
  [ -z "$WF_NAME" ] && continue
  WF_FILE="$WORKFLOWS_DIR/${WF_NAME}.json"
  if [ ! -f "$WF_FILE" ]; then
    echo "[import] FAIL: $WF_NAME - no $WF_FILE. Run export-n8n-workflows.sh and commit first."
    FAILED=$((FAILED+1)); continue
  fi
  SRC_WF=$(cat "$WF_FILE")

  if echo "$SRC_WF" | jq -e '[.nodes[].credentials.smtp // empty] | length > 0' >/dev/null && [ -z "$TGT_SMTP_CRED_ID" ]; then
    echo "[import] FAIL: $WF_NAME uses the SMTP credential '$SRC_SMTP_CRED_NAME' but prod has no SMTP credential named '$TGT_SMTP_CRED_NAME'. Create it on prod's n8n first."
    FAILED=$((FAILED+1)); continue
  fi

  if [ -z "$TGT_SLACK_CRED_ID" ] && echo "$SRC_WF" | jq -e --arg n "$SRC_SLACK_CRED_NAME" 'any(.nodes[]; .credentials.slackOAuth2Api.name == $n)' >/dev/null; then
    echo "[import] NOTE: $WF_NAME - Slack nodes switched off, the target has no '$SRC_SLACK_CRED_NAME' credential."
  fi

  # API rejects id/createdAt/etc on create - only name/nodes/connections/settings.
  # settings is also rejected if it carries fields only valid on read (binaryMode,
  # availableInMCP, etc - discovered by a real 400 on first test), so it is
  # reduced to just executionOrder here rather than passed through verbatim.
  # saveDataSuccessExecution "none" is carried too: login has it so typed passwords are not kept in saved runs (task 1199).
  # Three remaps needed, all found the hard way:
  # - the postgres credential, from dev's name to target's id+name (credential ids
  #   are never portable across n8n instances)
  # - any httpRequest node whose URL is hardcoded to dev's n8n base URL - found
  #   because it silently made a "prod" login write session context into DEV's
  #   database instead. As of task 259 this remap is a NO-OP (login's L03-setvals
  #   is gone), kept deliberately as a guard against it being reintroduced.
  # - any Code node whose jsCode has the dev base URL baked into a string literal
  #   (e.g. styled-html's L03-html calling server-query directly for the
  #   {{{template:field}}} dropdown-enrichment pattern). Found 2026-08-21: this
  #   is NOT caught by f_n8n_diff, because dev's own copy is correctly
  #   self-referencing, so dev-hash == prod-hash even though prod's copy is
  #   silently calling DEV's database for every dropdown render. The httpRequest
  #   remap above only touches .parameters.url, never node source code - Code
  #   nodes need their own pass. Literal split/join, not jq gsub (regex), since
  #   "." in the URL would otherwise match any character.
  CREATE_PAYLOAD=$(echo "$SRC_WF" | jq \
    --arg tid "$TGT_CRED_ID" --arg tname "$TGT_CRED_NAME" --arg sname "$SRC_CRED_NAME" \
    --arg htid "$TGT_HEADERAUTH_CRED_ID" --arg htname "$TGT_HEADERAUTH_CRED_NAME" --arg hsname "$SRC_HEADERAUTH_CRED_NAME" \
    --arg smid "$TGT_SMTP_CRED_ID" --arg smname "$TGT_SMTP_CRED_NAME" --arg smsname "$SRC_SMTP_CRED_NAME" \
    --arg slid "$TGT_SLACK_CRED_ID" --arg slname "$SRC_SLACK_CRED_NAME" \
    --arg src_base "https://n8n.whatsfresh.app" --arg tgt_base "$TGT_URL" '
    {name, nodes: [.nodes[] |
        (if .credentials.postgres.name == $sname
           then .credentials.postgres = {id: $tid, name: $tname}
           else . end) |
        (if .credentials.httpHeaderAuth.name == $hsname
           then .credentials.httpHeaderAuth = {id: $htid, name: $htname}
           else . end) |
        (if .credentials.smtp.name == $smsname
           then .credentials.smtp = {id: $smid, name: $smname}
           else . end) |
        (if .credentials.slackOAuth2Api.name == $slname
           then (if $slid != "" then .credentials.slackOAuth2Api.id = $slid
                 else .disabled = true | del(.credentials) end)
           else . end) |
        (if .parameters.url != null and (.parameters.url | startswith($src_base))
           then .parameters.url = ($tgt_base + (.parameters.url | ltrimstr($src_base)))
           else . end) |
        (if .parameters.jsCode != null and (.parameters.jsCode | contains($src_base))
           then .parameters.jsCode = (.parameters.jsCode | split($src_base) | join($tgt_base))
           else . end)],
     connections, settings: ({executionOrder: (.settings.executionOrder // "v1")}
       + (if .settings.saveDataSuccessExecution == "none" then {saveDataSuccessExecution: "none"} else {} end))}
  ')

  # Idempotent re-run: update if it already exists on target instead of erroring on create.
  # n8n's ?name= API filter is fuzzy/substring, not exact (confirmed the hard way -
  # "dml" matched "dml-batch-map") - fetch the list and filter for an exact match instead.
  TGT_LOOKUP=$(curl -s -H "X-N8N-API-KEY: $TGT_KEY" "$TGT_URL/api/v1/workflows?limit=250")
  TGT_ID=$(echo "$TGT_LOOKUP" | jq -r --arg n "$WF_NAME" '.data[] | select(.name == $n) | .id' | head -1)

  if [ -n "$TGT_ID" ]; then
    RESULT=$(curl -s -X PUT -H "X-N8N-API-KEY: $TGT_KEY" -H "Content-Type: application/json" \
      "$TGT_URL/api/v1/workflows/$TGT_ID" --data "$CREATE_PAYLOAD")
    ACTION="updated"
  else
    RESULT=$(curl -s -X POST -H "X-N8N-API-KEY: $TGT_KEY" -H "Content-Type: application/json" \
      "$TGT_URL/api/v1/workflows" --data "$CREATE_PAYLOAD")
    TGT_ID=$(echo "$RESULT" | jq -r '.id // empty')
    ACTION="created"
  fi

  if [ -z "$TGT_ID" ] || [ "$TGT_ID" = "null" ]; then
    echo "[import] FAIL: $WF_NAME - $(echo "$RESULT" | jq -c '.message // .' 2>/dev/null || echo "$RESULT")"
    FAILED=$((FAILED+1)); continue
  fi

  SRC_ACTIVE=$(echo "$SRC_WF" | jq -r '.active')
  if [ "$SRC_ACTIVE" = "true" ]; then
    PUBLISH=$(curl -s -X POST -H "X-N8N-API-KEY: $TGT_KEY" "$TGT_URL/api/v1/workflows/$TGT_ID/activate")

    # Verify the publish actually took: n8n can save the new version and refuse to publish it, which leaves the
    # OLD code live. That is a failed deploy, not a warning (Release 75, task 1137).
    VERIFY=$(curl -s -H "X-N8N-API-KEY: $TGT_KEY" "$TGT_URL/api/v1/workflows/$TGT_ID")
    if ! echo "$VERIFY" | jq -e '.active == true and .versionId != null and .versionId == .activeVersionId' >/dev/null 2>&1; then
      echo "[import] FAIL: $WF_NAME was saved but NOT published - the target still runs what it ran before. n8n said: $(echo "$PUBLISH" | jq -r '.message // "(no message)"' 2>/dev/null || echo "$PUBLISH")"
      FAILED=$((FAILED+1)); continue
    fi
  fi

  echo "[import] $ACTION: $WF_NAME -> $TGT_ID (active=$SRC_ACTIVE)"
  IMPORTED=$((IMPORTED+1))
done 3<<< "$NEEDED"

echo ""
echo "[import] Done. Imported: $IMPORTED, Failed: $FAILED"

# Worker mode only reaches here - the outer (non-worker) branch above always
# exits before this point. Exit status is what run_step.sh reads to decide
# success vs error for this deploy_n8n step; deployment.deployments and
# deployment_runs are already recorded by start_run.sh in the outer branch,
# nothing left to write here.
if [ "$FAILED" -gt 0 ]; then
  exit 1
fi
