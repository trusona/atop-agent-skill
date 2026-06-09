#!/usr/bin/env bash
# doctor.sh - validate this ATOP skill's local setup.
#
# Usage:
#   scripts/doctor.sh [--connectivity] [--since <timestamp-or-date>]
#
# Checks local prerequisites, executable bits, bash syntax, help output, and
# example JSON. With --connectivity it also verifies ATOP_TOKEN by listing
# verifications since the provided value or today's UTC date.
#
# Env for --connectivity: ATOP_TOKEN (required), ATOP_BASE_URL (optional).

set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${DIR}/.." && pwd)"
# shellcheck source=scripts/_lib.sh
source "${DIR}/_lib.sh"

usage() { atop_usage "${BASH_SOURCE[0]}"; }

[[ "${1:-}" == "-h" || "${1:-}" == "--help" ]] && { usage; exit 0; }

connectivity=0
since=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --connectivity)
      connectivity=1
      shift
      ;;
    --since)
      [[ $# -ge 2 ]] || atop_die "--since requires a value"
      since="$2"
      shift 2
      ;;
    *)
      atop_die "Unknown argument: $1"
      ;;
  esac
done

pass() { echo "ok: $*"; }
fail() { echo "FAIL: $*" >&2; exit 1; }

command -v bash >/dev/null 2>&1 || fail "bash is required"
command -v curl >/dev/null 2>&1 || fail "curl is required"
command -v jq >/dev/null 2>&1 || fail "jq is required"
pass "required commands are available"

for script in "${DIR}"/*.sh; do
  [[ -x "$script" ]] || fail "${script#${ROOT}/} is not executable"
  bash -n "$script" || fail "${script#${ROOT}/} has a bash syntax error"
  "$script" --help >/dev/null || fail "${script#${ROOT}/} --help failed"
done
pass "scripts are executable, syntactically valid, and expose --help"

for example in "${ROOT}"/examples/*.json; do
  jq empty "$example" >/dev/null || fail "${example#${ROOT}/} is not valid JSON"
done
pass "example JSON files parse"

jq -e 'has("requestedVerifiers") | not' "${ROOT}/examples/verification-request.json" >/dev/null \
  || fail "examples/verification-request.json must not include requestedVerifiers"
pass "verification example avoids requestedVerifiers"

jq -e '(.transactionId // "") | startswith("REPLACE-")' "${ROOT}/examples/id-verification-request.json" >/dev/null \
  || fail "examples/id-verification-request.json should keep the transactionId placeholder"
pass "ID-verification example keeps reusable transactionId placeholder"

if [[ "$connectivity" == "1" ]]; then
  atop_require_env
  if [[ -z "$since" ]]; then
    since="$(date -u +%F)"
  fi
  "${DIR}/list-verifications.sh" --since "$since" --count 1 >/dev/null
  pass "ATOP connectivity works"
fi

echo "doctor: all checks passed"
