#!/usr/bin/env bash
# poll-id-verification.sh — poll a Driver License ID verification to completion.
#
# Usage:
#   scripts/poll-id-verification.sh <verificationId> [interval_seconds] [max_attempts]
#
# GETs /api/v1/id_verifications/{id} until each requested source's status leaves
# PENDING (SUCCESS | FAILURE | FATAL), or max_attempts is reached. Prints the
# per-source status and the per-field boolean match map (which fields aligned
# with DMV / MNO records).
#
# Env: ATOP_TOKEN (required), ATOP_BASE_URL (optional).

set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/_lib.sh
source "${DIR}/_lib.sh"

usage() { atop_usage "${BASH_SOURCE[0]}"; }

[[ "${1:-}" == "-h" || "${1:-}" == "--help" ]] && { usage; exit 0; }
[[ $# -ge 1 ]] || { usage; exit 1; }

id="$1"
interval="${2:-5}"
max_attempts="${3:-60}"
atop_require_env
atop_require_uuid "verificationId" "$id"
atop_require_positive_int "interval" "$interval"
atop_require_positive_int "max_attempts" "$max_attempts"

attempt=0
while (( attempt < max_attempts )); do
  attempt=$((attempt + 1))
  resp="$(atop_curl GET "/api/v1/id_verifications/${id}")"

  # The IdVerificationResponse uses FLAT fields (dmvStatus/dmvMatches,
  # mnoStatus/mnoMatches); the nested dmv/mno objects are request-only
  # (writeOnly in the spec). Count how many sources are present and how many
  # are still PENDING so a malformed/empty body is not mistaken for "resolved".
  present="$(printf '%s' "$resp" | jq -r '
    [ (.dmvStatus // empty), (.mnoStatus // empty) ] | length')"
  pending="$(printf '%s' "$resp" | jq -r '
    [ (.dmvStatus // empty), (.mnoStatus // empty) ]
    | map(select(. == "PENDING")) | length')"
  # Count statuses that are NOT one of the valid enum values, so a malformed
  # value (e.g. "BOGUS") can't slip past the pending check and resolve as done.
  invalid="$(printf '%s' "$resp" | jq -r '
    [ (.dmvStatus // empty), (.mnoStatus // empty) ]
    | map(select(. as $s | ["PENDING","SUCCESS","FAILURE","FATAL"] | index($s) | not))
    | length')"

  if [[ "$present" == "0" ]]; then
    atop_die "Response has no dmvStatus/mnoStatus — unexpected shape:
$(printf '%s' "$resp" | head -c 500)"
  fi

  if [[ "$invalid" != "0" ]]; then
    atop_die "Unexpected dmvStatus/mnoStatus (not PENDING|SUCCESS|FAILURE|FATAL):
$(printf '%s' "$resp" | head -c 500)"
  fi

  if [[ "$pending" == "0" ]]; then
    echo "Resolved after ${attempt} attempt(s):"
    printf '%s\n' "$resp" | jq -r '
      def src(name; status; matches):
        if status == null then empty
        else
          "  \(name): \(status)",
          ( (matches // {}) | to_entries[]
            | "      \(.key): \(if .value then "match" else "no-match" end)" )
        end;
      src("DMV"; .dmvStatus; .dmvMatches), src("MNO"; .mnoStatus; .mnoMatches)'
    exit 0
  fi

  echo "[attempt ${attempt}/${max_attempts}] ${pending} source(s) PENDING — waiting ${interval}s..." >&2
  sleep "$interval"
done

atop_die "Timed out after ${max_attempts} attempts; still PENDING. Re-run to keep polling."
