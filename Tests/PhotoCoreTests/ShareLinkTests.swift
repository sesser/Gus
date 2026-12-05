import Foundation
import GRDB
import PhotoFixtures
import Synchronization
import Testing
@testable import PhotoCore

/// Issue #297: share links, their rules without a server.
@Suite("Share link rules")
struct ShareLinkRuleTests {
    static let key = "AbCdEfGhIjKlMnOpQrStUvWxYz0123456789-_AbCdEfGhIjKlMnOpQrStUvWxYz012"
    static let saved = ServerAddress(normalized: "http://192.168.1.20:2283")!

    @Test("The allowlist's writes are exactly five; the one new read is the public config; no link is read, changed or removed (AC16)")
    func allowlist() async throws {
        let writes = RemoteRequestAllowlist.writes.map { "\($0.method) \($0.pattern)" }
        #expect(writes == ["POST ^/assets$", "POST ^/albums$", "PUT ^/albums/[0-9A-Za-z-]{1,64}/assets$", "POST ^/stacks$",
                           "POST ^/shared-links$"])
        let reads = RemoteRequestAllowlist.entries.filter { $0.method == "GET" }.map(\.pattern)
        #expect(reads == [#"^/server/version$"#, #"^/api-keys/me$"#, #"^/users/me$"#, #"^/albums$"#,
                          #"^/assets/[0-9A-Za-z-]{1,64}/thumbnail$"#, #"^/assets/[0-9A-Za-z-]{1,64}/original$"#,
                          #"^/assets/[0-9A-Za-z-]{1,64}$"#, #"^/server/config$"#])
        #expect(RemoteRequestAllowlist.permits(method: "POST", path: "/shared-links"))
        #expect(RemoteRequestAllowlist.permits(method: "GET", path: "/server/config"))
        let server = try await FakeImmichServer()
        let http = try RemoteHTTPSession(connection: try RemoteConnectionTests.client(server).connection)
        for (method, path) in [("GET", "/shared-links"), ("GET", "/shared-links/me"), ("PATCH", "/shared-links/abc"),
                               ("DELETE", "/shared-links/abc"), ("PUT", "/shared-links/abc"), ("POST", "/shared-links/abc"),
                               ("PUT", "/shared-links/abc/assets"), ("DELETE", "/shared-links/abc/assets"),
                               ("POST", "/shared-links\u{2028}"), ("GET", "/public/config"), ("GET", "/config"),
                               ("POST", "/server/config")] {
            await #expect(throws: RemoteError.notAllowed(method: method, path: path)) {
                _ = try await http.send(method: method, path: path)
            }
        }
        #expect(server.requests.isEmpty)
        // The config goes without the key; the create with it, naming its permission.
        #expect(!ImmichEndpoint.serverConfig.sendsKey && ImmichEndpoint.serverConfig.method == "GET")
        #expect(!ImmichEndpoint.serverConfig.writes)
        let create = ImmichEndpoint.createSharedLink(Data())
        #expect(create.sendsKey && create.writes && create.method == "POST" && create.path == "/shared-links")
        #expect(create.permission == "sharedLink.create")
        #expect(create.maximumResponseSize == ImmichEndpoint.createAlbum(Data()).maximumResponseSize)
    }

    static func object(_ data: Data) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test("Every body has allowUpload false and no slug or description; a password and an expiry only when given (AC5, AC7, AC19)")
    func body() throws {
        let madeAt = Date(timeIntervalSince1970: 1_800_000_000)
        let album = try Self.object(try ShareLinkBody.make(.album(id: "a1b2"), options: ShareLinkOptions(), password: nil,
                                                             madeAt: madeAt))
        #expect(Set(album.keys) == ["type", "albumId", "showMetadata", "allowDownload", "allowUpload"])
        #expect(album["type"] as? String == "ALBUM" && album["albumId"] as? String == "a1b2")
        #expect(album["allowUpload"] as? Bool == false)
        #expect(album["showMetadata"] as? Bool == false && album["allowDownload"] as? Bool == false)
        // An empty password is none: no key at all, not "".
        let photos = try Self.object(try ShareLinkBody.make(.assets(["x1", "x2"]), options: ShareLinkOptions(),
                                                            password: ShareLinkPassword(""), madeAt: madeAt))
        #expect(Set(photos.keys) == ["type", "assetIds", "showMetadata", "allowDownload", "allowUpload"])
        #expect(photos["type"] as? String == "INDIVIDUAL" && photos["assetIds"] as? [String] == ["x1", "x2"])
        // Typed: sent exactly, spaces kept (design §4.2).
        let typed = try Self.object(try ShareLinkBody.make(.assets(["x1"]), options: ShareLinkOptions(),
                                                           password: ShareLinkPassword(" s3cret "), madeAt: madeAt))
        #expect(typed["password"] as? String == " s3cret ")
        // Each expiry is counted from when the link is made (A1).
        for expiry in ShareLinkExpiry.allCases {
            let body = try Self.object(try ShareLinkBody.make(.assets(["x1"]), options: ShareLinkOptions(expiry: expiry),
                                                              password: nil, madeAt: madeAt))
            if let duration = expiry.duration {
                #expect(body["expiresAt"] as? String == PublishUploadBody.isoUTC(madeAt.addingTimeInterval(duration)))
            } else {
                #expect(body["expiresAt"] == nil)
            }
        }
        #expect(ShareLinkExpiry.allCases.compactMap(\.duration) == [3_600, 86_400, 604_800, 2_592_000])
        // Ids outside the server-id rule, or none, are never sent.
        for target in [ShareLinkTarget.album(id: "a/b"), .album(id: ""), .assets([]), .assets(["ok", "bad\u{2028}"])] {
            #expect(throws: ShareLinkBody.Failure.invalidTarget) {
                _ = try ShareLinkBody.make(target, options: ShareLinkOptions(), password: nil, madeAt: madeAt)
            }
        }
    }

    @Test("Download is never asked for while metadata is hidden (AC6)")
    func downloadNeedsMetadata() throws {
        #expect(!ShareLinkOptions(showMetadata: false, allowDownload: true).allowDownload)
        var options = ShareLinkOptions(showMetadata: true, allowDownload: true)
        #expect(options.allowDownload)
        options.showMetadata = false
        options.allowDownload = true
        #expect(!options.allowDownload)
        var body = try Self.object(try ShareLinkBody.make(.assets(["x"]), options: options, password: nil, madeAt: Date()))
        #expect(body["allowDownload"] as? Bool == false)
        body = try Self.object(try ShareLinkBody.make(.assets(["x"]), options: ShareLinkOptions(showMetadata: true, allowDownload: true),
                                                      password: nil, madeAt: Date()))
        #expect(body["allowDownload"] as? Bool == true && body["showMetadata"] as? Bool == true)
    }

    @Test("The address is /share/<key> on the external domain's origin, else on the saved address; R11's reach follows the base (AC9, AC12)")
    func address() throws {
        let external = try #require(ShareLinkAddress.make(key: Self.key, externalDomain: "https://Photos.Example.com/some/path/",
                                                          saved: Self.saved))
        #expect(external.revealed == "https://photos.example.com/share/\(Self.key)")
        #expect(external.host == "photos.example.com" && external.reach == .anywhere)
        let none = try #require(ShareLinkAddress.make(key: Self.key, externalDomain: nil, saved: Self.saved))
        #expect(none.revealed == "http://192.168.1.20:2283/share/\(Self.key)")
        #expect(none.host == "192.168.1.20:2283" && none.reach == .localNetworkUnencrypted)
        // Not a usable domain: the saved address. Never a localhost fallback.
        for domain in ["", "photos.example.com", "ftp://photos.example.com", "https://", "javascript:alert(1)"] {
            let address = try #require(ShareLinkAddress.make(key: Self.key, externalDomain: domain, saved: Self.saved))
            #expect(address.revealed.hasPrefix("http://192.168.1.20:2283/share/"), "\(domain)")
        }
        let local = try #require(ShareLinkAddress.make(key: Self.key, externalDomain: nil,
                                                       saved: ServerAddress(normalized: "https://nas.local/immich")!))
        #expect(local.revealed == "https://nas.local/immich/share/\(Self.key)" && local.reach == .localNetwork)
        let localDomain = try #require(ShareLinkAddress.make(key: Self.key, externalDomain: "http://10.0.0.2:2283",
                                                             saved: ServerAddress(normalized: "https://photos.example.com")!))
        #expect(localDomain.reach == .localNetworkUnencrypted && localDomain.host == "10.0.0.2:2283")
        // Plain http to a public host: not local, still not encrypted.
        let publicHTTP = try #require(ShareLinkAddress.make(key: Self.key, externalDomain: "http://photos.example.com",
                                                            saved: Self.saved))
        #expect(publicHTTP.reach == .unencrypted && !publicHTTP.reach.isLocalOnly)
        let ipv6 = try #require(ShareLinkAddress.make(key: Self.key, externalDomain: "https://[2001:db8::1]:8443", saved: Self.saved))
        #expect(ipv6.revealed == "https://[2001:db8::1]:8443/share/\(Self.key)" && ipv6.host == "[2001:db8::1]:8443")
        // A key that isn't base64url never reaches an address.
        for key in ["", "a/b", "a?b", "a b", "é", "../x", String(repeating: "a", count: 129)] {
            #expect(ShareLinkAddress.make(key: key, externalDomain: nil, saved: Self.saved) == nil, "\(key)")
        }
    }

    @Test("Neither the address's key nor the password is in any description, debug description or dump (AC10, AC20)")
    func redacted() throws {
        let address = try #require(ShareLinkAddress.make(key: Self.key, externalDomain: nil, saved: Self.saved))
        let password = ShareLinkPassword("hunter2-secret")
        var attempt = ShareLinkAttempt(outcome: .made(address), kind: .photos(count: 1), photos: [1])
        attempt.date = Date(timeIntervalSince1970: 0)
        var form = ShareLinkForm()
        form.isOn = true
        form.password = password
        form.confirmation = password
        var dumped = ""
        dump(address, to: &dumped)
        dump(password, to: &dumped)
        dump(attempt, to: &dumped)
        dump(form, to: &dumped)
        let texts = [String(describing: address), String(reflecting: address), "\(address)", String(describing: password),
                     String(reflecting: password), String(describing: attempt), String(reflecting: attempt),
                     String(describing: form), String(reflecting: form), dumped]
        for text in texts {
            #expect(!text.contains(Self.key) && !text.contains("hunter2"), "\(text)")
        }
        #expect(String(describing: address).contains("192.168.1.20:2283"))
    }

    @Test("The sheet's option, expiry and password reset at every opening and run; metadata and download pair (AC2, AC6, AC21, AC22)")
    func form() {
        var form = ShareLinkForm()
        #expect(!form.isOn && !form.showMetadata && !form.allowDownload && form.expiry == .never && form.password.isEmpty)
        #expect(form.options == nil)
        form.isOn = true
        // Download can't be chosen with metadata off.
        form.allowDownload = true
        #expect(!form.allowDownload)
        form.showMetadata = true
        form.allowDownload = true
        #expect(form.options == ShareLinkOptions(showMetadata: true, allowDownload: true))
        // Turning metadata off clears download, and on again does not bring it back.
        form.showMetadata = false
        #expect(!form.allowDownload)
        form.showMetadata = true
        #expect(!form.allowDownload)
        // The password must be confirmed.
        form.password = ShareLinkPassword("a b")
        #expect(form.passwordIssue == .unconfirmed)
        form.confirmation = ShareLinkPassword("a  b")
        #expect(form.passwordIssue == .mismatch)
        form.confirmation = ShareLinkPassword("a b")
        #expect(form.passwordIssue == nil)
        // Emptying the password clears the confirmation.
        form.password = ShareLinkPassword()
        #expect(form.confirmation.isEmpty && form.passwordIssue == nil)
        // With the option off, a password never blocks Publish.
        form.password = ShareLinkPassword("x")
        form.isOn = false
        #expect(form.passwordIssue == nil)
        form.isOn = true
        form.expiry = .oneDay
        form.reset()
        #expect(!form.isOn && form.expiry == .never && form.password.isEmpty && form.confirmation.isEmpty)
        // The remembered pair is kept by a reset; loading a server sets it.
        #expect(form.showMetadata)
        form.load(PublishChoices(settings: ExportSettings()))
        #expect(!form.showMetadata && !form.allowDownload)
        form.load(PublishChoices(settings: ExportSettings(), linkShowsMetadata: true, linkAllowsDownload: true))
        #expect(form.showMetadata && form.allowDownload)
    }

    @Test("Show metadata and Allow download are remembered in the existing JSON, from runs with the option on only (AC22, S8)")
    func remembered() throws {
        // A row saved before share links reads both off.
        let old = #"{"visibility":"archive","stacking":false,"album":{"none":{}}}"#
        let decoded = try JSONDecoder().decode(PublishChoices.self, from: Data(old.utf8))
        #expect(!decoded.linkShowsMetadata && !decoded.linkAllowsDownload && decoded.visibility == .archive)
        // Download without metadata is never read back on.
        let odd = #"{"linkShowsMetadata":false,"linkAllowsDownload":true}"#
        #expect(!(try JSONDecoder().decode(PublishChoices.self, from: Data(odd.utf8))).linkAllowsDownload)
        let both = PublishChoices(settings: ExportSettings(), linkShowsMetadata: true, linkAllowsDownload: true)
        let round = try JSONDecoder().decode(PublishChoices.self, from: try JSONEncoder().encode(both))
        #expect(round.linkShowsMetadata && round.linkAllowsDownload)
        // Nothing else of the link is in the JSON.
        let json = String(decoding: try JSONEncoder().encode(both), as: UTF8.self)
        #expect(!json.contains("password") && !json.contains("expir") && !json.contains("shareLink"))

        var form = ShareLinkForm()
        form.showMetadata = true
        form.allowDownload = true
        let saved = PublishChoices(settings: ExportSettings())
        // Off: the saved pair stays as it was.
        var kept = form.remembering(into: PublishChoices(settings: ExportSettings()), previously: saved)
        #expect(!kept.linkShowsMetadata && !kept.linkAllowsDownload)
        form.isOn = true
        kept = form.remembering(into: PublishChoices(settings: ExportSettings()), previously: saved)
        #expect(kept.linkShowsMetadata && kept.linkAllowsDownload)
    }

    @Test("The earlier-links note is for any existing album only (AC25, AC8)")
    func exposure() {
        #expect(ShareLinkExposure(album: .existing(id: "a", name: "Trip")) == .existingAlbum(name: "Trip"))
        #expect(ShareLinkExposure(album: .existing(id: "a", name: "Trip")).showsEarlierLinksNote)
        #expect(!ShareLinkExposure(album: .new(name: " Trip ")).showsEarlierLinksNote)
        #expect(ShareLinkExposure(album: .new(name: " Trip ")) == .newAlbum(name: "Trip"))
        #expect(!ShareLinkExposure(album: .none).showsEarlierLinksNote)
        #expect(ShareLinkExposure(album: .none) == .runPhotos)
    }

    @Test("sharedLink.create is required only with the option on (AC13)")
    func permission() {
        let permissions = ["asset.upload", "asset.read"]
        #expect(PublishPermissions.missing(from: permissions, album: .none, stacking: false).isEmpty)
        let missing = PublishPermissions.missing(from: permissions, album: .none, stacking: false, shareLink: true)
        #expect(missing.shareLink == ["sharedLink.create"] && !missing.isEmpty && missing.all == ["sharedLink.create"])
        #expect(PublishPermissions.missing(from: ["all"], album: .none, stacking: false, shareLink: true).isEmpty)
        #expect(PublishPermissions.missing(from: permissions + ["sharedLink.create"], album: .none, stacking: false,
                                           shareLink: true).isEmpty)
    }

    @Test("A lost or unreadable answer may have made a link; an answer, or nothing sent, made none (R12, R13)")
    func outcomes() {
        #expect(ShareLinkMaker.outcome(.refused(status: 403, message: "Missing required permission: sharedLink.create"))
            == .notMade(.server(status: 403, message: "Missing required permission: sharedLink.create"),
                        missingPermission: "sharedLink.create"))
        #expect(ShareLinkMaker.outcome(.refused(status: 500, message: nil)) == .notMade(.server(status: 500, message: nil),
                                                                                         missingPermission: nil))
        let summary = CertificateSummary(subject: "s", issuer: "i", notBefore: nil, notAfter: nil,
                                         fingerprint: CertificateFingerprint(certificateData: Data([1])))
        #expect(ShareLinkMaker.outcome(.remote(.certificate(.untrusted(summary))))
            == .notMade(.certificate, missingPermission: nil))
        for error in [RemoteError.unreachable("The request timed out."), .cancelled, .malformed, .tooLarge] {
            #expect(ShareLinkMaker.outcome(.remote(error)) == .mayExist)
        }
        // A gateway's or the server's transient answer may come after Immich
        // made the link, as for the album create (code review C1).
        for status in [429, 502, 503, 504] {
            #expect(ShareLinkMaker.outcome(.refused(status: status, message: "Gateway")) == .mayExist, "\(status)")
        }
        #expect(ShareLinkMaker.outcome(.remote(.status(504))) == .mayExist)
        #expect(ShareLinkMaker.outcome(.refused(status: 400, message: nil)) == .notMade(.server(status: 400, message: nil),
                                                                                         missingPermission: nil))
    }
}

