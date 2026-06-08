#!/usr/bin/env bash
# poll-verification.sh — poll a verification until it resolves.
#
# Usage:
#   scripts/poll-verification.sh <verificationId> [interval_seconds] [max_attempts]
#   scripts/poll-verification.sh 7f3c... 5 60
#
# GETs /api/v1/verifications/{id} on an interval until status leaves WAITING
# (i.e. SCANNED or EXPIRED) or closed == true, or max_attempts is reached.
# On resolution prints status, overallRisk, and a compact verifierChecks summary.
#
# NOTE: a verification has no SUCCESS/FAILURE status. The lifecycle status is only
# WAITING | SCANNED | EXPIRED. The OUTCOME lives in overallRisk + verifierChecks +
# riskScores, which this script prints once the scan completes.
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
  resp="$(atop_curl GET "/api/v1/verifications/${id}")"
  status="$(atop_get_field "$resp" '.status')"
  closed="$(atop_get_field "$resp" '.closed // false')"

  # A missing/malformed status arrives as "null", which is != WAITING and would
  # otherwise be treated as resolved. Only WAITING|SCANNED|EXPIRED are valid.
  case "$status" in
    WAITING|SCANNED|EXPIRED) ;;
    *) atop_die "Unexpected verification status '${status}' — malformed response:
$(printf '%s' "$resp" | head -c 500)" ;;
  esac

  if [[ "$status" != "WAITING" || "$closed" == "true" ]]; then
    echo "Resolved after ${attempt} attempt(s):"
    echo "  status:      ${status}"
    echo "  closed:      ${closed}"
    echo "  overallRisk: $(atop_get_field "$resp" '.overallRisk // "n/a"')"
    echo "  verifierChecks:"
    atop_print_verifier_checks "$resp"
    echo
    echo "Next: pull documents and risk detail:"
    echo "  scripts/get-results.sh ${id} --risk"
    echo "  scripts/get-results.sh ${id} --document"
    exit 0
  fi

  echo "[attempt ${attempt}/${max_attempts}] status=${status} — waiting ${interval}s..." >&2
  sleep "$interval"
done

atop_die "Timed out after ${max_attempts} attempts; verification still WAITING. Re-run to keep polling."
