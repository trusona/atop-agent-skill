# Webhook / callback workflows

Both ATOP creation requests support `callbackUrl` so an agent does not have to
poll forever:

- Verification API: set `callbackUrl` on `POST /api/v1/verifications`.
- Driver License Verification API: set `callbackUrl` on `POST /api/v1/id_verifications`.

The OpenAPI specs describe result delivery to the callback URL, but they do not
define a webhook signing header or shared-secret verification scheme. Treat the
incoming callback as a completion signal, then re-fetch the result with the
authenticated API before making a decision.

## Recommended agent pattern

1. Generate an HTTPS callback URL with a high-entropy path segment that is unique
   to the request.
2. Store the ATOP verification `id`, your local workflow id, and the callback
   path token in your own state.
3. When the callback arrives, validate that the path token matches a pending
   workflow.
4. Use `scripts/poll-verification.sh <id> 1 1` or
   `scripts/poll-id-verification.sh <id> 1 1` to fetch the current result.
5. Decide from the authenticated response, not from untrusted inbound webhook
   body fields.

## Minimal local receiver

This receiver is intentionally small: it logs the callback, extracts common id
fields if present, and returns `204`. Use it for local development behind a
temporary HTTPS tunnel, then have your agent re-fetch the ATOP result.

```bash
ruby -rwebrick -rjson -e '
server = WEBrick::HTTPServer.new(Port: Integer(ENV.fetch("PORT", "8080")), AccessLog: [], Logger: WEBrick::Log.new($stderr, WEBrick::Log::INFO))
server.mount_proc "/webhooks/atop" do |req, res|
  body = req.body.to_s
  parsed = begin JSON.parse(body) rescue {} end
  id = parsed["id"] || parsed["verificationId"] || parsed.dig("data", "id") || "(no id in body)"
  warn "ATOP callback path=#{req.path} id=#{id} bytes=#{body.bytesize}"
  res.status = 204
end
trap("INT") { server.shutdown }
server.start
'
```

Example callback URL for a tunnel:

```text
https://example-tunnel.example.com/webhooks/atop/<unguessable-token>
```

## Security notes

- Use HTTPS only; do not send callbacks to plain HTTP outside a local-only test.
- Keep callback URLs unique per verification so a leaked URL cannot be reused
  across workflows.
- Do not trust callback body fields for final outcomes unless Trusona documents
  and enables a signature scheme for your tenant.
- Avoid logging full request bodies in production because verification callbacks
  may contain identifiers or other sensitive context.
