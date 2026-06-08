#!/usr/bin/env bash
# _lib.sh — shared helpers for the ATOP agent skill scripts.
# Sourced by every workflow script; not meant to be run directly.
#
# Provides:
#   atop_require_env       validate ATOP_TOKEN, default ATOP_BASE_URL
#   atop_curl M PATH [BODY] authenticated request; non-2xx -> stderr + non-zero
#   atop_get_field JSON KEY jq convenience extractor
#   atop_die MSG           print to stderr and exit 1

set -euo pipefail

# Default base URL; override by exporting ATOP_BASE_URL.
: "${ATOP_BASE_URL:=https://authcloud.trusona.net}"

atop_die() {
  echo "ERROR: $*" >&2
  exit 1
}

# atop_usage FILE — print the leading comment block (the lines after the shebang,
# up to the first non-comment line) as help text, stripping the "# " prefix.
atop_usage() {
  awk 'NR==1 {next}
       /^#/ {sub(/^# ?/, ""); print; next}
       {exit}' "$1"
}

atop_require_env() {
  if [[ -z "${ATOP_TOKEN:-}" ]]; then
    atop_die "ATOP_TOKEN is not set. Export your Bearer JWT first:
  export ATOP_TOKEN='eyJ...'        # provisioned from the Trusona dashboard
  export ATOP_BASE_URL='${ATOP_BASE_URL}'   # optional; this is the default
See reference/auth.md for where to obtain the token."
  fi
  command -v curl >/dev/null 2>&1 || atop_die "curl is required but not installed."
  command -v jq   >/dev/null 2>&1 || atop_die "jq is required but not installed."
}

# atop_curl METHOD PATH [JSON_BODY]
# Prints the response body on success (2xx) to stdout.
# On non-2xx: prints "HTTP <code>" + body to stderr and returns 1, so an agent
# sees the failure instead of treating an error page as data.
atop_curl() {
  local method="$1" path="$2" body="${3:-}"
  local url="${ATOP_BASE_URL%/}${path}"
  local out code resp_body rc

  # --connect-timeout / --max-time bound each request so a stalled TCP/TLS
  # connection can't hang a bounded poller forever. Override via env if a slow
  # network or large document response needs more headroom.
  # The HTTP status is appended to the body via -w; we split it back off below.
  local -a args=(
    -sS -X "$method" "$url"
    --connect-timeout "${ATOP_CONNECT_TIMEOUT:-10}"
    --max-time "${ATOP_MAX_TIME:-60}"
    -H "Accept: application/json"
    -w $'\n%{http_code}'
  )
  if [[ -n "$body" ]]; then
    args+=(-H "Content-Type: application/json" --data "$body")
  fi

  # Security:
  #  - The bearer token is passed via --config (process substitution) so it
  #    never appears in the process argv (which `ps`/other users can read). It
  #    still lives in the ATOP_TOKEN env var, readable via /proc by the same
  #    user — that residual exposure is documented in reference/auth.md.
  #  - The response body is captured in a shell variable, never written to a
  #    temp file, so the /document endpoint's unmasked PII isn't persisted to
  #    disk. The if/else (not `if !`) lets a transport error (timeout, DNS,
  #    refused) under `set -e` report a diagnostic instead of aborting, while
  #    keeping $? as curl's real exit code — `if ! cmd; then $?` would always
  #    read 0 (the negation's status), defeating the diagnostic.
  if out="$(curl "${args[@]}" \
        --config <(printf 'header = "Authorization: Bearer %s"\n' "$ATOP_TOKEN"))"; then
    :
  else
    rc=$?
    {
      echo "ATOP request failed: curl transport error (exit ${rc})"
      echo "  ${method} ${url}"
      echo "  (network down, DNS failure, connection refused, or timed out)"
    } >&2
    return 1
  fi

  # -w appended "\n<status>" to the body; the last line is the status code.
  code="${out##*$'\n'}"
  resp_body="${out%$'\n'*}"

  if [[ "$code" =~ ^2 ]]; then
    printf '%s' "$resp_body"
    return 0
  fi

  {
    echo "ATOP request failed: HTTP ${code}"
    echo "  ${method} ${url}"
    echo "  response body:"
    printf '%s\n' "$resp_body" | sed 's/^/    /'
  } >&2
  return 1
}

atop_get_field() {
  # atop_get_field '<json>' '.path.to.field'
  printf '%s' "$1" | jq -r "$2"
}

# atop_require_uuid LABEL VALUE
# Verify VALUE is a canonical UUID before it is spliced into a request URL path.
# Rejects slashes, query strings, and control characters that would otherwise
# let a malformed id rewrite the target endpoint.
atop_require_uuid() {
  local label="$1" value="${2:-}"
  local re='^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
  [[ "$value" =~ $re ]] || atop_die "${label} must be a UUID, got: '${value}'"
}

# atop_require_positive_int LABEL VALUE
# Reject zero, negatives, and non-numeric input before they reach arithmetic
# (set -u abort) or `sleep` (error). Accepts 1, 2, 3, … only.
atop_require_positive_int() {
  local label="$1" value="${2:-}"
  [[ "$value" =~ ^[1-9][0-9]*$ ]] || atop_die "${label} must be a positive integer, got: '${value}'"
}

# atop_print_verifier_checks '<verification-json>'
# Prints a per-verifier summary including the field-level MATCH DATA each verifier
# returns: matched/mismatched fields for DMV and MNO_V (from .matches), and the AI
# scan verdict for SCAN (from .aiResponse). Fields whose match value is null (not
# evaluated) are omitted. Reads verifierChecks[] off a VerificationResponse.
atop_print_verifier_checks() {
  printf '%s' "$1" | jq -r '
    .verifierChecks // []
    | if length == 0 then "    (none)"
      else .[] |
        if .verifier == "SCAN" then
          (.aiResponse.modelResponses[0] // {}) as $m
          | "    - SCAN: \($m.risk // .verifierResult // "n/a")"
            + (if $m.analysis.verdict then " — \($m.analysis.verdict)" else "" end)
            + (if $m.modelType then " (\($m.modelType))" else "" end)
        else
          "    - \(.verifier): \(.verifierResult // "n/a")"
          + ( (.matches // {} | to_entries) as $e
              | ($e | map(select(.value == true)  | .key) | sort) as $ok
              | ($e | map(select(.value == false) | .key) | sort) as $no
              | (if ($ok|length) > 0 then "\n        matched (\($ok|length)):    "    + ($ok|join(", ")) else "" end)
              + (if ($no|length) > 0 then "\n        mismatched (\($no|length)): " + ($no|join(", ")) else "" end)
            )
        end
      end'
}
