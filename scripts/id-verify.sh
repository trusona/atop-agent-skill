#!/usr/bin/env bash
# id-verify.sh — initiate a Driver License (DMV/MNO) ID verification.
#
# Usage:
#   scripts/id-verify.sh <request.json>
#   scripts/id-verify.sh examples/id-verification-request.json
#
# POSTs an IdVerificationRequest to /api/v1/id_verifications and prints the new
# verification id. The request MUST include a unique transactionId (UUID) and a
# verifiers object ({dmv}, {mno}, or both). See examples/id-verification-request.json.
#
# Env: ATOP_TOKEN (required), ATOP_BASE_URL (optional).

set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/_lib.sh
source "${DIR}/_lib.sh"

usage() { atop_usage "${BASH_SOURCE[0]}"; }

[[ "${1:-}" == "-h" || "${1:-}" == "--help" ]] && { usage; exit 0; }
[[ $# -eq 1 ]] || { usage; exit 1; }
[[ -f "$1" ]] || atop_die "Request file not found: $1"

atop_require_env
jq empty "$1" 2>/dev/null || atop_die "Not valid JSON: $1"

# transactionId must be a unique UUID per request. Auto-fill it when missing or
# still set to the example placeholder, so re-runs don't collide. A user-set
# value that isn't a UUID is a mistake — fail loudly rather than silently
# overwriting it or shipping a bad id to the API.
txid="$(jq -r '.transactionId // ""' "$1")"
if [[ -z "$txid" || "$txid" == REPLACE-* ]]; then
  if command -v uuidgen >/dev/null 2>&1; then
    txid="$(uuidgen | tr 'A-Z' 'a-z')"
  else
    atop_die "transactionId is a placeholder and uuidgen is unavailable; set a unique UUID in $1."
  fi
  echo "Using generated transactionId: ${txid}" >&2
else
  atop_require_uuid "transactionId" "$txid"
fi

# Guard the verifiers field before spending a call: it must be an object that
# carries at least one of dmv / mno whose value is itself an object. {}, strings,
# booleans, arrays, and {"dmv":null}/{"mno":"bad"} are rejected here instead of
# burning an API request that the server would refuse.
jq -e '(.verifiers | type) == "object"
       and ((.verifiers.dmv | type) == "object" or (.verifiers.mno | type) == "object")' "$1" >/dev/null 2>&1 \
  || atop_die "Request 'verifiers' must be an object with a 'dmv' and/or 'mno' object child."

body="$(jq --arg t "$txid" '.transactionId = $t' "$1")"
resp="$(atop_curl POST /api/v1/id_verifications "$body")"
id="$(atop_get_field "$resp" '.id // ""')"
atop_require_uuid "response id" "$id"

echo "Initiated ID verification:"
echo "  id: ${id}"
echo
echo "Next: poll for DMV/MNO match results:"
echo "  scripts/poll-id-verification.sh ${id}"