/// Issue #297: share links made by runs against `FakeImmichServer`, which
/// follows Immich 3.2.0 and 3.4.2's rules (status.md, Q7).
@Suite("Share link runs")
struct ShareLinkRunTests {
    typealias Fixture = PublishJobTests.Fixture
    static let linking = PublishJobTests.publishing + ["sharedLink.create"]

    static func fixture(_ root: URL, files: [String] = ["a.jpg", "b.jpg"]) async throws -> Fixture {
        let f = try await PublishJobTests.fixture(root, files: files)
        f.server.setPermissions(linking)
        return f
    }

    static func versions(_ f: Fixture, _ files: [String]) async throws -> [Int64] {
        var ids: [Int64] = []
        for file in files { ids.append(try await f.version(file)) }
        return ids
    }

    static func linkRun(_ f: Fixture, _ ids: [Int64], album: PublishAlbumChoice = .none,
                        options: ShareLinkOptions = ShareLinkOptions()) async throws -> PublishRun {
        var run = try await f.makeRun(ids, album: album, stacking: false)
        run.shareLink = options
        return run
    }

    static func creates(_ f: Fixture) -> [FakeImmichServer.Request] {
        f.server.requests.filter { $0.path == "/api/shared-links" }
    }

    @Test("With the option off, no link request and no config read is sent (AC1)")
    func optionOff() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root)
            let ids = try await Self.versions(f, ["a.jpg", "b.jpg"])
            let run = await f.job(stacking: false).run(try await f.makeRun(ids, stacking: false))
            #expect(run.ending == .completed && run.linkAttempts.isEmpty && run.createLinkOffer == nil)
            #expect(!f.server.requests.contains { $0.path.hasPrefix("/api/shared-links") || $0.path == "/api/server/config" })
            #expect(f.writes == ["POST /assets", "POST /assets"])
            #expect(f.server.sharedLinks.isEmpty)
        }
    }

    @Test("An album run makes one album link after every upload and filing; the config is read without the key (AC3, AC12)")
    func albumLink() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root, files: ["a.jpg", "b.jpg", "c.jpg"])
            let ids = try await Self.versions(f, ["a.jpg", "b.jpg", "c.jpg"])
            let run = await f.job(stacking: false).run(try await Self.linkRun(f, ids, album: .new(name: "Trip")))
            #expect(run.ending == .completed)
            #expect(run.items.allSatisfy { $0.album == .done })
            let requests = f.server.requests.map { "\($0.method) \($0.path)" }
            #expect(requests.filter { $0 == "POST /api/shared-links" }.count == 1)
            // After the last upload and the last filing.
            let create = try #require(requests.lastIndex(of: "POST /api/shared-links"))
            #expect(requests.lastIndex(of: "POST /api/assets")! < create)
            #expect(requests.lastIndex { $0.hasPrefix("PUT /api/albums/") }! < create)
            let config = try #require(f.server.requests.first { $0.path == "/api/server/config" })
            #expect(!config.sentKey)
            #expect(Self.creates(f).allSatisfy { $0.sentKey })
            let link = try #require(f.server.sharedLinks.first)
            guard case .ready(let albumID, "Trip", true) = run.album else {
                Issue.record("album made")
                return
            }
            #expect(link.type == "ALBUM" && link.albumID == albumID && link.assetIDs.isEmpty)
            #expect(!link.allowUpload && !link.showMetadata && !link.allowDownload && link.password == nil)
            #expect(link.expiresAt == nil && link.slug == nil && link.description == nil)
            let attempt = try #require(run.linkAttempts.first)
            #expect(run.linkAttempts.count == 1 && attempt.kind == .album(name: "Trip") && attempt.photos == Set(ids))
            let address = try #require(attempt.outcome.address)
            // The fake is reached over http at 127.0.0.1: local only, not encrypted (R11).
            #expect(address.revealed == "\(f.address)/share/\(link.key)")
            #expect(address.reach == .localNetworkUnencrypted)
            #expect(run.gap(of: attempt) == nil && run.createLinkOffer == nil && !run.linkWarns)
            #expect(run.newestLink == address)
            f.expectOnlyAllowedRequests()
        }
    }

    @Test("Without an album the link names exactly the run's photos: an already-published photo skipped is not in it (AC4)")
    func individualLink() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root, files: ["a.jpg", "b.jpg", "c.jpg"])
            let ids = try await Self.versions(f, ["a.jpg", "b.jpg", "c.jpg"])
            // a was published before; this run skips it (R18 of #28), as Skip does.
            _ = await f.job(stacking: false).run(try await f.makeRun([ids[0]], stacking: false))
            var second = try await Self.linkRun(f, [ids[1], ids[2]])
            second.skipped = 1
            let run = await f.job(stacking: false).run(second)
            let link = try #require(f.server.sharedLinks.first)
            #expect(f.server.sharedLinks.count == 1)
            #expect(link.type == "INDIVIDUAL" && link.albumID == nil)
            #expect(link.assetIDs == run.items.compactMap(\.assetID))
            #expect(link.assetIDs.count == 2 && !link.assetIDs.contains(f.server.uploads[0].assetID))
            let body = link.body
            #expect(Set(body.keys) == ["type", "assetIds", "showMetadata", "allowDownload", "allowUpload"])
            #expect(run.linkAttempts.first?.kind == .photos(count: 2))
        }
    }

    @Test("The choices, the expiry and a typed password reach the create; the answer's password is not kept (AC5, AC6, AC7, AC19, AC20)")
    func choicesAndPassword() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root, files: ["a.jpg"])
            let ids = try await Self.versions(f, ["a.jpg"])
            var job = f.job(stacking: false)
            job.shareLinkPassword = ShareLinkPassword("correct horse")
            let started = Date()
            let run = await job.run(try await Self.linkRun(f, ids, options: ShareLinkOptions(showMetadata: true, allowDownload: true,
                                                                                             expiry: .sevenDays)))
            let link = try #require(f.server.sharedLinks.first)
            #expect(link.showMetadata && link.allowDownload && !link.allowUpload)
            #expect(link.password == "correct horse")
            let expires = try #require(link.expiresAt.flatMap { try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse($0) })
            #expect(expires >= started.addingTimeInterval(7 * 86_400 - 1) && expires <= Date().addingTimeInterval(7 * 86_400 + 1))
            // Nothing the run keeps holds the password or the key.
            var dumped = ""
            dump(run, to: &dumped)
            #expect(!dumped.contains("correct horse") && !dumped.contains(link.key))
            #expect(!String(reflecting: run).contains(link.key))
            // Nor the catalog: every row of every table.
            let catalogText = try await f.catalog.database.read { db in
                var text = ""
                for table in try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'") {
                    for row in try Row.fetchAll(db, sql: "SELECT * FROM \"\(table)\"") { text += row.description }
                }
                return text
            }
            #expect(!catalogText.isEmpty)
            #expect(!catalogText.contains("correct horse") && !catalogText.contains(link.key) && !catalogText.contains("/share/"))
        }
    }

    @Test("The fake follows Immich: allowUpload left out becomes true, and download is off whenever metadata is hidden (AC5, AC6)")
    func immichRules() async throws {
        let server = try await FakeImmichServer()
        server.setPermissions(["sharedLink.create"])
        server.setAssets(try FakeImmichServer.jpegAssets(count: 1))
        let client = try RemoteConnectionTests.client(server)
        let id = server.assets[0].id
        // A body built without allowUpload: visitors could upload.
        _ = try await client.createSharedLink(Data(#"{"type":"INDIVIDUAL","assetIds":["\#(id)"]}"#.utf8))
        #expect(server.sharedLinks[0].allowUpload && server.sharedLinks[0].showMetadata && server.sharedLinks[0].allowDownload)
        _ = try await client.createSharedLink(Data(#"{"type":"INDIVIDUAL","assetIds":["\#(id)"],"showMetadata":false,"allowDownload":true}"#.utf8))
        #expect(!server.sharedLinks[1].allowDownload)
        // The app's body: uploads off, and what is shown is what the server keeps.
        let ours = try ShareLinkBody.make(.assets([id]), options: ShareLinkOptions(showMetadata: false, allowDownload: true),
                                          password: nil, madeAt: Date())
        _ = try await client.createSharedLink(ours)
        #expect(!server.sharedLinks[2].allowUpload && !server.sharedLinks[2].allowDownload && !server.sharedLinks[2].showMetadata)
    }

    @Test("The external domain makes the address; an empty one or a failed config read leaves the saved address (AC9)")
    func externalDomain() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root, files: ["a.jpg"])
            let ids = try await Self.versions(f, ["a.jpg"])
            f.server.setExternalDomain("https://photos.example.com")
            var run = await f.job(stacking: false).run(try await Self.linkRun(f, ids))
            var address = try #require(run.linkAttempts.first?.outcome.address)
            #expect(address.revealed == "https://photos.example.com/share/\(f.server.sharedLinks[0].key)")
            #expect(address.reach == .anywhere && address.host == "photos.example.com")

            f.server.setExternalDomain("")
            run = await f.job(stacking: false).run(try await Self.linkRun(f, ids))
            address = try #require(run.linkAttempts.first?.outcome.address)
            #expect(address.revealed.hasPrefix(f.address + "/share/"))

            f.server.setExternalDomain("https://photos.example.com")
            f.server.add(.answer(method: "GET", path: "/server/config", status: 500, times: 1))
            run = await f.job(stacking: false).run(try await Self.linkRun(f, ids))
            #expect(run.ending == .completed)
            address = try #require(run.linkAttempts.first?.outcome.address)
            #expect(address.revealed.hasPrefix(f.address + "/share/"))
            #expect(f.server.sharedLinks.count == 3)
        }
    }

    @Test("Publishing twice to one album makes two links; no link is ever read, changed or removed (AC11)")
    func twiceToOneAlbum() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root)
            let ids = try await Self.versions(f, ["a.jpg", "b.jpg"])
            let album = FakeImmichServer.Album(name: "Trip", assetCount: 0)
            f.server.setAlbums([album])
            let choice = PublishAlbumChoice.existing(id: album.id, name: "Trip")
            _ = await f.job(stacking: false).run(try await Self.linkRun(f, [ids[0]], album: choice))
            _ = await f.job(stacking: false).run(try await Self.linkRun(f, [ids[1]], album: choice))
            #expect(Self.creates(f).count == 2 && Self.creates(f).allSatisfy { $0.method == "POST" })
            #expect(f.server.sharedLinks.map(\.albumID) == [album.id, album.id])
            #expect(!f.server.requests.contains { $0.path.hasPrefix("/api/shared-links") && $0.method != "POST" })
            f.expectOnlyAllowedRequests()
        }
    }

    @Test("A 403 on the create names sharedLink.create and leaves the uploads and filing complete (AC13)")
    func missingPermission() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root)
            f.server.setPermissions(PublishJobTests.publishing)
            let ids = try await Self.versions(f, ["a.jpg", "b.jpg"])
            let run = await f.job(stacking: false).run(try await Self.linkRun(f, ids, album: .new(name: "Trip")))
            #expect(run.ending == .completed && run.counts.published == 2 && run.counts.failed == 0)
            #expect(run.items.allSatisfy { $0.album == .done })
            let attempt = try #require(run.linkAttempts.first)
            guard case .notMade(.server(403, _), "sharedLink.create") = attempt.outcome else {
                Issue.record("not made, naming the permission: \(attempt.outcome)")
                return
            }
            #expect(run.linkWarns && run.newestLink == nil && run.createLinkOffer == .first)
            #expect(f.server.sharedLinks.isEmpty)
        }
    }

    @Test("A lost answer to the create is sent exactly once and may have made a link (AC14)")
    func lostAnswer() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root)
            let ids = try await Self.versions(f, ["a.jpg", "b.jpg"])
            f.server.add(.loseAnswer(method: "POST", path: "/shared-links", times: 1))
            // Retries allowed for every other request: the create still goes once.
            let run = await f.job(stacking: false, retry: RemoteRetryPolicy(delays: [.milliseconds(10), .milliseconds(10)]))
                .run(try await Self.linkRun(f, ids))
            #expect(Self.creates(f).count == 1)
            #expect(f.server.sharedLinks.count == 1, "the server made it")
            #expect(run.linkAttempts.map(\.outcome) == [.mayExist])
            #expect(run.linkWarns && run.createLinkOffer == .another)
        }
    }

    @Test("2 of 5 failing: the link covers the 3; Retry Failed on an album run needs no new link (AC15)")
    func partialAlbum() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let files = ["a.jpg", "b.jpg", "c.jpg", "d.jpg", "e.jpg"]
            let f = try await Self.fixture(root, files: files)
            let ids = try await Self.versions(f, files)
            f.server.add(.answer(method: "POST", path: "/assets", status: 500, times: 2))
            var run = await f.job(stacking: false, concurrency: 1).run(try await Self.linkRun(f, ids, album: .new(name: "Trip")))
            #expect(run.ending == .completed && run.counts.failed == 2)
            let attempt = try #require(run.linkAttempts.first)
            #expect(attempt.outcome.isMade && attempt.photos.count == 3)
            #expect(run.gap(of: attempt) == .notInAlbum(2))
            #expect(Self.creates(f).count == 1)
            run = await f.job(stacking: false).run(run, retrying: true)
            #expect(run.counts.failed == 0)
            #expect(Self.creates(f).count == 1, "a retry makes no link")
            #expect(run.linkedPhotos == Set(ids) && run.createLinkOffer == nil)
            #expect(run.gap(of: attempt) == .albumShowsRetried)
        }
    }

    @Test("2 of 5 failing without an album: Create Link… after Retry Failed covers only the retried photos, the first link untouched (AC15, AC24)")
    func partialIndividual() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let files = ["a.jpg", "b.jpg", "c.jpg", "d.jpg", "e.jpg"]
            let f = try await Self.fixture(root, files: files)
            let ids = try await Self.versions(f, files)
            f.server.add(.answer(method: "POST", path: "/assets", status: 500, times: 2))
            var run = await f.job(stacking: false, concurrency: 1).run(try await Self.linkRun(f, ids))
            let first = try #require(run.linkAttempts.first)
            #expect(first.outcome.isMade && first.photos.count == 3 && run.gap(of: first) == .notInThisLink(2))
            let firstLink = f.server.sharedLinks[0]
            run = await f.job(stacking: false).run(run, retrying: true)
            #expect(Self.creates(f).count == 1)
            #expect(run.createLinkOffer == .more(2))
            let retried = Set(run.photosForNewLink)
            #expect(retried.count == 2 && retried.isDisjoint(with: first.photos))
            let attempt = await ShareLinkMaker(destination: f.client).make(for: run, options: run.shareLink!, password: nil)
            run.linkAttempts.append(attempt)
            #expect(Self.creates(f).count == 2)
            let second = f.server.sharedLinks[1]
            #expect(Set(second.assetIDs) == Set(run.items.filter { retried.contains($0.versionID) }.compactMap(\.assetID)))
            #expect(f.server.sharedLinks[0].assetIDs == firstLink.assetIDs)
            #expect(run.createLinkOffer == nil && run.shownLinkAttempts.count == 2)
            #expect(run.newestLink == attempt.outcome.address)
        }
    }

    @Test("A fault stop makes no link and says so; Create Link… then sends one for the photos that finished (AC23)")
    func faultStop() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root, files: ["a.jpg", "b.jpg", "c.jpg"])
            let ids = try await Self.versions(f, ["a.jpg", "b.jpg", "c.jpg"])
            f.server.onUploadReceived { _ in f.server.add(.revokeKey) }
            var run = await f.job(stacking: false, concurrency: 1).run(try await Self.linkRun(f, ids))
            f.server.onUploadReceived(nil)
            #expect(run.ending == .stopped(.keyRejected))
            #expect(run.linkAttempts.map(\.outcome) == [.stopped])
            #expect(Self.creates(f).isEmpty && !f.server.requests.contains { $0.path == "/api/server/config" })
            #expect(run.createLinkOffer == .first && run.photosForNewLink == [ids[0]])
            f.server.remove(.revokeKey)
            run.linkAttempts.append(await ShareLinkMaker(destination: f.client).make(for: run, options: run.shareLink!, password: nil))
            #expect(Self.creates(f).count == 1)
            #expect(f.server.sharedLinks[0].assetIDs == [run.items[0].assetID!])
            #expect(run.createLinkOffer == nil && run.newestLink != nil)
        }
    }

    @Test("The person's Stop mid-run sends no create; Create Link… afterwards sends one (AC3, AC24)")
    func personsStop() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root)
            let ids = try await Self.versions(f, ["a.jpg", "b.jpg"])
            let run = try await Self.linkRun(f, ids)
            f.server.add(.holdUploadAnswer)
            var job = f.job(stacking: false, bound: .seconds(60))
            let sent = AsyncStream<Void>.makeStream()
            job.onFullySent = { sent.continuation.yield() }
            let task = Task { await job.run(run) }
            for await _ in sent.stream { break }
            task.cancel()
            while f.server.heldAnswerCount == 0 { await Task.yield() }
            f.server.releaseHeldAnswers()
            var ended = await task.value
            #expect(ended.ending == .stopped(.stopped))
            #expect(ended.linkAttempts.map(\.outcome) == [.stopped])
            #expect(Self.creates(f).isEmpty)
            f.server.remove(.holdUploadAnswer)
            #expect(ended.createLinkOffer == .first)
            ended.linkAttempts.append(await ShareLinkMaker(destination: f.client).make(for: ended, options: ended.shareLink!,
                                                                                         password: nil))
            #expect(Self.creates(f).count == 1 && f.server.sharedLinks[0].assetIDs == [ended.items[0].assetID!])
            #expect(ended.createLinkOffer == nil)
        }
    }

    @Test("A Stop while the config is read sends no create (design §5)")
    func stopBeforeCreate() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root, files: ["a.jpg"])
            let ids = try await Self.versions(f, ["a.jpg"])
            let run = try await Self.linkRun(f, ids)
            var job = f.job(stacking: false)
            let handle = Mutex<Task<PublishRun, Never>?>(nil)
            // Cancelled as the config request reaches the server, before its answer is sent.
            f.server.onRequest { path in
                if path == "/api/server/config" { handle.withLock { $0?.cancel() } }
            }
            // The run waits until its task is stored, so the handler always finds it.
            let gate = AsyncStream<Void>.makeStream()
            job.beforeFirstPhoto = { for await _ in gate.stream { break } }
            let task = Task { await job.run(run) }
            handle.withLock { $0 = task }
            gate.continuation.yield()
            let ended = await task.value
            f.server.onRequest(nil)
            #expect(f.server.requests.contains { $0.path == "/api/server/config" })
            #expect(Self.creates(f).isEmpty)
            #expect(ended.ending == .completed && ended.linkAttempts.map(\.outcome) == [.stopped])
            #expect(ended.createLinkOffer == .first)
        }
    }

    @Test("A Stop while the create's answer is awaited: an answer within the bound is a link, none is 'may have been made' (design §5, R13)")
    func stopWhileAwaitingAnswer() async throws {
        for answers in [true, false] {
            try await RepositoryFiles.withTemporaryDirectory { root in
                let f = try await Self.fixture(root, files: ["a.jpg"])
                let ids = try await Self.versions(f, ["a.jpg"])
                f.server.add(.holdLinkAnswer)
                var job = f.job(stacking: false)
                // The deadline never comes while an answer is expected, and at once otherwise.
                let deadline = AsyncStream<Void>.makeStream()
                job.waitForEndingDeadline = { _ in
                    if answers { for await _ in deadline.stream {} }
                }
                let run = try await Self.linkRun(f, ids)
                let task = Task { await job.run(run) }
                while f.server.heldAnswerCount == 0 { await Task.yield() }
                task.cancel()
                if answers { f.server.releaseHeldAnswers() }
                let ended = await task.value
                deadline.continuation.finish()
                f.server.releaseHeldAnswers()
                #expect(Self.creates(f).count == 1)
                #expect(ended.ending == .completed)
                let outcome = try #require(ended.linkAttempts.first?.outcome)
                #expect(answers ? outcome.isMade : outcome == .mayExist, "answers \(answers)")
            }
        }
    }

    @Test("A run with nothing finished makes no link and offers none (R2)")
    func nothingFinished() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root, files: ["a.jpg"])
            let ids = try await Self.versions(f, ["a.jpg"])
            f.server.add(.answer(method: "POST", path: "/assets", status: 500, times: 1))
            let run = await f.job(stacking: false).run(try await Self.linkRun(f, ids))
            #expect(run.linkAttempts.map(\.outcome) == [.nothingFinished])
            #expect(Self.creates(f).isEmpty && run.createLinkOffer == nil && !run.linkWarns)
        }
    }

    @Test("A create answered 504 by a gateway may have made a link: it is sent once and the offer is Create Another Link… (code review C1)")
    func gatewayTimeout() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root)
            let ids = try await Self.versions(f, ["a.jpg", "b.jpg"])
            f.server.add(.answer(method: "POST", path: "/shared-links", status: 504, times: 1))
            let run = await f.job(stacking: false, retry: RemoteRetryPolicy(delays: [.milliseconds(10), .milliseconds(10)]))
                .run(try await Self.linkRun(f, ids))
            #expect(Self.creates(f).count == 1)
            #expect(run.linkAttempts.map(\.outcome) == [.mayExist])
            #expect(run.linkWarns && run.createLinkOffer == .another && run.newestLink == nil)
        }
    }

    @Test("Photos left alone as already there (a trashed duplicate) are not counted as didn't finish under the link (design review F2)")
    func gapLeavesOutAlreadyThere() async throws {
        for album in [PublishAlbumChoice.new(name: "Trip"), .none] {
            try await RepositoryFiles.withTemporaryDirectory { root in
                let f = try await Self.fixture(root, files: ["a.jpg", "b.jpg", "c.jpg"])
                let ids = try await Self.versions(f, ["a.jpg", "b.jpg", "c.jpg"])
                // a was published before and is now in the server's trash.
                let first = await f.job(stacking: false).run(try await f.makeRun([ids[0]], stacking: false))
                f.server.update(try #require(first.items[0].assetID)) { $0.isTrashed = true }
                let run = await f.job(stacking: false).run(try await Self.linkRun(f, ids, album: album))
                let attempt = try #require(run.linkAttempts.first)
                #expect(attempt.outcome.isMade, "\(album)")
                #expect(!run.offersRetry, "\(album)")
                if album.usesAlbum {
                    #expect(run.counts.alreadyThere[.inTrash] == 1)
                    #expect(!attempt.photos.contains(ids[0]))
                }
                #expect(run.gap(of: attempt) == nil, "\(album)")
            }
        }
    }

    @Test("A failed upload is still counted beside a trashed duplicate (design review F2)")
    func gapCountsFailedBesideAlreadyThere() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root, files: ["a.jpg", "b.jpg", "c.jpg"])
            let ids = try await Self.versions(f, ["a.jpg", "b.jpg", "c.jpg"])
            let first = await f.job(stacking: false).run(try await f.makeRun([ids[0]], stacking: false))
            f.server.update(try #require(first.items[0].assetID)) { $0.isTrashed = true }
            // The upload after the first (a's duplicate) is refused; the last goes through.
            let received = Mutex(0)
            f.server.onUploadReceived { _ in
                if received.withLock({ $0 += 1; return $0 }) == 1 {
                    f.server.add(.answer(method: "POST", path: "/assets", status: 500, times: 1))
                }
            }
            let run = await f.job(stacking: false, concurrency: 1).run(try await Self.linkRun(f, ids, album: .new(name: "Trip")))
            f.server.onUploadReceived(nil)
            let attempt = try #require(run.linkAttempts.first)
            #expect(run.counts.failed == 1 && run.counts.alreadyThere[.inTrash] == 1)
            #expect(attempt.outcome.isMade && attempt.photos.count == 1)
            #expect(run.gap(of: attempt) == .notInAlbum(1))
        }
    }

    @Test("An album run with photos on the server and none in the album says no photo was added to it (design R16-4)")
    func nothingFiled() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root)
            let ids = try await Self.versions(f, ["a.jpg", "b.jpg"])
            // The album can't be made: a 400 is an answer, not a fault, so the run completes.
            f.server.add(.answer(method: "POST", path: "/albums", status: 400, times: 10))
            var run = await f.job(stacking: false).run(try await Self.linkRun(f, ids, album: .new(name: "Trip")))
            #expect(run.ending == .completed && run.counts.published == 2 && run.counts.failed == 2)
            #expect(run.linkAttempts.map(\.outcome) == [.nothingFiled])
            #expect(Self.creates(f).isEmpty && !run.linkWarns && run.createLinkOffer == nil)
            // Retry Failed files them; the offer then appears by the usual rule.
            f.server.remove(.answer(method: "POST", path: "/albums", status: 400, times: 10))
            run = await f.job(stacking: false).run(run, retrying: true)
            #expect(run.items.allSatisfy { $0.album == .done })
            #expect(Self.creates(f).isEmpty && run.createLinkOffer == .first)
        }
        // An album run where no photo reached the server keeps "no photo was published".
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root, files: ["a.jpg"])
            let ids = try await Self.versions(f, ["a.jpg"])
            f.server.add(.answer(method: "POST", path: "/assets", status: 500, times: 1))
            let run = await f.job(stacking: false).run(try await Self.linkRun(f, ids, album: .new(name: "Trip")))
            #expect(run.linkAttempts.map(\.outcome) == [.nothingFinished])
        }
    }
}

