#!/usr/bin/env bash
# list-verifications.sh - list ATOP verifications created or updated since a point.
#
# Usage:
#   scripts/list-verifications.sh --since <timestamp-or-verification-id> [--until <timestamp>] [--count <n>] [--page <n>] [--json]
#   scripts/list-verifications.sh --since 2026-06-01T00:00:00Z
#   scripts/list-verifications.sh --since 2026-06-01 --count 25
#
# The API requires --since. It accepts an ISO 8601 timestamp, a YYYY-MM-DD date,
# or a verification UUID. By default this prints a compact summary; use --json
# for the raw response array.
#
# Env: ATOP_TOKEN (required), ATOP_BASE_URL (optional).

set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/_lib.sh
source "${DIR}/_lib.sh"

usage() { atop_usage "${BASH_SOURCE[0]}"; }

[[ "${1:-}" == "-h" || "${1:-}" == "--help" ]] && { usage; exit 0; }

since=""
until=""
count=""
page=""
raw_json=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --since)
      [[ $# -ge 2 ]] || atop_die "--since requires a value"
      since="$2"
      shift 2
      ;;
    --until)
      [[ $# -ge 2 ]] || atop_die "--until requires a value"
      until="$2"
      shift 2
      ;;
    --count)
      [[ $# -ge 2 ]] || atop_die "--count requires a value"
      count="$2"
      shift 2
      ;;
    --page)
      [[ $# -ge 2 ]] || atop_die "--page requires a value"
      page="$2"
      shift 2
      ;;
    --json)
      raw_json=1
      shift
      ;;
    *)
      atop_die "Unknown argument: $1"
      ;;
  esac
done

atop_require_env
[[ -n "$since" ]] || { usage; exit 1; }
[[ -z "$count" ]] || atop_require_positive_int "count" "$count"
[[ -z "$page" || "$page" =~ ^[0-9]+$ ]] || atop_die "page must be a non-negative integer, got: '${page}'"

query="$(jq -rn \
  --arg since "$since" \
  --arg until "$until" \
  --arg count "$count" \
  --arg page "$page" '
    [
      ["since", $since],
      (if $until == "" then empty else ["until", $until] end),
      (if $count == "" then empty else ["count", $count] end),
      (if $page == "" then empty else ["page", $page] end)
    ]
    | map(@uri "\(.[0])=\(.[1])")
    | join("&")
  ')"

resp="$(atop_curl GET "/api/v1/verifications?${query}")"
printf '%s' "$resp" | jq -e 'type == "array"' >/dev/null 2>&1 \
  || atop_die "Expected a JSON array from /verifications - got:
$(printf '%s' "$resp" | head -c 500)"

if [[ "$raw_json" == "1" ]]; then
  printf '%s\n' "$resp" | jq '.'
  exit 0
fi

total="$(printf '%s' "$resp" | jq 'length')"
echo "Verifications (${total}):"
if [[ "$total" == "0" ]]; then
  echo "  (none)"
  exit 0
fi

printf '%s\n' "$resp" | jq -r '
  .[]
  | "  - id=\(.id // "n/a") status=\(.status // "n/a") closed=\(.closed // "n/a") overallRisk=\(.overallRisk // "n/a") createdAt=\(.createdAt // "n/a")"'
