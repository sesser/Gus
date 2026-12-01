import Foundation

// Share links for a publish run (issue #297): what is sent, what comes back,
// what the run holds and what the publish sheet's Share Link section allows.
// The link's key and full address, and the password, live only in memory:
// nothing here is Codable, and every type that holds one of them prints
// without it.

/// A share link's password as typed for one run (R18): never stored, never
/// printed. Its description, debug description and mirror hide the text, so a
/// stray `print` or a debugger summary cannot show it.
public struct ShareLinkPassword: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible,
    CustomReflectable {
    /// The text as typed, whitespace kept (design §4.2). Read only to fill
    /// the secure field and to build the create body.
    public var text: String

    public init(_ text: String = "") {
        self.text = text
    }

    public var isEmpty: Bool { text.isEmpty }
    public var description: String { "ShareLinkPassword(\(isEmpty ? "empty" : "set"))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["isEmpty": isEmpty]) }
}

/// How long a link lasts (R6, design §2.4): counted from when it is made (A1).
public enum ShareLinkExpiry: String, CaseIterable, Hashable, Sendable {
    case never
    case oneHour
    case oneDay
    case sevenDays
    case thirtyDays

    public var duration: TimeInterval? {
        switch self {
        case .never: nil
        case .oneHour: 3_600
        case .oneDay: 86_400
        case .sevenDays: 7 * 86_400
        case .thirtyDays: 30 * 86_400
        }
    }

    /// When a link made at `madeAt` stops opening; nil for never.
    public func expiresAt(madeAt: Date) -> Date? { duration.map { madeAt.addingTimeInterval($0) } }
}

/// What a link shows (R5, R6). Download is never on while metadata is off:
/// Immich forces it off then (status.md, Q7), so the app never asks for it.
public struct ShareLinkOptions: Hashable, Sendable {
    public var showMetadata: Bool
    public var allowDownload: Bool {
        didSet { if !showMetadata { allowDownload = false } }
    }
    public var expiry: ShareLinkExpiry

    public init(showMetadata: Bool = false, allowDownload: Bool = false, expiry: ShareLinkExpiry = .never) {
        self.showMetadata = showMetadata
        self.allowDownload = showMetadata && allowDownload
        self.expiry = expiry
    }
}

/// What a link opens (R3).
public enum ShareLinkTarget: Hashable, Sendable {
    /// The album the run filed into: every photo in it.
    case album(id: String)
    /// The run's photos, by the server's ids.
    case assets([String])
}

/// The create request's body (R4, R16, R18): the type, the album id or the
/// photo ids, the two choices, uploads by visitors off, the expiry when one
/// is chosen and the password when one is typed. Never a slug or a
/// description. Ids are the server's own (`RemoteAsset.isServerID`).
public enum ShareLinkBody {
    public enum Failure: Error, Equatable, Sendable {
        /// An id outside the server-id rule, or no photo: nothing is sent.
        case invalidTarget
    }

    public static func make(_ target: ShareLinkTarget, options: ShareLinkOptions, password: ShareLinkPassword?,
                            madeAt: Date) throws(Failure) -> Data {
        var body: [String: Any] = [
            "showMetadata": options.showMetadata,
            "allowDownload": options.showMetadata && options.allowDownload,
            // Immich turns uploads on when the field is left out (R4).
            "allowUpload": false,
        ]
        switch target {
        case .album(let id):
            guard RemoteAsset.isServerID(id) else { throw .invalidTarget }
            body["type"] = "ALBUM"
            body["albumId"] = id
        case .assets(let ids):
            guard !ids.isEmpty, ids.allSatisfy(RemoteAsset.isServerID) else { throw .invalidTarget }
            body["type"] = "INDIVIDUAL"
            body["assetIds"] = ids
        }
        if let expires = options.expiry.expiresAt(madeAt: madeAt) { body["expiresAt"] = PublishUploadBody.isoUTC(expires) }
        if let password, !password.isEmpty { body["password"] = password.text }
        do {
            return try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        } catch {
            throw .invalidTarget
        }
    }
}

/// A made link's address (R8, R9): a secret, since its key opens the photos.
/// Only `revealed` gives it, for the pasteboard; everything that prints the
/// value shows the host alone.
public struct ShareLinkAddress: Hashable, Sendable, CustomStringConvertible, CustomDebugStringConvertible,
    CustomReflectable {
    /// Who can open it (R11, design §6.5), from the base address the link was
    /// built on (design §11).
    public enum Reach: Hashable, Sendable {
        case anywhere
        /// A local-network host over https.
        case localNetwork
        /// Plain http to a local-network host: local, and not encrypted.
        case localNetworkUnencrypted
        /// Plain http to a host that isn't local: an external domain set so
        /// in Immich (a saved address can't be one, R5 of #271).
        case unencrypted

        public var isLocalOnly: Bool { self == .localNetwork || self == .localNetworkUnencrypted }
    }

    private let address: String
    /// The host, with its port when the address has one: what the results
    /// show (design §6.2). Never the key.
    public let host: String
    public let reach: Reach

    /// The whole address, for the pasteboard only (R9).
    public var revealed: String { address }

    public var description: String { "ShareLinkAddress(\(host))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["host": host]) }

    /// A key as Immich makes them: base64url (status.md, Q7). Anything else
    /// is never put in an address.
    public static func isKey(_ key: String) -> Bool {
        (1...128).contains(key.utf8.count)
            && key.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_") }
    }

    /// The address Immich's web app gives the link (status.md, Q7):
    /// `/share/<key>` on the external domain's origin when the server has a
    /// usable one, else on the saved address. Never a localhost fallback: the
    /// saved address is what the person typed. Nil for a key that isn't one.
    public static func make(key: String, externalDomain: String?, saved: ServerAddress) -> ShareLinkAddress? {
        guard isKey(key) else { return nil }
        if let domain = externalDomain.flatMap(origin(of:)) {
            return ShareLinkAddress(base: domain, key: key)
        }
        return ShareLinkAddress(base: saved, key: key)
    }

    private init(base: ServerAddress, key: String) {
        address = base.description + "/share/" + key
        host = base.hostForURL + (base.port.map { ":\($0)" } ?? "")
        reach = switch (base.scheme, base.isLocalNetworkHost) {
        case (.http, true): .localNetworkUnencrypted
        case (.http, false): .unencrypted
        case (.https, true): .localNetwork
        case (.https, false): .anywhere
        }
    }

    /// The external domain's scheme, host and port, its path dropped as the
    /// web app's `new URL("/share/…", domain)` drops it. Only an http or https
    /// address written with its scheme counts.
    static func origin(of domain: String) -> ServerAddress? {
        let text = domain.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()
        guard lower.hasPrefix("https://") || lower.hasPrefix("http://"),
              case .success(let parsed) = ServerAddress.parse(text) else { return nil }
        return ServerAddress(scheme: parsed.scheme, host: parsed.host, port: parsed.port, path: "")
    }
}

/// What a link opens, as the results say it (design §6.2).
public enum ShareLinkKind: Hashable, Sendable {
    case album(name: String)
    case photos(count: Int)
}

/// One link attempt of a run (design §6.5): each end state has its words.
public enum ShareLinkOutcome: Hashable, Sendable {
    case made(ShareLinkAddress)
    /// An answer came and no link was made (R12), or nothing was sent (a
    /// refused certificate): why, and the permission a 403 named.
    case notMade(PublishCause, missingPermission: String?)
    /// The answer to the create was lost (R13): a link may exist.
    case mayExist
    /// Publishing stopped, by the person or a fault, before a link (R2, RI-3).
    case stopped
    /// No photo of the run finished (R2): none reached the server.
    case nothingFinished
    /// An album run whose photos reached the server, none of them added to
    /// the album (design R16-4): an album link would open nothing of the run.
    case nothingFiled

    public var address: ShareLinkAddress? {
        if case .made(let address) = self { address } else { nil }
    }

    public var isMade: Bool { address != nil }

    /// No create was tried: stopped, or nothing to link (design R16-7).
    public var neverTried: Bool {
        switch self {
        case .stopped, .nothingFinished, .nothingFiled: true
        case .made, .notMade, .mayExist: false
        }
    }
}

/// A link the run made or tried to make (design §11): kept in memory with
/// its run until quit (R9, Q4).
public struct ShareLinkAttempt: Hashable, Sendable, Identifiable {
    public var id = UUID()
    public var outcome: ShareLinkOutcome
    /// What it opens; nil when nothing was asked for.
    public var kind: ShareLinkKind?
    /// The run's photos (version ids) it was asked for: an individual link's
    /// photos, or the album's members from this run when it was made.
    public var photos: Set<Int64>
    public var date: Date

    public init(outcome: ShareLinkOutcome, kind: ShareLinkKind? = nil, photos: Set<Int64> = [], date: Date = Date()) {
        self.outcome = outcome
        self.kind = kind
        self.photos = photos
        self.date = date
    }
}

/// What is said under a made link about the run's photos not in it (design §6.2).
public enum ShareLinkGap: Hashable, Sendable {
    /// Album link: photos not filed in the album; Retry Failed adds them.
    case notInAlbum(Int)
    /// Album link: a Retry Failed filed more photos, which the link shows.
    case albumShowsRetried
    /// Individual link: photos not in it; Retry Failed doesn't change it.
    case notInThisLink(Int)
}

/// Create Link…'s title (design §7).
public enum ShareLinkOffer: Hashable, Sendable {
    case first
    /// The answer to an earlier create was lost: a second link is the person's call.
    case another
    /// An individual link exists; a Retry Failed finished more photos.
    case more(Int)
}

extension PublishRun {
    /// The run's photos a link of its kind shows (R3): with an album, those
    /// filed in it; without, those the server has from this run (uploaded,
    /// or already there and usable). Photos left alone (in the trash, hidden,
    /// unreadable), not checked, or not uploaded never.
    public var linkablePhotos: [Int64] {
        let album = choices.album.usesAlbum
        return items.filter { item in
            guard item.isAccepted, item.alreadyThere == nil else { return false }
            if album { return item.album == .done }
            return item.check == nil || item.check == .usable
        }.map(\.versionID)
    }

    /// The photos a made link already shows: an album link shows the
    /// album, so every filed photo, also those a later Retry Failed filed;
    /// an individual link only the photos it was made with.
    public var linkedPhotos: Set<Int64> {
        let made = linkAttempts.filter(\.outcome.isMade)
        guard !made.isEmpty else { return [] }
        if choices.album.usesAlbum { return Set(linkablePhotos) }
        return made.reduce(into: Set<Int64>()) { $0.formUnion($1.photos) }
    }

    /// The photos a new link would cover: finished, and in no link made
    /// this session (R15).
    public var photosForNewLink: [Int64] {
        let linked = linkedPhotos
        return linkablePhotos.filter { !linked.contains($0) }
    }

    /// Create Link… is offered (R15, design §7, A3): only for a run that had
    /// Create share link on, once it has ended, with photos no link covers.
    public var createLinkOffer: ShareLinkOffer? {
        guard shareLink != nil, ending != nil else { return nil }
        let photos = photosForNewLink
        guard !photos.isEmpty else { return nil }
        let made = linkAttempts.contains(where: \.outcome.isMade)
        if !made, linkAttempts.contains(where: { $0.outcome == .mayExist }) { return .another }
        if made, !choices.album.usesAlbum { return .more(photos.count) }
        return .first
    }

    /// The attempts the results show (design §6.5): every link made and every
    /// one that may exist, and the newest attempt whatever it came to; but no
    /// "never tried" sentence once it is stale (`hidesNeverTried`).
    public var shownLinkAttempts: [ShareLinkAttempt] {
        let hides = hidesNeverTried
        return linkAttempts.enumerated().filter { index, attempt in
            if hides, attempt.outcome.neverTried { return false }
            return attempt.outcome.isMade || attempt.outcome == .mayExist || index == linkAttempts.count - 1
        }.map(\.element)
    }

    /// Design R16-7: after a Retry Failed that leaves Create Link… offered,
    /// "publishing was stopped", "no photo was published" and "no photo was
    /// added to the album" no longer describe the run; Create Link… stands
    /// alone. Before any retry, or with nothing to offer, they explain why.
    public var hidesNeverTried: Bool { hasBeenRetried && createLinkOffer != nil }

    /// The attempt the Activity message's link line describes (design §6.5):
    /// the run's own, left out when it is a stale "never tried" (R16-7).
    public var activityLinkAttempt: ShareLinkAttempt? {
        guard shareLink != nil, let first = linkAttempts.first else { return nil }
        return hidesNeverTried && first.outcome.neverTried ? nil : first
    }

    /// The run's own link could not be made, or may exist: its Activity row
    /// is a warning (design §6.5). A link that works only on the local network
    /// is not one.
    public var linkWarns: Bool {
        guard shareLink != nil, let first = linkAttempts.first else { return false }
        switch first.outcome {
        case .notMade, .mayExist: return true
        case .made, .stopped, .nothingFinished, .nothingFiled: return false
        }
    }

    /// The newest link made, which File ▸ Copy Share Link copies (design §6.1).
    public var newestLink: ShareLinkAddress? { linkAttempts.last(where: \.outcome.isMade)?.outcome.address }

    /// What is said under a made link about the photos not in it (design §6.2):
    /// only photos that failed or didn't finish, the ones Retry Failed takes
    /// up. Photos left alone as already there (in the trash, hidden,
    /// unreadable) are listed apart and no retry touches them (review F2).
    public func gap(of attempt: ShareLinkAttempt) -> ShareLinkGap? {
        guard attempt.outcome.isMade else { return nil }
        let album = choices.album.usesAlbum
        let shown = album ? Set(linkablePhotos) : attempt.photos
        if album, shown.count > attempt.photos.count { return .albumShowsRetried }
        let missing = items.filter { $0.needsRetry && !shown.contains($0.versionID) }.count
        guard missing > 0 else { return nil }
        return album ? .notInAlbum(missing) : .notInThisLink(missing)
    }

    /// Why no link can be asked for when `newLinkRequest` is nil (R2, design
    /// R16-4): an album run with photos on the server but none in the album
    /// says so; any other run, that no photo was published.
    public var nothingToLink: ShareLinkOutcome {
        if choices.album.usesAlbum, linkablePhotos.isEmpty, items.contains(where: \.isAccepted) { return .nothingFiled }
        return .nothingFinished
    }

    /// What a new link would open, and its photos; nil when it can't be made
    /// (no photo, or an album run whose album isn't known).
    public var newLinkRequest: (target: ShareLinkTarget, kind: ShareLinkKind, photos: [Int64])? {
        let photos = photosForNewLink
        guard !photos.isEmpty else { return nil }
        if choices.album.usesAlbum {
            guard case .ready(let id, let name, _) = album else { return nil }
            return (.album(id: id), .album(name: name), photos)
        }
        let byVersion = Dictionary(items.map { ($0.versionID, $0) }, uniquingKeysWith: { first, _ in first })
        let ids = photos.compactMap { byVersion[$0]?.assetID }
        return (.assets(ids), .photos(count: ids.count), photos)
    }
}

/// Makes one share link for a run (R2, R12, R13, R15): reads the external
/// domain without the key, then sends the create once. A lost answer is
/// never sent again. Stopping (cancelling the calling task) before the create
/// is sent makes no link; once it is sent, its answer is awaited until
/// `endingBound` after the stop, then given up as "may have been made"
/// (design §5).
public struct ShareLinkMaker: Sendable {
    public let destination: any RemotePublishDestination
    public var endingBound: Duration
    /// Told true when a stop comes while the create's answer is awaited.
    public var onAwaitingAnswer: @Sendable (Bool) -> Void
    /// Returns once the deadline has come (`RemoteUploadEnding.sleep`, or a test's).
    var waitUntil: @Sendable (ContinuousClock.Instant) async -> Void

    public init(destination: any RemotePublishDestination, endingBound: Duration = .seconds(10),
                onAwaitingAnswer: @escaping @Sendable (Bool) -> Void = { _ in }) {
        self.init(destination: destination, endingBound: endingBound, onAwaitingAnswer: onAwaitingAnswer,
                  waitUntil: RemoteUploadEnding.sleep(until:))
    }

    init(destination: any RemotePublishDestination, endingBound: Duration,
         onAwaitingAnswer: @escaping @Sendable (Bool) -> Void,
         waitUntil: @escaping @Sendable (ContinuousClock.Instant) async -> Void) {
        self.destination = destination
        self.endingBound = endingBound
        self.onAwaitingAnswer = onAwaitingAnswer
        self.waitUntil = waitUntil
    }

    /// One link for `run`'s photos no link covers yet, with `options` and
    /// the password typed for it (nil or empty: none).
    public func make(for run: PublishRun, options: ShareLinkOptions, password: ShareLinkPassword?,
                     now: @Sendable () -> Date = { Date() }) async -> ShareLinkAttempt {
        guard let request = run.newLinkRequest else { return ShareLinkAttempt(outcome: run.nothingToLink, date: now()) }
        let photos = Set(request.photos)
        func attempt(_ outcome: ShareLinkOutcome) -> ShareLinkAttempt {
            ShareLinkAttempt(outcome: outcome, kind: request.kind, photos: photos, date: now())
        }
        guard let saved = run.service.serverAddress else { return attempt(.notMade(.answerUnreadable, missingPermission: nil)) }
        if Task.isCancelled { return attempt(.stopped) }
        let domain = await destination.externalDomain()
        if Task.isCancelled { return attempt(.stopped) }
        let body: Data
        do throws(ShareLinkBody.Failure) {
            body = try ShareLinkBody.make(request.target, options: options, password: password, madeAt: now())
        } catch {
            return attempt(.notMade(.answerUnreadable, missingPermission: nil))
        }
        let result = await send(body)
        switch result {
        case .success(let key):
            guard let address = ShareLinkAddress.make(key: key, externalDomain: domain, saved: saved) else {
                // Made, but its key can't be used: the person checks Immich.
                return attempt(.mayExist)
            }
            return attempt(.made(address))
        case .failure(let failure):
            return attempt(Self.outcome(failure))
        }
    }

    /// The create, in a task of its own so a stop does not cancel it: its
    /// answer is awaited until `endingBound` after the stop (design §5).
    private func send(_ body: Data) async -> Result<String, PublishFailure> {
        let destination = self.destination
        let request = Task.detached { () -> Result<String, PublishFailure> in
            do throws(PublishFailure) {
                return .success(try await destination.createSharedLink(body))
            } catch {
                return .failure(error)
            }
        }
        let bound = endingBound
        let waitUntil = self.waitUntil
        let onAwaitingAnswer = self.onAwaitingAnswer
        let result = await withTaskCancellationHandler {
            await request.value
        } onCancel: {
            onAwaitingAnswer(true)
            let deadline = ContinuousClock.now + bound
            Task.detached {
                await waitUntil(deadline)
                request.cancel()
            }
        }
        if Task.isCancelled { onAwaitingAnswer(false) }
        return result
    }

    /// What a failed create came to (R12, R13): an answer, or a refusal
    /// before anything was sent, is "not made"; an answer lost or unreadable
    /// is "may have been made". So is a transient answer (429, 502 to 504):
    /// a proxy's gateway error may come after Immich made the link, as the
    /// engine takes it for an album create (`AlbumCoordinator`, review C1).
    static func outcome(_ failure: PublishFailure) -> ShareLinkOutcome {
        if failure.isTransient { return .mayExist }
        switch failure {
        case .refused:
            return .notMade(PublishCause(failure), missingPermission: failure.missingPermission)
        case .remote(.certificate), .remote(.transportRefused), .remote(.notAllowed):
            // Refused before the request was sent.
            return .notMade(PublishCause(failure), missingPermission: nil)
        case .remote:
            return .mayExist
        }
    }
}

/// Which exposure text the publish sheet shows for the album chosen (R7, R10,
/// design §2.2).
public enum ShareLinkExposure: Hashable, Sendable {
    case existingAlbum(name: String)
    /// A new album, named or not yet.
    case newAlbum(name: String)
    case runPhotos

    public init(album: PublishAlbumChoice) {
        switch album {
        case .none: self = .runPhotos
        case .existing(_, let name): self = .existingAlbum(name: name)
        case .new(let name): self = .newAlbum(name: name.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// "Links made earlier for this album stay as they are." (R10, RI-2):
    /// for any existing album, never a new one.
    public var showsEarlierLinksNote: Bool { if case .existingAlbum = self { true } else { false } }
}

/// The publish sheet's Share Link section (R1, R5, R6, R18, design §2 and
/// §4): one value the model holds, so its rules are tested without a view.
public struct ShareLinkForm: Equatable, Sendable {
    /// Create share link: off at every opening and once a run starts (R1).
    public var isOn = false
    public var showMetadata = false {
        // Turning metadata off clears download, and turning it on again does
        // not bring it back (design §2.3).
        didSet { if !showMetadata { allowDownload = false } }
    }
    public var allowDownload = false {
        didSet { if !showMetadata { allowDownload = false } }
    }
    public var expiry = ShareLinkExpiry.never
    public var password = ShareLinkPassword() {
        // Emptying the password hides the confirmation and clears it (§4.2).
        didSet { if password.isEmpty { confirmation = ShareLinkPassword() } }
    }
    public var confirmation = ShareLinkPassword()

    public init() {}

    /// Why Publish is dimmed for the password (design §4.2).
    public enum PasswordIssue: Hashable, Sendable {
        /// Typed, not yet confirmed: no message, only Publish's hint.
        case unconfirmed
        case mismatch
    }

    public var passwordIssue: PasswordIssue? {
        guard isOn, !password.isEmpty else { return nil }
        if confirmation.isEmpty { return .unconfirmed }
        return confirmation == password ? nil : .mismatch
    }

    /// The options a run takes; nil with the option off.
    public var options: ShareLinkOptions? {
        isOn ? ShareLinkOptions(showMetadata: showMetadata, allowDownload: allowDownload, expiry: expiry) : nil
    }

    /// The remembered pair for a server (S8); the rest is never remembered.
    public mutating func load(_ choices: PublishChoices) {
        showMetadata = choices.linkShowsMetadata
        allowDownload = choices.linkAllowsDownload
    }

    /// A new opening of the sheet, or a run starting (R1, R18, AC2, AC21):
    /// the option off, the expiry Never, the password and its confirmation
    /// empty. The remembered pair stays as loaded.
    public mutating func reset() {
        isOn = false
        expiry = .never
        clearPassword()
    }

    /// Cancel, Esc, a run starting: the password goes (design §4.2).
    public mutating func clearPassword() {
        password = ShareLinkPassword()
        confirmation = ShareLinkPassword()
    }

    /// The choices to remember for the server when a run starts: the pair
    /// only from a run with the option on; otherwise as they were (S8).
    public func remembering(into choices: PublishChoices, previously saved: PublishChoices?) -> PublishChoices {
        var choices = choices
        if isOn {
            choices.linkShowsMetadata = showMetadata
            choices.linkAllowsDownload = showMetadata && allowDownload
        } else {
            choices.linkShowsMetadata = saved?.linkShowsMetadata ?? false
            choices.linkAllowsDownload = saved?.linkAllowsDownload ?? false
        }
        return choices
    }
}
