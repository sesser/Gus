import CryptoKit
import Foundation
import os
import PhotoCore

/// A Photos library that exists only in memory (issue #299, R14): `swift
/// test` and every scripted launch publish to it, never to PhotoKit. It
/// keeps every call it gets, a copy of each file handed to it, and can be
/// told the access state, how a request is answered, and how each next add
/// ends (fail, or hold until released), so the job's rules are checked
/// without a person or a prompt.
public final class FakePhotoLibrary: PhotoLibraryDestination, Sendable {
    /// One call, in the order received.
    public enum Call: Hashable, Sendable {
        case status
        case request
        case add(fileName: String)
    }

    /// One add Photos accepted or refused, with what it was handed.
    public struct Add: Sendable {
        public var request: PhotoLibraryAddRequest
        /// The file's bytes when it was handed over (it is removed after).
        public var data: Data
        /// The identifier given, nil when refused, not answered or accepted without one.
        public var identifier: String?

        public var sha256: String {
            SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }
    }

    /// How the next add ends.
    public enum Outcome: Hashable, Sendable {
        case accept
        /// Accepted, but no identifier given (code review C2).
        case acceptWithoutIdentifier
        case fail(PhotoLibraryFailure)
        /// Held until `releaseHeld(failing:)`, as an add Photos is still working on.
        case hold
    }

    private struct State {
        var access: PhotoLibraryAccess
        /// What a request turns `notDetermined` into; nil holds it for `answerRequest`.
        var requestAnswer: PhotoLibraryAccess? = .authorized
        var calls: [Call] = []
        var adds: [Add] = []
        var outcomes: [Outcome] = []
        var nextID = 1
        var heldAdd: CheckedContinuation<Result<String?, PhotoLibraryFailure>, Never>?
        var heldIndex: Int?
        var heldWaiters: [CheckedContinuation<Void, Never>] = []
        var heldRequests: [CheckedContinuation<PhotoLibraryAccess, Never>] = []
        var requestWaiters: [CheckedContinuation<Void, Never>] = []
    }

    private let state: OSAllocatedUnfairLock<State>

    public init(access: PhotoLibraryAccess = .authorized) {
        state = OSAllocatedUnfairLock(initialState: State(access: access))
    }

    // MARK: Setting it up

    public var access: PhotoLibraryAccess {
        get { state.withLock { $0.access } }
        set { state.withLock { $0.access = newValue } }
    }

    /// What a request gives while access is not determined; nil holds each
    /// request until `answerRequest(_:)`, as a prompt left on screen.
    public func setRequestAnswer(_ answer: PhotoLibraryAccess?) {
        state.withLock { $0.requestAnswer = answer }
    }

    /// The next adds end so, in order; adds beyond them succeed.
    public func enqueue(_ outcomes: [Outcome]) {
        state.withLock { $0.outcomes += outcomes }
    }

    /// Answers every held request, as the person answering the prompt.
    public func answerRequest(_ answer: PhotoLibraryAccess) {
        let held = state.withLock { state in
            state.access = answer
            defer { state.heldRequests = [] }
            return state.heldRequests
        }
        for request in held { request.resume(returning: answer) }
    }

    /// Ends the held add: accepted, or refused with `failure`.
    public func releaseHeld(failing failure: PhotoLibraryFailure? = nil) {
        let held = state.withLock { state -> (CheckedContinuation<Result<String?, PhotoLibraryFailure>, Never>, Result<String?, PhotoLibraryFailure>)? in
            guard let continuation = state.heldAdd, let index = state.heldIndex else { return nil }
            state.heldAdd = nil
            state.heldIndex = nil
            if let failure { return (continuation, .failure(failure)) }
            let id = Self.identifier(state.nextID)
            state.nextID += 1
            state.adds[index].identifier = id
            return (continuation, .success(id))
        }
        held.map { $0.0.resume(returning: $0.1) }
    }

    // MARK: Reading it back

    public var calls: [Call] { state.withLock { $0.calls } }
    public var adds: [Add] { state.withLock { $0.adds } }
    public var statusReads: Int { state.withLock { $0.calls.filter { $0 == .status }.count } }
    public var requests: Int { state.withLock { $0.calls.filter { $0 == .request }.count } }
    public var isHolding: Bool { state.withLock { $0.heldAdd != nil } }
    public var isRequestHeld: Bool { state.withLock { !$0.heldRequests.isEmpty } }

    /// Returns once an add is being held (at once if one is).
    public func waitForHeldAdd() async {
        await withCheckedContinuation { continuation in
            let ready = state.withLock { state -> Bool in
                if state.heldAdd != nil { return true }
                state.heldWaiters.append(continuation)
                return false
            }
            if ready { continuation.resume() }
        }
    }

    /// Returns once a request is being held (at once if one is).
    public func waitForHeldRequest() async {
        await withCheckedContinuation { continuation in
            let ready = state.withLock { state -> Bool in
                if !state.heldRequests.isEmpty { return true }
                state.requestWaiters.append(continuation)
                return false
            }
            if ready { continuation.resume() }
        }
    }

    static func identifier(_ number: Int) -> String {
        "FAKE-\(String(format: "%04d", number))/L0/001"
    }

    // MARK: PhotoLibraryDestination

    public func accessStatus() -> PhotoLibraryAccess {
        state.withLock { state in
            state.calls.append(.status)
            return state.access
        }
    }

    public func requestAccess() async -> PhotoLibraryAccess {
        await withCheckedContinuation { continuation in
            let (answer, waiters) = state.withLock { state -> (PhotoLibraryAccess?, [CheckedContinuation<Void, Never>]) in
                state.calls.append(.request)
                guard state.access == .notDetermined else { return (state.access, []) }
                if let answer = state.requestAnswer {
                    state.access = answer
                    return (answer, [])
                }
                state.heldRequests.append(continuation)
                defer { state.requestWaiters = [] }
                return (nil, state.requestWaiters)
            }
            for waiter in waiters { waiter.resume() }
            if let answer { continuation.resume(returning: answer) }
        }
    }

    /// Never ends early for the caller's cancellation, as PhotoKit doesn't (RI-3).
    public func add(_ request: PhotoLibraryAddRequest) async throws(PhotoLibraryFailure) -> String? {
        let data = (try? Data(contentsOf: request.file)) ?? Data()
        let result: Result<String?, PhotoLibraryFailure> = await withCheckedContinuation { continuation in
            let (now, waiters) = state.withLock { state -> (Result<String?, PhotoLibraryFailure>?, [CheckedContinuation<Void, Never>]) in
                state.calls.append(.add(fileName: request.fileName))
                state.adds.append(Add(request: request, data: data, identifier: nil))
                switch state.access {
                case .denied, .notDetermined: return (.failure(.accessDenied), [])
                case .restricted: return (.failure(.accessRestricted), [])
                case .authorized: break
                }
                let outcome = state.outcomes.isEmpty ? nil : state.outcomes.removeFirst()
                switch outcome {
                case .fail(let failure)?:
                    return (.failure(failure), [])
                case .hold?:
                    state.heldAdd = continuation
                    state.heldIndex = state.adds.count - 1
                    defer { state.heldWaiters = [] }
                    return (nil, state.heldWaiters)
                case .acceptWithoutIdentifier?:
                    return (.success(nil), [])
                case .accept?, nil:
                    let id = Self.identifier(state.nextID)
                    state.nextID += 1
                    state.adds[state.adds.count - 1].identifier = id
                    return (.success(id), [])
                }
            }
            for waiter in waiters { waiter.resume() }
            if let now { continuation.resume(returning: now) }
        }
        return try result.get()
    }
}