/// Issue #297, design R16-7: what the results and Activity say about the link
/// after a Retry Failed.
@Suite("Share link after Retry Failed")
struct ShareLinkRetryTextTests {
    typealias Fixture = PublishJobTests.Fixture

    static func shown(_ run: PublishRun) -> [ShareLinkOutcome] { run.shownLinkAttempts.map(\.outcome) }

    @Test("Album run: no photo added to the album stays until a retry leaves Create Link…, then goes from the results and Activity (R16-4, R16-7)")
    func album() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await ShareLinkRunTests.fixture(root)
            let ids = try await ShareLinkRunTests.versions(f, ["a.jpg", "b.jpg"])
            f.server.add(.answer(method: "POST", path: "/albums", status: 400, times: 4))
            var run = await f.job(stacking: false).run(try await ShareLinkRunTests.linkRun(f, ids, album: .new(name: "Trip")))
            // No retry: the sentence explains why there is no link.
            #expect(!run.hasBeenRetried && Self.shown(run) == [.nothingFiled])
            #expect(run.activityLinkAttempt?.outcome == .nothingFiled)
            // A retry that files nothing leaves no Create Link…: the sentence stays.
            run = await f.job(stacking: false).run(run, retrying: true)
            #expect(run.hasBeenRetried && run.createLinkOffer == nil)
            #expect(Self.shown(run) == [.nothingFiled] && run.activityLinkAttempt?.outcome == .nothingFiled)
            // A retry that files them: Create Link… alone, and no link line in Activity.
            f.server.clearFaults()
            f.server.setPermissions(ShareLinkRunTests.linking)
            run = await f.job(stacking: false).run(run, retrying: true)
            #expect(run.items.allSatisfy { $0.album == .done } && run.createLinkOffer == .first)
            #expect(Self.shown(run).isEmpty && run.activityLinkAttempt == nil)
            #expect(run.linkAttempts.map(\.outcome) == [.nothingFiled], "the record itself is kept")
        }
    }

    @Test("Individual run: publishing was stopped stays before a retry and goes after one that leaves Create Link… (RI-3, R16-7)")
    func individual() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await ShareLinkRunTests.fixture(root, files: ["a.jpg", "b.jpg", "c.jpg"])
            let ids = try await ShareLinkRunTests.versions(f, ["a.jpg", "b.jpg", "c.jpg"])
            f.server.onUploadReceived { _ in f.server.add(.revokeKey) }
            var run = await f.job(stacking: false, concurrency: 1).run(try await ShareLinkRunTests.linkRun(f, ids))
            f.server.onUploadReceived(nil)
            f.server.remove(.revokeKey)
            #expect(run.ending == .stopped(.keyRejected) && run.createLinkOffer == .first)
            #expect(Self.shown(run) == [.stopped] && run.activityLinkAttempt?.outcome == .stopped)
            // A retry stopped before it started on a photo is not an ending: the
            // job gives no run back, and the run it ran over is not marked retried.
            var job = f.job(stacking: false)
            let gate = AsyncStream<Void>.makeStream()
            job.beforeFirstPhoto = { for await _ in gate.stream { break } }
            let unretried = run
            let retryJob = job
            let task = Task { await retryJob.retry(unretried) }
            task.cancel()
            gate.continuation.yield()
            #expect(await task.value == nil)
            var runJob = f.job(stacking: false)
            let calledOffGate = AsyncStream<Void>.makeStream()
            runJob.beforeFirstPhoto = { for await _ in calledOffGate.stream { break } }
            let ranOverJob = runJob
            let ranOver = Task { await ranOverJob.run(unretried, retrying: true) }
            ranOver.cancel()
            calledOffGate.continuation.yield()
            let calledOff = await ranOver.value
            #expect(!calledOff.hasBeenRetried && Self.shown(calledOff) == [.stopped])
            // A retry that finishes the rest: Create Link… alone.
            run = await f.job(stacking: false).run(run, retrying: true)
            #expect(run.ending == .completed && run.hasBeenRetried && run.createLinkOffer == .first)
            #expect(Self.shown(run).isEmpty && run.activityLinkAttempt == nil)
        }
    }

    @Test("Not made with the server's reason, and may have been made, stay in the results and Activity after a retry (R16-7)")
    func answeredAttemptsStay() async throws {
        for lost in [false, true] {
            try await RepositoryFiles.withTemporaryDirectory { root in
                let f = try await ShareLinkRunTests.fixture(root)
                let ids = try await ShareLinkRunTests.versions(f, ["a.jpg", "b.jpg"])
                if lost {
                    f.server.add(.loseAnswer(method: "POST", path: "/shared-links", times: 1))
                } else {
                    f.server.add(.answer(method: "POST", path: "/shared-links", status: 500, times: 1))
                }
                f.server.add(.answer(method: "POST", path: "/assets", status: 500, times: 1))
                var run = await f.job(stacking: false, concurrency: 1).run(try await ShareLinkRunTests.linkRun(f, ids))
                let attempt = try #require(run.linkAttempts.first)
                #expect(run.offersRetry && (lost ? attempt.outcome == .mayExist : !attempt.outcome.neverTried))
                run = await f.job(stacking: false).run(run, retrying: true)
                #expect(run.hasBeenRetried && run.counts.failed == 0 && run.createLinkOffer == (lost ? .another : .first))
                #expect(Self.shown(run) == [attempt.outcome], "lost \(lost)")
                #expect(run.activityLinkAttempt == attempt, "lost \(lost)")
            }
        }
    }
}

