Issue: #297 · Complexity: Hard

# Publishing: Immich share links and Copy Link: status

Owner: swift-macos-engineer. Branch `feature/publish-share-links` (off `develop`).
Spec: the PRD (issue #297, approved 2026-11-30 with rulings Q1 to Q6, RI-1 to
RI-3 and design A3) and [design.md](design.md) (S1 to S15; owner rulings in §15).

**State: In progress.**

## Baseline

- `swift build --build-tests` on `develop`'s tip (1619d5f): clean.

## Q7: Immich verification (2026-11-30)

Read from source, not observed live: `open-api/immich-openapi-specs.json`,
`server/src` and `web/src` at tags `v3.2.0` (the app's minimum) and `v3.4.2`
(the latest release, published 2026-11-18), through the GitHub API. No Immich
server was contacted. The live check (AC17) is the owner's.

1. **The link's address.** The web app builds it as
   `new URL(Route.viewSharedLink(link), externalDomain || location.origin)`
   (`web/src/lib/services/shared-link.service.ts`, `asUrl`), and
   `viewSharedLink` is `slug ? /s/<encodeURIComponent(slug)> : /share/<key>`
   (`web/src/lib/route.ts`), identical at both tags. The app never sends a
   slug (R4), so the form is **`/share/<key>`**. The key is `randomBytes(50)`
   as base64url (`SharedLinkService.create`, `mapSharedLink`): 67 characters
   of `A-Z a-z 0-9 - _`. Because the path starts with `/`, `new URL` drops any
   path of the external domain: the app does the same. For the saved address
   (the web app's `location.origin` stands for it) the saved path prefix, if
   any, is kept, since that is where the person reaches the server.
2. **`GET /server/config` and its replacement.** Both tags mark it deprecated
   since v3.2.0 with `replacementId: 'getPublicConfig'`, which is
   `GET /public/config` (state Alpha). **`/public/config` carries no
   `externalDomain` at either tag** (3.2.0: `oauth`, `passwordLogin`,
   `server.loginPageMessage`, `theme`; 3.4.2: `ffmpeg`, `map`, `oauth`,
   `passkey`, `passwordLogin`, `server.loginPageMessage`). The only other
   routes carrying it need a key and a permission: `GET /config`
   (`userConfig.read`, Alpha; the 3.4.2 web app reads it there) and
   `GET /admin/config` (admin). So the one public, keyless read of the
   external domain on both versions is **`GET /server/config` itself**
   (`@Authenticated({ public: true })`, `ServerConfigDto.externalDomain`,
   required, `""` when unset). The app reads it, without the key, as R17
   says. If a later Immich removes it, the read fails and R8's fallback (the
   saved address) applies; nothing else breaks. Moving to `GET /config` would
   send the key and need `userConfig.read`, which the owner did not approve:
   not done. This answer does not change a requirement (R17 is met as
   written); it is reported in the hand-off so product can note it.
3. **`sharedLink.create` on the key permission list.** It is in the
   `Permission` enum at both tags (`sharedLink.create`, `.read`, `.update`,
   `.delete`), and `POST /shared-links` carries
   `x-immich-permission: sharedLink.create` at both. `requireAccess` for
   `albumShare` and `assetShare` checks ownership (owner, or an editor of a
   shared album; owner, album or partner for assets), not key permissions, so
   `sharedLink.create` is the only key permission the create needs. A refusal
   for ownership is `400 "Not found or no albumShare access"` (or
   `assetShare`).
4. **The create's rules** (`SharedLinkService.create`, both tags):
   `allowUpload: dto.allowUpload ?? true`; `showExif: dto.showMetadata ?? true`;
   `allowDownload` false whenever `showMetadata` is false (3.2.0:
   `showMetadata === false ? false : allowDownload ?? true`; 3.4.2:
   `showMetadata !== false && (allowDownload ?? true)`, the same truth table);
   `expiresAt || null`; `description || null`; `slug || null`; `password` as
   sent. The body's `albumId` and `assetIds` must be UUIDs. The answer is 201
   `SharedLinkResponseDto`, with `key`, `slug`, the link's album or assets
   (large for a long run) and **`password` echoed in plain text**
   (`password: sharedLink.password`): the app's decoder reads only `key`, and
   the body is dropped after it.
5. **Remembered choices.** `remotePublishSettings.choices` is a JSON `TEXT`
   column holding `PublishChoices`, whose decoder reads each key with a
   default. Two new optional keys (`linkShowsMetadata`, `linkAllowsDownload`,
   both default off) fit **without a migration**; an older build reading them
   ignores them. Show metadata and Allow download are remembered (S8).

## Acceptance criteria

To be filled as each is built.

## Proposed Network rule for `CLAUDE.md` (the owner's file)

To be written with the allowlist change.

## Open questions

None yet.
