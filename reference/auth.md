# Authentication & configuration

Both ATOP APIs authenticate with a **Bearer JWT** on every request:

```
Authorization: Bearer <ATOP_TOKEN>
```

The OpenAPI specs define no token-issuing endpoint — the JWT is **provisioned
out-of-band** (from the Trusona Account Takeover Protect (ATOP) dashboard / your account contact). The
skill never stores or transmits it anywhere except the `Authorization` header.

## Environment variables

| Variable | Required | Default | Purpose |
|----------|----------|---------|---------|
| `ATOP_TOKEN` | yes | — | The Bearer JWT. |
| `ATOP_BASE_URL` | no | `https://authcloud.trusona.net` | API origin (override for non-prod). |
| `ATOP_CONNECT_TIMEOUT` | no | `10` | curl connect timeout (seconds). |
| `ATOP_MAX_TIME` | no | `60` | curl total-request timeout (seconds); raise for large `/document` pulls. |
| `ATOP_ALLOW_REQUESTED_VERIFIERS` | no | — | Set to `1` to allow the deprecated `requestedVerifiers` field in `create-verification.sh`. |

```bash
export ATOP_TOKEN='eyJhbGciOi...'
export ATOP_BASE_URL='https://authcloud.trusona.net'   # optional
```

`scripts/_lib.sh` reads these. If `ATOP_TOKEN` is unset, every script fails fast
with a message pointing here. **Never commit the token** — `.env` and `*.token`
are gitignored.

## How the token is handled

`atop_curl` passes the `Authorization` header to curl via `--config` (a process
substitution), **not** on the command line. This keeps the token out of the
process argument list, which any user on the host can read via `ps`. The response
body is held in a shell variable and never written to a temp file, so responses
that carry PII (notably `/document`, which returns both masked and unmasked
fields) are not persisted to disk.

**Residual exposure:** the token still lives in the `ATOP_TOKEN` environment
variable, which the same user can read via `/proc/<pid>/environ`. On a shared or
untrusted host, prefer a short-lived token and unset it when done
(`unset ATOP_TOKEN`).

## Smoke test

Confirm your token and connectivity work. This lists verifications created since
a timestamp (the `since` query param is required by the API):

The scripts are bash (they use process substitution), so run the snippet under
bash even if your interactive shell is zsh — otherwise `atop_curl` can fail with
a misleading `command not found: curl`:

```bash
bash -c '
source scripts/_lib.sh
atop_require_env
atop_curl GET "/api/v1/verifications?since=2024-01-01T00:00:00Z" | jq "length"
'
```

A number (including `0`) means auth works. `HTTP 401` means the token is missing,
expired, or wrong; `HTTP 400` usually means the `since` parameter is malformed.
