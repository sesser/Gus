# Security review: publish-share-links (#297)

Issue: #297 · Branch `feature/publish-share-links` at 63e3c9e, against `develop` · 2026-11-30
Run by the main session (`/security-review`, model claude-opus-5-5).

**Result: no HIGH or MEDIUM vulnerabilities found.** No candidate finding reached confidence 0.7.

## What was checked, and why it is safe

1. **The server's `externalDomain`, used to build the link** (`ShareLinks.swift`, `ShareLinkAddress.origin(of:)` and `make`).
   - It must start with `http://` or `https://` and goes through `ServerAddress.parse`.
   - That parser rejects other schemes, userinfo, a query or fragment, a bad host, and a port outside 1–65535.
   - The path is thrown away (the address is rebuilt with `path: ""`), so nothing can be injected before `/share/<key>`.
   - A server can still point the link at any http or https host, as Immich's own web app does. It gains nothing: the server minted the key and already holds the photos.
2. **The `key` in the create's answer.** `ShareLinkAddress.isKey` allows only 1–128 base64url characters. Any other key gives "may exist" and no address is built.
3. **The API key and transport.**
   - `ImmichEndpoint.sendsKey` is false for `.serverConfig`, so the config read never carries `x-api-key`.
   - Both new requests go through `RemoteHTTPSession`: allowlisted on the whole path (`^/server/config$` GET, `^/shared-links$` POST), sent only to the connection's host, with the pinned certificate and redirects refused.
   - Responses are capped (64 KiB for the config, 16 MiB for the create).
   - Ids go only in the body, checked with `RemoteAsset.isServerID`.
4. **The create is never resent.**
   - It is a single `http.exchange` in one task, and a lost answer maps to "may exist".
   - The run makes its link only when it is not a retry.
   - Create Link… is blocked while a create is in flight, and asks the person before making another link after "may exist".
5. **The password, link key and address never leak.**
   - `ShareLinkPassword` and `ShareLinkAddress` redact `description`, `debugDescription` and `customMirror`. Neither is Codable, and `PublishChoices` stores only two booleans.
   - The answer's DTO decodes only `key`, so the password the server sends back is never read.
   - `revealed` has one caller: `PublishModel.copy`, which writes the pasteboard as a concealed item.
   - Activity lines and debug output show only the host, or whether a value is set.
   - No new logging carries a secret.
6. **Create Link… reuses the existing key path.** It goes through `PublishConnection.connect`: the key gate, the address and certificate re-check, and refusal of a changed certificate.
7. **Server error text** goes through the existing capped `serverMessage` and `shownText` path and is shown only in the UI.

## Note below the bar (not a finding)

`URLComponents.host` is percent-decoded. A host in the server's admin setting like `evil.com%23x` could therefore show one host in the UI while a browser opens another. Only the server's own administrator can set this, and the same parser already handles user-typed addresses.

## Related (from the design review, not a vulnerability)

Design review R16-3 / F3: after a failed create, the Create Share Link page has cleared the password, so a second press makes a public link without the password the person chose. That is a correctness finding for the engineer, not a flaw in the transport or secret handling.