/// Issue #297: the results' Create Share Link page and the creates it sends
/// (design §7, R16-3, R16-6), against `FakeImmichServer`.
@Suite("Share link page")
struct ShareLinkPageTests {
    typealias Fixture = PublishJobTests.Fixture

    /// A run of a and b whose own create was refused (500): Create Link… is offered.
    static func refusedRun(_ f: Fixture) async throws -> PublishRun {
        let ids = try await ShareLinkRunTests.versions(f, ["a.jpg", "b.jpg"])
        f.server.add(.answer(method: "POST", path: "/shared-links", status: 500, times: 1))
        let run = await f.job(stacking: false).run(try await ShareLinkRunTests.linkRun(f, ids))
        #expect(run.createLinkOffer == .first && f.server.sharedLinks.isEmpty)
        return run
    }

    static func type(_ text: String, into creations: inout ShareLinkCreations) {
        creations.form.password = ShareLinkPassword(text)
        creations.form.confirmation = ShareLinkPassword(text)
    }

    static func send(_ ticket: ShareLinkCreations.Ticket, _ f: Fixture, runs: [PublishRun]) async throws -> ShareLinkAttempt {
        let run = try #require(runs.first { $0.id == ticket.runID })
        return await ShareLinkMaker(destination: f.client).make(for: run, options: ticket.options, password: ticket.password)
    }

