# Driver License Verification API (v1.0.0)

Asynchronous field-level matching of supplied identity data against **DMV** and
**MNO** records. Unlike the Verification API, no document scan or hosted link is
involved — you submit the data you already have and learn which fields matched.
Base: `https://authcloud.trusona.net`. Auth: Bearer JWT (see [auth.md](auth.md)).
Source of truth: [`../openapi/id-verification-api.yaml`](../openapi/id-verification-api.yaml).

## Endpoints

| Method | Path | Purpose |
|--------|------|---------|
| POST | `/api/v1/id_verifications` | Initiate a verification (`IdVerificationRequest`). Returns `{ id }`. |
| GET | `/api/v1/id_verifications/{id}` | Retrieve results (`IdVerificationResponse`). |

## Submitting (`IdVerificationRequest`)

**Required:** `transactionId` (a **unique UUID per request**) and `verifiers`.

- `transactionId` — must be unique each call. `id-verify.sh` auto-generates one
  when the example placeholder is present.
- `verifiers` — `{ "dmv": {...} }`, `{ "mno": {...} }`, or both.
  - `dmv`: `documentCountry` (`US` only), `documentCategory` (`DL|PERMIT|ID`),
    `documentJurisdiction` (2-letter state), `documentNumber`; optional `issueDate`,
    `expiryDate` (`YYYY-MM-DD`), `eyeColor` (ANSI D20, e.g. `BRO`), `height` (e.g.
    `510` = 5'10"), `weight` (lbs, e.g. `180`), `sex` (`M|F`).
  - `mno`: `phoneNumber` (+1 US/CA or +44 UK).
- Identity fields: `firstName`, `middleName`, `lastName`, `suffix`,
  `dateOfBirth` (**YYYY-MM-DD**), `address1`, `address2`, `city`, `state`
  (`^[A-Z]{2}$`), `zipCode` (`^\d{5}$`), `zip4` (`^\d{4}$`).
- `callbackUrl` — optional webhook for completion; use it as a signal and
  re-fetch authenticated results, as described in [webhooks.md](webhooks.md).
- `agent` — optional agent email; defaults to a system agent.

See [`../examples/id-verification-request.json`](../examples/id-verification-request.json).

## Reading results (`IdVerificationResponse`)

Asynchronous. Each requested source carries its own status:

- `dmvStatus` / `mnoStatus` — `PENDING` | `SUCCESS` | `FAILURE` | `FATAL`.
  Poll until no source is `PENDING`. (The response uses these **flat** fields;
  the nested `dmv` / `mno` objects are request-only — `writeOnly` in the spec.)
- `dmvMatches` / `mnoMatches` — per-field boolean maps showing which fields
  aligned with official records. Possible DMV keys: `firstName`, `lastName`,
  `middleName`, `middleInitial`, `dateOfBirth`, `documentNumber`, `issueDate`,
  `expiryDate`, `eyeColor`, … MNO keys: `firstName`, `lastName`, `dateOfBirth`,
  `phoneNumber`, `address1`, `address2`, `city`, `state`, …

## Scripts

- `scripts/id-verify.sh <request.json>` → prints `id` (auto-fills `transactionId`).
- `scripts/poll-id-verification.sh <id> [interval] [max]` → polls until no source
  is `PENDING`, then prints per-source status + per-field match map.
