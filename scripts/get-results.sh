#!/usr/bin/env bash
# get-results.sh — pull documents, scanned images, and risk scores.
#
# Usage:
#   scripts/get-results.sh <verificationId> [--document|--unmasked|--images|--risk|--verifiers|--all]
#
# Flags (default: --document, masked PII):
#   --document   document data, masked PII variant (default)
#   --unmasked   document data, full unmasked PII variant
#   --images     scanned document image references
#   --risk       risk scores (ruleType, score NO/LOW/HIGH, rule)
#   --verifiers  per-verifier match data (DMV/MNO_V matched+mismatched fields, SCAN verdict)
#   --all        document (masked) + images + risk + verifiers
#
# The /document endpoint returns BOTH masked and unmasked variants in one
# response; this script selects which to print.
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
mode="${2:---document}"
atop_require_env
atop_require_uuid "verificationId" "$id"

print_document() {
  local variant="$1"  # masked | unmasked
  echo "== document (${variant}) =="
  resp="$(atop_curl GET "/api/v1/verifications/${id}/document")"
  atop_get_field "$resp" ".${variant} // \"(${variant} variant not present in response)\""
}

print_images() {
  # In "tolerant" mode (used by --all) a missing/!2xx images response is a note,
  # not a fatal error, so it can't abort the later risk/verifier sections. A
  # verification legitimately has no scanned_images (404 "No value present"),
  # whereas a standalone `--images` keeps the failure fatal so the caller who
  # asked specifically for images still sees a non-zero exit.
  local tolerant="${1:-}"
  echo "== scanned images =="
  if resp="$(atop_curl GET "/api/v1/verifications/${id}/document/scanned_images")"; then
    printf '%s\n' "$resp" | jq '.'
  elif [[ "$tolerant" == "tolerant" ]]; then
    echo "  (no scanned images available — see error above; continuing)"
  else
    return 1
  fi
}

print_risk() {
  echo "== risk scores =="
  resp="$(atop_curl GET "/api/v1/verifications/${id}/risk_scores")"
  # The endpoint returns a JSON array. Assert the shape so a null/object/error
  # body is reported instead of silently printing nothing.
  printf '%s' "$resp" | jq -e 'type == "array"' >/dev/null 2>&1 \
    || atop_die "Expected a JSON array from /risk_scores — got:
$(printf '%s' "$resp" | head -c 500)"
  printf '%s\n' "$resp" | jq -r \
    '.[] | "  - ruleType=\(.ruleType) score=\(.score) rule=\(.rule // "n/a")"'
}

print_verifiers() {
  echo "== verifier match data =="
  # verifierChecks[] live on the verification object, not a dedicated endpoint.
  resp="$(atop_curl GET "/api/v1/verifications/${id}")"
  atop_print_verifier_checks "$resp"
}

case "$mode" in
  --document)  print_document masked ;;
  --unmasked)  print_document unmasked ;;
  --images)    print_images ;;
  --risk)      print_risk ;;
  --verifiers) print_verifiers ;;
  --all)       print_document masked; echo; print_images tolerant; echo; print_risk; echo; print_verifiers ;;
  *) atop_die "Unknown flag: ${mode} (use --document|--unmasked|--images|--risk|--verifiers|--all)" ;;
esac
