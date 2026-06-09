# Verification API (v2.2.0)

Identity-verification records: you create a verification, the subject scans their
document via a hosted `linkUrl`, and you read the outcome (risk + verifier checks).
Base: `https://authcloud.trusona.net`. Auth: Bearer JWT (see [auth.md](auth.md)).
Source of truth: [`../openapi/openapi.yaml`](../openapi/openapi.yaml).

## Endpoints

| Method | Path | Purpose |
|--------|------|---------|
| POST | `/api/v1/verifications` | Create a verification (`VerificationRequest`). |
| GET | `/api/v1/verifications` | List; **`since` query param required** (`until`, `count`, `page` optional). |
| GET | `/api/v1/verifications/{id}` | Full `VerificationResponse`. |
| GET | `/api/v1/verifications/{id}/messages` | Message thread. |
| POST | `/api/v1/verifications/{id}/messages` | Add a message. |
| GET | `/api/v1/verifications/{id}/document` | Document data — **both** masked & unmasked variants. |
| GET | `/api/v1/verifications/{id}/document/scanned_images` | Scanned image references. |
| GET | `/api/v1/verifications/{id}/devices` | Device / geolocation metadata. |
| GET | `/api/v1/verifications/{id}/risk_scores` | Risk scores by rule type. |
| POST/GET | `/api/v1/encrypted/verifications…` | Encrypted-response variants (not scripted). |

## Creating a verification (`VerificationRequest`)

Only `documentType` is **required**. Common optional fields:

- `documentType` — e.g. `US_CA_DL`, `PASSPORT`, `UK_DL`, `AUSTRALIA_DL`, `MEXICO_DL`,
  `SINGAPORE_ID`, `INDIA_DL`, … (full enum in the spec).
  - ⚠️ **`US_CA_DL` means a US **or** Canadian driver's license** (US/CA = the two
    countries). It does **not** mean a US California driver's license.
- ⚠️ **`requestedVerifiers` — do NOT send it.** The spec still documents this
  field, but it is being **deprecated**: which verifiers run (DMV, MNO, scan) is
  determined **server-side**, not by the request. The skill does not support it —
  `create-verification.sh` rejects any request that includes `requestedVerifiers`.
  Verifier outcomes still come back on the *response* side via `verifierChecks[]`
  and `riskScores[]`.
- `requestedMessages[]` — **max 2**, each has a `channel` discriminator:
  - `{ "channel": "SMS", "phoneNumber": "+1..." }`
  - `{ "channel": "EMAIL", "emailAddress": "user@example.com" }`
  - `{ "channel": "TRUSTED_SMS", "phoneNumber": "+1..." }` (SIM-swap detection)
  - `{ "channel": "COPY" }` (returns a shareable copy)
- `subject` — expected identity to match against the scan: `firstName`, `lastName`,
  `dateOfBirth` (**MM/DD/YYYY**), `city`, `state`, `country` (ISO 3166-1 alpha-2).
- `callbackUrl` — webhook for completion (alternative to polling); use it as a
  signal and re-fetch authenticated results, as described in [webhooks.md](webhooks.md).

`agentEmailAddress` is server-derived; any client value is ignored.

See [`../examples/verification-request.json`](../examples/verification-request.json).

## Reading the result (`VerificationResponse`)

**Lifecycle `status` — only three values:** `WAITING` → `SCANNED` | `EXPIRED`.
There is **no SUCCESS/FAILURE** here. "Done" = `status != WAITING` or `closed == true`.

The **outcome** is read from:
- `overallRisk` — `NO` | `LOW` | `HIGH` (server-derived).
- `verifierChecks[]` — per-verifier `VerificationSummary`: `verifier` (DMV/MNO_V/SCAN),
  `verifierResult` (`SUCCESS|FAILURE|FATAL`), and the **match data**:
  - DMV / MNO_V — `matches`, a per-field boolean map (`firstName`, `lastName`,
    `dateOfBirth`, `documentNumber`, `address1`, `city`, `state`, `zipCode`,
    `phoneNumber`, …). `true` = matched the authority's record, `false` = mismatch,
    `null` = not evaluated. `verifierResult` can be `SUCCESS` even with some `false`
    fields (e.g. address mismatches), so inspect `matches` for the field-level truth.
  - SCAN — `aiResponse.modelResponses[]` with `risk`, `analysis.verdict`
    (e.g. `appears_authentic`), and `modelType`.
  - `poll-verification.sh` and `get-results.sh --verifiers` render this match data.
- `riskScores[]` — `ruleType` (SCAN/DEVICE/VERIFIER), `score` (NO/LOW/HIGH), `rule`.
- `devices[]`, `messages[]` — supporting detail.

Also present on the raw response: `id`, `linkUrl`, `callbackUrl`,
`requestedVerifiers/Messages`, `supportedVerifiers`, `billable`/`billableAt`,
expiry flags & timestamps. `poll-verification.sh` only prints a status +
risk + verifier-match summary; to see these other fields, `GET
/api/v1/verifications/{id}` directly and read the JSON.

## Scripts

- `scripts/create-verification.sh <request.json>` → prints `id`, `status`, `linkUrl`.
- `scripts/poll-verification.sh <id> [interval] [max]` → polls until resolved, prints
  `status` + `overallRisk` + per-verifier match data.
- `scripts/get-results.sh <id> [--document|--unmasked|--images|--risk|--verifiers|--all]`.
- `scripts/list-verifications.sh --since <timestamp-or-id> [--until <timestamp>] [--count <n>] [--page <n>] [--json]`.