    @Test("After a create that made nothing the page keeps the password, and the next press sends it (design R16-3, review F3)")
    func failureKeepsPassword() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await ShareLinkRunTests.fixture(root)
            var runs = [try await Self.refusedRun(f)]
            var creations = ShareLinkCreations()
            let opened = creations.open(for: runs[0])
            #expect(opened)
            Self.type("correct horse", into: &creations)
            // A server check that failed: nothing sent, the page stays as typed.
            let checkedPressed = creations.begin()
            let checked = try #require(checkedPressed)
            #expect(checked.password == ShareLinkPassword("correct horse"))
            #expect(creations.page?.state == .making && creations.isMaking(runs[0].id))
            #expect(creations.page?.dismissCloses == true)
            let second = creations.begin()
            #expect(second == nil, "a second press while making sends nothing")
            creations.finish(checked, with: .notSent("The server can't be reached."), runs: &runs)
            #expect(creations.page?.state == .failed(.notSent("The server can't be reached.")))
            #expect(creations.form.password == ShareLinkPassword("correct horse") && creations.form.passwordIssue == nil)
            #expect(runs[0].linkAttempts.count == 1 && !creations.isMaking(runs[0].id))
            // A 500: an answer, nothing made; the page stays as typed.
            f.server.add(.answer(method: "POST", path: "/shared-links", status: 500, times: 1))
            let refusedPressed = creations.begin()
            let refused = try #require(refusedPressed)
            creations.finish(refused, with: .attempt(try await Self.send(refused, f, runs: runs)), runs: &runs)
            guard case .failed(.attempt(.notMade(.server(500, _), nil)))? = creations.page?.state else {
                Issue.record("the page shows the refusal: \(String(describing: creations.page?.state))")
                return
            }
            #expect(creations.form.password == ShareLinkPassword("correct horse") && creations.page?.dismissCloses == false)
            #expect(runs[0].linkAttempts.count == 2 && runs[0].createLinkOffer == .first)
            // Pressed again: the link is made with the password typed, and the page closes.
            let againPressed = creations.begin()
            let again = try #require(againPressed)
            creations.finish(again, with: .attempt(try await Self.send(again, f, runs: runs)), runs: &runs)
            #expect(ShareLinkRunTests.creates(f).count == 3 && f.server.sharedLinks.count == 1)
            #expect(f.server.sharedLinks[0].password == "correct horse")
            #expect(creations.page == nil && runs[0].newestLink != nil && runs[0].createLinkOffer == nil)
        }
    }

    @Test("A lost answer closes the page to the results; reopened, it has no password (design R16-3, review F3)")
    func lostAnswerCloses() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await ShareLinkRunTests.fixture(root)
            var runs = [try await Self.refusedRun(f)]
            var creations = ShareLinkCreations()
            creations.open(for: runs[0])
            Self.type("correct horse", into: &creations)
            f.server.add(.loseAnswer(method: "POST", path: "/shared-links", times: 1))
            let ticketPressed = creations.begin()
            let ticket = try #require(ticketPressed)
            creations.finish(ticket, with: .attempt(try await Self.send(ticket, f, runs: runs)), runs: &runs)
            #expect(creations.page == nil)
            #expect(runs[0].linkAttempts.last?.outcome == .mayExist && runs[0].createLinkOffer == .another)
            let reopened = creations.open(for: runs[0])
            #expect(reopened)
            #expect(creations.form.password.isEmpty && creations.form.confirmation.isEmpty)
            #expect(creations.page?.state == .editing)
        }
    }

    @Test("Closing the page while making keeps the run making: no second create, no Retry Failed, the link lands in the run (design R16-6, code review C2)")
    func closeWhileMaking() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await ShareLinkRunTests.fixture(root)
            var runs = [try await Self.refusedRun(f)]
            var creations = ShareLinkCreations()
            creations.open(for: runs[0])
            let ticketPressed = creations.begin()
            let ticket = try #require(ticketPressed)
            // Esc, Close or the sheet closing while the create is on its way.
            creations.close()
            #expect(creations.page == nil && creations.isMaking(runs[0].id))
            // The offer is unchanged (no attempt yet), but the page won't open
            // for the run, so no second create can be pressed (case a).
            #expect(runs[0].createLinkOffer == .first)
            let reopened = creations.open(for: runs[0])
            let pressed = creations.begin()
            #expect(!reopened && pressed == nil)
            // The answer lands with the page closed: the run keeps it (case b).
            creations.finish(ticket, with: .attempt(try await Self.send(ticket, f, runs: runs)), runs: &runs)
            #expect(!creations.isMaking(runs[0].id) && creations.page == nil)
            #expect(ShareLinkRunTests.creates(f).count == 2 && f.server.sharedLinks.count == 1)
            let made = try #require(runs[0].newestLink)
            #expect(runs[0].createLinkOffer == nil)
            // A retry, allowed only now, starts from the run with the link and keeps it.
            runs[0] = await f.job(stacking: false).run(runs[0], retrying: true)
            #expect(runs[0].newestLink == made)
        }
    }

    @Test("The page opens only for a run with the option and something to offer, with its choices, Never and no password (AC24)")
    func opens() throws {
        var creations = ShareLinkCreations()
        let service = RemoteServiceRecord(name: "Home", address: "https://photos.example.com")
        var run = PublishRun(service: service, choices: PublishChoices(settings: ExportSettings()), description: nil, items: [])
        let without = creations.open(for: run)
        #expect(!without)
        run.shareLink = ShareLinkOptions(showMetadata: true, allowDownload: true, expiry: .oneDay)
        let empty = creations.open(for: run)
        let pressed = creations.begin()
        #expect(!empty, "nothing to link")
        #expect(creations.page == nil && pressed == nil)
        // Edits to a page that has gone go nowhere.
        creations.form.password = ShareLinkPassword("x")
        #expect(creations.form.password.isEmpty)
    }
}

