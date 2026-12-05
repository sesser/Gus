import Foundation
import PhotoFixtures
import Synchronization
import Testing
@testable import PhotoCore

/// Issue #271, the seventh code review pass: a call that starts cancelled
/// always returns (C22), an encoded answer is refused at its head, so no
/// decoded byte of it reaches a sink (C23), and a refused certificate is
/// taken only by a task that had no answer (C24).
@Suite("Remote session: cancelled calls and encoded answers")
struct RemoteSessionTests {
    /// `operation`'s value, or nil when it has not returned within `bound`,
    /// so a call that never returns fails the test instead of hanging it. The
    /// bound is no wait for the result: a result that is there returns at
    /// once, and the timer is cancelled. It only ends a hang, so it is far
    /// beyond any step on a loaded runner (the worst seen on CI: 7 s; #259,
    /// as `PublishJobTests`' 60 s bounds); it was 10 s.
    static func returns<T: Sendable>(within bound: Duration = .seconds(60),
                                     _ operation: @escaping @Sendable () async -> T) async -> T? {
        await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
            let once = Mutex(false)
            let finish: @Sendable (T?) -> Void = { value in
                if once.withLock({ let first = !$0; $0 = true; return first }) { continuation.resume(returning: value) }
            }
            let timer = Task {
                try? await Task.sleep(for: bound)
                finish(nil)
            }
            Task {
                finish(await operation())
                timer.cancel()
            }
        }
    }

    static func session(_ server: FakeImmichServer) throws -> RemoteHTTPSession {
        try RemoteHTTPSession(connection: RemoteConnection(address: RemoteConnectionTests.address(server.address),
                                                           key: FakeImmichServer.validKey, unencryptedConfirmed: true),
                              requestTimeout: 5)
    }

    static func response(_ headers: [String: String], status: Int = 200) throws -> HTTPURLResponse {
        try #require(HTTPURLResponse(url: URL(string: "http://127.0.0.1/api/server/version")!, statusCode: status,
                                     httpVersion: "HTTP/1.1", headerFields: headers))
    }

    // MARK: C22

    @Test("A task's end that comes before its caller waits is handed over at once, for answers and downloads (C22)")
    func endBeforeWait() async throws {
        // The order a call made from a cancelled task can take: the system
        // reports the cancel before the caller has stored its continuation.
        // Before the fix the result was dropped and the caller waited for
        // ever; the bound turns that into a failure.
        let memory = MemorySink(limit: 1 << 10)
        memory.finished(URLError(.cancelled), takeRefused: { nil })
        let answer = await Self.returns { await withCheckedContinuation { memory.start($0) } }
        guard case .failure(.transport(let error, let refused))? = answer else {
            Issue.record("The answer's end was lost: \(String(describing: answer))")
            return
        }
        #expect((error as? URLError)?.code == .cancelled && refused == nil)

        let file = FileManager.default.temporaryDirectory.appending(path: "handoff-\(UUID().uuidString)")
        #expect(FileManager.default.createFile(atPath: file.path, contents: nil))
        defer { try? FileManager.default.removeItem(at: file) }
        let download = DownloadSink(handle: try FileHandle(forWritingTo: file), limit: 1 << 10, progress: { _ in })
        download.finished(URLError(.cancelled), takeRefused: { nil })
        let downloaded = await Self.returns { await withCheckedContinuation { download.start($0) } }
        #expect(downloaded == .failure(.cancelled))

        // The answer still arrives when the caller may wait first, and a
        // second end is dropped. Which comes first here, the child task's
        // wait or the calls below, is up to the scheduler; both orders must
        // end with the answer. The wait-then-deliver order is the one every
        // network test takes (`start` runs before `task.resume()`).
        let usual = MemorySink(limit: 1 << 10)
        async let waited = Self.returns { await withCheckedContinuation { usual.start($0) } }
        #expect(usual.received(try Self.response([:])))
        #expect(usual.received(Data("{}".utf8)))
        usual.finished(nil, takeRefused: { nil })
        usual.finished(URLError(.timedOut), takeRefused: { nil })
        guard case .success(let answer)? = await waited else {
            Issue.record("The answer was lost")
            return
        }
        #expect(answer.body == Data("{}".utf8))
    }

    @Test("A call made from a task that is already cancelled returns cancelled, and never hangs (C22)")
    func alreadyCancelledCalls() async throws {
        let server = try await FakeImmichServer()
        server.setAssets(try FakeImmichServer.jpegAssets(count: 1))
        let id = try #require(server.assets.first?.id)
        let session = try Self.session(server)
        await RepositoryFiles.withTemporaryDirectory { root in
            // The window C22 needed (a thread preempted between the cancel
            // and the wait) can't be forced from here; `endBeforeWait` pins
            // that order. This checks the outcome, many times over.
            for round in 0..<50 {
                let file = root.appending(path: "original-\(round).jpg")
                let outcome = await Self.returns { () -> [RemoteError?] in
                    withUnsafeCurrentTask { $0?.cancel() }
                    var errors: [RemoteError?] = []
                    for endpoint in [ImmichEndpoint.serverVersion, .thumbnail(assetID: id)] {
                        do throws(RemoteError) {
                            _ = try await session.data(endpoint)
                            errors.append(nil)
                        } catch {
                            errors.append(error)
                        }
                    }
                    do throws(RemoteError) {
                        _ = try await session.download(.original(assetID: id), to: file)
                        errors.append(nil)
                    } catch {
                        errors.append(error)
                    }
                    return errors
                }
                #expect(outcome == [.cancelled, .cancelled, .cancelled], "round \(round)")
                #expect(!FileManager.default.fileExists(atPath: file.path))
                // A call that hung once would hang the other rounds too, each for the bound.
                if outcome == nil { break }
            }
        }
    }

    // MARK: C24

    static let refusal = TrustDecision.changed(CertificateSummary(
        subject: "photos.lan", issuer: "Other", notBefore: nil, notAfter: nil,
        fingerprint: CertificateFingerprint(certificateData: Data("other".utf8))))

    @Test("A task that ends before any answer takes the refused certificate; one that had an answer does not (C24)")
    func refusedCertificateTaken() async throws {
        let session = try RemoteHTTPSession(connection: RemoteConnection(
            address: RemoteConnectionTests.address("http://127.0.0.1:9"), key: "k", unencryptedConfirmed: true))
        let file = FileManager.default.temporaryDirectory.appending(path: "refused-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }

        // No answer: the handshake was refused, so the call is the certificate.
        let memory = MemorySink(limit: 1 << 10)
        memory.finished(URLError(.cancelled), takeRefused: { Self.refusal })
        guard case .failure(let failure)? = await Self.returns({ await withCheckedContinuation { memory.start($0) } }) else {
            Issue.record("The memory sink gave no failure")
            return
        }
        #expect(session.mapped(failure) == .certificate(Self.refusal))
        #expect(FileManager.default.createFile(atPath: file.path, contents: nil))
        let download = DownloadSink(handle: try FileHandle(forWritingTo: file), limit: 1 << 10, progress: { _ in })
        download.finished(URLError(.cancelled), takeRefused: { Self.refusal })
        #expect(await Self.returns { await withCheckedContinuation { download.start($0) } } == .failure(.certificate(Self.refusal)))

        // An answer came: that task got past its handshake, so a refusal
        // waiting is another task's and is left where it is.
        let answered = MemorySink(limit: 1 << 10)
        #expect(answered.received(try Self.response([:])))
        answered.finished(URLError(.networkConnectionLost), takeRefused: {
            Issue.record("A task with an answer took the refusal")
            return Self.refusal
        })
        guard case .failure(let lost)? = await Self.returns({ await withCheckedContinuation { answered.start($0) } }) else {
            Issue.record("The memory sink gave no failure")
            return
        }
        #expect(session.mapped(lost) == .unreachable(RemoteHTTPSession.reason(URLError(.networkConnectionLost))))
        let answeredDownload = DownloadSink(handle: try FileHandle(forWritingTo: file), limit: 1 << 10, progress: { _ in })
        #expect(answeredDownload.received(try Self.response([:])))
        answeredDownload.finished(URLError(.networkConnectionLost), takeRefused: {
            Issue.record("A download with an answer took the refusal")
            return Self.refusal
        })
        #expect(await Self.returns { await withCheckedContinuation { answeredDownload.start($0) } }
            == .failure(.unreachable(RemoteHTTPSession.reason(URLError(.networkConnectionLost)))))
    }

    // MARK: C23

    @Test("An answer is refused at its head when it is encoded, and no byte of it reaches a sink (C23)")
    func encodedRefusedAtHead() throws {
        for coding in ["gzip", "deflate", "br", "GZIP", " x-gzip ", "gzip, identity"] {
            let memory = MemorySink(limit: 1 << 10)
            #expect(!memory.received(try Self.response(["Content-Encoding": coding])), "\(coding)")
            memory.finished(URLError(.cancelled), takeRefused: { Issue.record("A refusal was taken"); return nil })
            // The refusal stands even if a piece were handed over.
            #expect(!memory.received(Data("{}".utf8)))
        }
        for coding in ["identity", " Identity ", ""] {
            let memory = MemorySink(limit: 1 << 10)
            #expect(memory.received(try Self.response(["Content-Encoding": coding])), "\(coding)")
        }
        // A status other than 2xx still wins over the coding.
        let status = MemorySink(limit: 1 << 10)
        #expect(!status.received(try Self.response(["Content-Encoding": "gzip"], status: 404)))

        let file = FileManager.default.temporaryDirectory.appending(path: "encoded-\(UUID().uuidString)")
        #expect(FileManager.default.createFile(atPath: file.path, contents: nil))
        defer { try? FileManager.default.removeItem(at: file) }
        let download = DownloadSink(handle: try FileHandle(forWritingTo: file), limit: 1 << 20, progress: { _ in })
        #expect(!download.received(try Self.response(["Content-Encoding": "gzip", "Content-Length": "10"])))
        #expect(!download.received(Data(count: 10)))
        #expect((try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) == 0)
    }

    @Test("A server that compresses whatever it is asked is refused: the check, lists, thumbnails and downloads (C23)")
    func encodedAnswersRefused() async throws {
        let server = try await FakeImmichServer()
        server.setAssets(try FakeImmichServer.jpegAssets(count: 1))
        let asset = try #require(server.assets.first)
        server.add(.contentEncoding("deflate"))

        // The fake's deflate is real: the system decodes it into the answer,
        // so a client that let it through would read it.
        let plain = try await URLSession(configuration: .ephemeral)
            .data(from: URL(string: server.address + "/api/server/version")!).0
        #expect((try JSONSerialization.jsonObject(with: plain) as? [String: Any])?["major"] as? Int == 3)

        let client = try RemoteConnectionTests.client(server)
        let session = try Self.session(server)
        server.clearRequests()
        #expect(await client.check() == .notImmich)
        await #expect(throws: RemoteError.malformed) { _ = try await session.data(.serverVersion) }
        await #expect(throws: RemoteError.malformed) { _ = try await client.albums() }
        await #expect(throws: RemoteError.malformed) { _ = try await client.thumbnail(assetID: asset.id) }
        await RepositoryFiles.withTemporaryDirectory { root in
            let file = root.appending(path: "original.jpg")
            let written = Mutex<Int64>(0)
            await #expect(throws: RemoteError.malformed) {
                _ = try await client.download(assetID: asset.id, to: file, limit: Int64(asset.data.count)) { bytes in
                    written.withLock { $0 += bytes }
                }
            }
            #expect(written.withLock { $0 } == 0)
            #expect(!FileManager.default.fileExists(atPath: file.path))
        }
        // A label alone is refused too: the rule is the head, not the bytes.
        server.clearFaults()
        server.add(.contentEncoding("GZIP"))
        await #expect(throws: RemoteError.malformed) { _ = try await session.data(.serverVersion) }
        // Every request asked for the body as it is.
        let asked = Set(server.requests.map(\.acceptEncoding))
        #expect(asked == [ContentCoding.identity], "\(asked)")
    }

    @Test("An identity answer is read as before: the check, thumbnails and downloads (C23)")
    func identityAnswersRead() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let setup = try await RemoteImportTests.setup(assets: try FakeImmichServer.jpegAssets(count: 1))
            setup.server.add(.contentEncoding("identity"))
            guard case .passed(let info) = await setup.client.check() else {
                Issue.record("The check did not pass")
                return
            }
            #expect(info.ownerID == FakeImmichServer.ownerID)
            let asset = try #require(setup.server.assets.first)
            #expect(try await setup.client.thumbnail(assetID: asset.id) == asset.data)
            let file = root.appending(path: "original.jpg")
            let download = try await setup.client.download(assetID: asset.id, to: file, limit: Int64(asset.data.count)) { _ in }
            #expect(download.byteCount == Int64(asset.data.count))
            #expect(try Data(contentsOf: file) == asset.data)
        }
    }
}
