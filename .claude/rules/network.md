---
paths:
  - "Sources/PhotoCore/Remote/**"
  - "Sources/PhotoUI/Import/**"
  - "Sources/PhotoFixtures/FakeImmichServer.swift"
  - "Sources/PhotoCore/Catalog/Remote*"
  - "Sources/PhotoApp/**/*Publish*"
  - "Sources/PhotoApp/**/*ShareLink*"
  - "Sources/PhotoApp/Model/DebugServer*"
  - "Tests/**/*Remote*"
  - "Tests/**/*Immich*"
  - "Tests/**/*Publish*"
  - "Tests/**/*ShareLink*"
  - "Tests/**/*Server*"
---

# Network rules (Immich)

The app contacts one kind of host: an Immich server the user
adds, and only the library app does it (the standalone importer, About and
`photocli` have no path to it). All of it is PhotoCore `Remote/`: import
reads behind `RemotePhotoSource` and never writes; publishing goes behind
`RemotePublishDestination`. The key lives only in the Keychain
(`KeychainKeyStore`, service `<bundle id>.servers`, account the
connection's uuid), never in the catalog, preferences, logs, Activity or
debug output. Only the allowlisted requests are ever built
(`RemoteRequestAllowlist`, matched against the whole path), checked before
a request exists: GET, the one search POST, and, for publishing only, five
writes (`RemoteRequestAllowlist.writes`: upload an asset, create an album,
add assets to an album, create a stack, create a shared link), and one more
read, the server's public configuration (`GET /server/config`, sent without
the key, only for a share link's address; deprecated since Immich 3.2.0 and
kept because its replacement has no external domain). An id a server gave
goes into a path only if it is 1 to 64 ASCII letters, digits and hyphens
(`RemoteAsset.isServerID`). No request updates or deletes anything on the
server; adding another write needs the owner's approval. A shared link is
never read, changed or removed: there is no `GET`, `PATCH` or `DELETE` on
`/shared-links`. A share link is made only when the person turns it on for
a run, or with Create Link… in the results, and its create is sent once: a
lost answer is never sent again (`ShareLinkMaker`). The link's key and
address, and the password typed for it, live only in memory
(`ShareLinkAddress` and `ShareLinkPassword` print without them) and are
never written to the catalog, preferences, the Keychain, logs, Activity or
debug output; the password goes only in the create body, and the answer's
copy of it is not read. Creating a stack
makes the server replace the stack it joins, so it names the original's
current primary and runs one at a time per original (`StackSequencer`); an
album create is never sent again before the album it may have made is
looked for (`AlbumCoordinator`). One publish runs at a time
(`PublishSlot`). An upload sends only the rendered temporary file and the
values publishing names (`PublishUploadBody`: date, name, visibility),
never an original or a sidecar; it streams from disk, and a stopped run
cancels it at once unless it was fully sent, then waits at most 10 s for
its answer (`RemoteUploadEnding`). Rendered files and upload bodies go
under the system's temporary folder, in a folder of this launch's inside
one base folder every copy of the app shares, named from the fixed
`AppBranding.bundleIdentifier` (`PublishTemporaryFolders`:
`<AppBranding.bundleIdentifier>.publish/<launch>`, each launch's held by a
lock for the life of its process, the base the user's alone, mode 0700);
each run removes its own when it ends, and a launch removes only the
folders of launches that have ended (their lock is free) and day-old
folders with no lock file, never following a symbolic link and nothing at
all unless the base is the user's own real folder. A launch that can't lock
a folder there works in one of its own beside the base. The key goes
only as `x-api-key` and only to the connection's host. Every read of a
saved key and every save of a key with its row go through the account's
`RemoteKeyGate`, so the key is always read with the row saved with it
(`RemoteSavedKey`: publishing's check, the import window's check and the
Server sheet's with its key field empty), and a key is given only while
the row still has the address and trusted certificate the caller holds
(publishing, the import window) or opened on (the Server sheet, whose check
then goes to the address its form shows), so a key saved for a new address
never reaches the previous one. The gate is per process and pairs the key
with that process's catalog only: nothing keeps a second copy of the app
off a library (the library lock only keeps `photocli`'s writes off a
library the app has open), and copies of a library name the same Keychain
item. A Server sheet behind the saved server writes nothing
(`Catalog.saveRemoteService(_:checkedWith:opened:keys:)`).
Response bodies and downloads are capped (an error's body at 64 KiB, read only for the
server's message). Redirects are never followed, and there are no cookies,
cache or credential storage. Transport policy: `https://` by default;
plain `http://` only to a local-network host after the user confirms the
notice. An untrusted certificate is never accepted silently; the user may
trust one fingerprint per connection, a changed one fails, and nothing
turns checking off. Nothing else may use `URLSession`:
`RemoteHTTPSession.swift` is the one HTTP path (the fake server uses the
Network framework). Tests use `FakeImmichServer` and `InMemoryKeyStore`. A
test launch always uses the in-memory store. No package was added:
Foundation and the Security framework.
