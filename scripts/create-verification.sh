#!/usr/bin/env bash
# create-verification.sh — create an ATOP verification.
#
# Usage:
#   scripts/create-verification.sh <request.json>
#   scripts/create-verification.sh examples/verification-request.json
#
# Reads a VerificationRequest JSON body (see examples/verification-request.json),
# POSTs it to /api/v1/verifications, and prints the new verification's id, status,
# and the linkUrl to send to the subject.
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

# requestedVerifiers is rejected by deliberate project decision, not a server
# rule: which verifiers run (DMV/MNO/scan) is determined server-side, so the
# field is being deprecated. The vendored openapi.yaml still lists it on the
# request schema, but the skill intentionally does not support it — see commit
# "removed requestedVerifiers as usable field" and reference/verification-api.md.
# Set ATOP_ALLOW_REQUESTED_VERIFIERS=1 as an escape hatch if you must send it.
if [[ "${ATOP_ALLOW_REQUESTED_VERIFIERS:-}" != "1" ]] \
   && jq -e 'has("requestedVerifiers")' "$1" >/dev/null 2>&1; then
  atop_die "Remove 'requestedVerifiers' from the request — the skill does not support it (verifiers are determined server-side). Set ATOP_ALLOW_REQUESTED_VERIFIERS=1 to override."
fi

body="$(cat "$1")"
resp="$(atop_curl POST /api/v1/verifications "$body")"

id="$(atop_get_field "$resp" '.id // ""')"
atop_require_uuid "response id" "$id"
status="$(atop_get_field "$resp" '.status')"
link="$(atop_get_field "$resp" '.linkUrl // "n/a"')"

echo "Created verification:"
echo "  id:      ${id}"
echo "  status:  ${status}"
echo "  linkUrl: ${link}"
echo
echo "Next: send linkUrl to the subject, then poll:"
echo "  scripts/poll-verification.sh ${id}"
