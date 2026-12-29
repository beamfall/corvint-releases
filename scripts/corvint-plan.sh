#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

API_URL="${CORVINT_API_URL:-https://api.corvint.com}"
API_URL="${API_URL%/}"
REPO="${GITHUB_REPOSITORY:-}"
HEAD_SHA="${CORVINT_HEAD_SHA:-${GITHUB_SHA:-}}"
BASE_SHA="${CORVINT_BASE_SHA:-}"

if [[ -z "$BASE_SHA" ]]; then
  if git rev-parse --verify HEAD^ >/dev/null 2>&1; then
    BASE_SHA="$(git rev-parse HEAD^)"
  else
    BASE_SHA="$HEAD_SHA"
  fi
fi

if [[ -z "$REPO" || -z "$HEAD_SHA" ]]; then
  echo "corvint-action: GITHUB_REPOSITORY and head SHA are required" >&2
  exit 1
fi

OIDC_TOKEN="${CORVINT_OIDC_TOKEN:-}"
if [[ -z "$OIDC_TOKEN" ]]; then
  if [[ -z "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" || -z "${ACTIONS_ID_TOKEN_REQUEST_TOKEN:-}" ]]; then
    echo "corvint-action: GitHub Actions OIDC not enabled (grant permissions: id-token: write)" >&2
    exit 1
  fi
  OIDC_URL="${ACTIONS_ID_TOKEN_REQUEST_URL}&audience=$(python3 -c 'import urllib.parse, sys; print(urllib.parse.quote(sys.argv[1], safe=""))' "$API_URL")"
  OIDC_TOKEN="$(curl -fsSL -H "Authorization: Bearer ${ACTIONS_ID_TOKEN_REQUEST_TOKEN}" "$OIDC_URL" | python3 -c 'import json, sys; print(json.load(sys.stdin)["value"])')"
fi

PAYLOAD="$(python3 -c 'import json, sys; print(json.dumps({"repository": sys.argv[1], "base_sha": sys.argv[2], "head_sha": sys.argv[3]}))' "$REPO" "$BASE_SHA" "$HEAD_SHA")"
RESP_FILE="$(mktemp)"
trap 'rm -f "$RESP_FILE"' EXIT

HTTP_CODE="$(curl -sS -o "$RESP_FILE" -w '%{http_code}' \
  -H "Authorization: Bearer ${OIDC_TOKEN}" \
  -H "Content-Type: application/json" \
  -d "$PAYLOAD" \
  "${API_URL}/v1/plan")"

if [[ "$HTTP_CODE" -lt 200 || "$HTTP_CODE" -ge 300 ]]; then
  echo "corvint-action: /v1/plan returned HTTP ${HTTP_CODE}: $(cat "$RESP_FILE")" >&2
  exit 1
fi

eval "$(python3 - "$RESP_FILE" <<'PY'
import json, shlex, sys
with open(sys.argv[1], "r", encoding="utf-8") as f:
    doc = json.load(f)
selected = doc.get("selectedUnits") or []
unknown = doc.get("unknownFrontier") or []
cmds = doc.get("commands") or []
digest = doc.get("planDigest") or ""
print(f"PLAN_DIGEST={shlex.quote(str(digest))}")
print(f"SELECTED_COUNT={shlex.quote(str(len(selected)))}")
print(f"UNKNOWN_COUNT={shlex.quote(str(len(unknown)))}")
print(f"COMMANDS_JSON={shlex.quote(json.dumps(cmds))}")
PY
)"

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    echo "plan_digest=${PLAN_DIGEST}"
    echo "selected_count=${SELECTED_COUNT}"
    echo "unknown_count=${UNKNOWN_COUNT}"
    echo "commands_json=${COMMANDS_JSON}"
  } >> "$GITHUB_OUTPUT"
fi

if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  {
    echo "### Corvint Zero-Binary Test Plan"
    echo "- **Selected units**: ${SELECTED_COUNT}"
    echo "- **Unknown frontier**: ${UNKNOWN_COUNT}"
    echo "- **Plan digest**: \`${PLAN_DIGEST}\`"
  } >> "$GITHUB_STEP_SUMMARY"
fi

if [[ "${CORVINT_RUN_SELECTED:-false}" == "true" ]]; then
  python3 - "$COMMANDS_JSON" <<'PY' | while IFS= read -r cmd; do
import json, sys
for c in json.loads(sys.argv[1]):
    print(c)
PY
    echo "corvint-action: running: $cmd"
    bash -c "$cmd"
  done
fi

CERTIFIED="false"
if [[ -n "${CORVINT_READ_LOG_FILE:-}" && -f "${CORVINT_READ_LOG_FILE}" ]]; then
  CERT_PAYLOAD="$(python3 - "$REPO" "$BASE_SHA" "$HEAD_SHA" "$CORVINT_READ_LOG_FILE" <<'PY'
import json, sys
with open(sys.argv[4], "r", encoding="utf-8") as f:
    reads = [line.strip() for line in f if line.strip()]
print(json.dumps({"repository": sys.argv[1], "base_sha": sys.argv[2], "head_sha": sys.argv[3], "observed_reads": reads}))
PY
)"
  CERT_RESP="$(curl -fsSL -H "Authorization: Bearer ${OIDC_TOKEN}" -H "Content-Type: application/json" -d "$CERT_PAYLOAD" "${API_URL}/v1/certify")"
  CERTIFIED="$(python3 -c 'import json, sys; print("true" if json.loads(sys.argv[1]).get("certified") else "false")' "$CERT_RESP")"
fi

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  echo "certified=${CERTIFIED}" >> "$GITHUB_OUTPUT"
fi
