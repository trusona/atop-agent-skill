# Vendored OpenAPI specs

These are pinned copies of the upstream ATOP specs. The skill's reference docs
and scripts are derived from them. Re-fetch and diff these to detect API drift.

| File | Spec title | Version | Source URL | Fetched |
|------|------------|---------|------------|---------|
| `openapi.yaml` | Verification API | 2.2.0 | https://authcloud.trusona.net/docs/openapi/openapi.yaml | 2026-06-04 |
| `id-verification-api.yaml` | Driver License Verification API | 1.0.0 | https://authcloud.trusona.net/docs/openapi/id-verification-api.yaml | 2026-06-04 |

## Refresh

```bash
# -f fails on HTTP errors, -S surfaces them, -L follows redirects. Download to a
# temp file and only overwrite the pinned spec once it is non-empty valid YAML,
# so a proxy login page, 404, or truncated body can't clobber the vendored copy.
fetch_spec() {
  local url="$1" dest="$2" tmp
  tmp="$(mktemp)"
  curl -fsSL "$url" -o "$tmp" || { echo "fetch failed: $url" >&2; rm -f "$tmp"; return 1; }
  [ -s "$tmp" ] && grep -q '^openapi:' "$tmp" || { echo "not a valid OpenAPI doc: $url" >&2; rm -f "$tmp"; return 1; }
  mv "$tmp" "$dest"
}
fetch_spec https://authcloud.trusona.net/docs/openapi/openapi.yaml openapi/openapi.yaml
fetch_spec https://authcloud.trusona.net/docs/openapi/id-verification-api.yaml openapi/id-verification-api.yaml
git diff openapi/
```

If endpoints, enums, or required fields changed, update `reference/*.md`,
`scripts/`, and `examples/`, then bump the version + date above.

## Known spec gaps

The vendored specs under-document some response fields the live API actually
returns. Don't treat their absence from a refreshed spec as removal:

- `VerificationSummary.aiResponse` (the SCAN verifier's AI result —
  `modelResponses[].risk`, `.analysis.verdict`, `.modelType`) is **not** in
  `openapi.yaml` but is present on live `verifierChecks[]` responses. The skill
  reads it (`scripts/_lib.sh` → `atop_print_verifier_checks`) with a safe
  fallback, so it degrades to `verifierResult` if ever absent.
