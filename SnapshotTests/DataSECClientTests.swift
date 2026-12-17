//
//  DataSECClientTests.swift
//  SnapshotTests
//
//  SECClient (spec D2, Logic, Tests > SECClient): the headers, the status and URLError mapping, cancellation, and the
//  125 ms spacing measured on a test clock. The transport is a fake; nothing touches the network.
//

import Foundation
@testable import Snapshot
import Synchronization
import Testing

@Suite("Data: SECClient")
struct DataSECClientTests {

    // MARK: - Test doubles

    /// A clock that never waits: `sleep(until:)` records the deadline, moves `now` forward to it, and yields, so other
    /// callers run in between (a client that reserved its slot after suspending would hand out the same slot twice).
    final class TestClock: Clock, Sendable {
        typealias Duration = Swift.Duration

        struct Instant: InstantProtocol {
            typealias Duration = Swift.Duration

            var offset: Duration
            func advanced(by duration: Duration) -> Instant { Instant(offset: offset + duration) }
            func duration(to other: Instant) -> Duration { other.offset - offset }
            static func < (lhs: Instant, rhs: Instant) -> Bool { lhs.offset < rhs.offset }
        }

        private struct State {
            var now = Instant(offset: .zero)
            var deadlines: [Instant] = []
        }

        private let state = Mutex(State())

        var now: Instant { state.withLock { $0.now } }
        var minimumResolution: Duration { .zero }
        /// Every deadline passed to `sleep(until:)`, in call order.
        var deadlines: [Instant] { state.withLock { $0.deadlines } }

        func advance(by duration: Duration) {
            state.withLock { $0.now = $0.now.advanced(by: duration) }
        }

        func sleep(until deadline: Instant, tolerance: Duration?) async throws {
            try Task.checkCancellation()
            state.withLock { state in
                state.deadlines.append(deadline)
                if state.now < deadline { state.now = deadline }
            }
            await Task.yield()
        }
    }

    /// Records the requests a fake transport receives.
    final class Recorder: Sendable {
        private let storage = Mutex<[URLRequest]>([])
        var requests: [URLRequest] { storage.withLock { $0 } }
        func record(_ request: URLRequest) { storage.withLock { $0.append(request) } }
    }

    static let url = SECEndpoints.submissions(cik: 9900101)
    static let body = Data(#"{"name":"Northvale Instruments, Inc."}"#.utf8)

    /// A transport that answers every request with `status` and `body`.
    static func answering(_ status: Int, body: Data = body, recorder: Recorder = Recorder()) -> SECClient.Transport {
        { request in
            recorder.record(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                           headerFields: nil)!
            return (body, response)
        }
    }

    /// A transport that always throws `error`.
    static func throwing(_ error: any Error, recorder: Recorder = Recorder()) -> SECClient.Transport {
        { request in
            recorder.record(request)
            throw error
        }
    }

    /// The error `client.data(from:)` throws, or nil when it returns.
    static func thrownError(_ client: SECClient) async -> (any Error)? {
        do {
            _ = try await client.data(from: url)
            return nil
        } catch {
            return error
        }
    }

    // MARK: - Headers and success

    @Test("Every request declares the User-Agent and Accept-Encoding, and a 200 returns the body")
    func headers() async throws {
        let recorder = Recorder()
        let client = SECClient(transport: Self.answering(200, recorder: recorder), clock: TestClock())
        let data = try await client.data(from: Self.url)
        #expect(data == Self.body)

        let request = try #require(recorder.requests.first)
        #expect(request.url == Self.url)
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "Snapshot/1.0 (iOS app; contact: see app settings)")
        #expect(request.value(forHTTPHeaderField: "User-Agent") == SECClient.userAgent)
        #expect(request.value(forHTTPHeaderField: "Accept-Encoding") == "gzip, deflate")
    }

    @Test("Any 2xx status returns the body", arguments: [200, 203, 299])
    func success(status: Int) async throws {
        let client = SECClient(transport: Self.answering(status), clock: TestClock())
        #expect(try await client.data(from: Self.url) == Self.body)
    }

    // MARK: - Status mapping

    @Test("HTTP statuses map to SECError", arguments: [
        (404, SECError.notFound), (403, .blocked), (429, .blocked), (500, .http(500)), (503, .http(503)),
        (301, .http(301)), (400, .http(400)),
    ])
    func statuses(status: Int, expected: SECError) async {
        let client = SECClient(transport: Self.answering(status), clock: TestClock())
        let error = await Self.thrownError(client)
        #expect(error as? SECError == expected)
    }

    @Test("A response that is not HTTP is bad data")
    func notHTTP() async {
        let client = SECClient(transport: { request in
            (Data(), URLResponse(url: request.url!, mimeType: nil, expectedContentLength: 0, textEncodingName: nil))
        }, clock: TestClock())
        #expect(await Self.thrownError(client) as? SECError == .badData)
    }

    // MARK: - URLError mapping

    @Test("The offline URLError codes map to .offline",
          arguments: [URLError.Code.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed])
    func offline(code: URLError.Code) async {
        let client = SECClient(transport: Self.throwing(URLError(code)), clock: TestClock())
        #expect(await Self.thrownError(client) as? SECError == .offline)
    }

    @Test("Another URLError maps to .http with its own negative code", arguments: [
        URLError.Code.timedOut, .cannotFindHost, .secureConnectionFailed,
    ])
    func otherURLError(code: URLError.Code) async {
        let client = SECClient(transport: Self.throwing(URLError(code)), clock: TestClock())
        let error = await Self.thrownError(client) as? SECError
        #expect(error == .http(code.rawValue))
        #expect(code.rawValue < 0)
    }

    @Test("A non-URL transport error is bad data, and a thrown SECError passes through")
    func otherErrors() async {
        struct Unexpected: Error {}
        let unexpected = SECClient(transport: Self.throwing(Unexpected()), clock: TestClock())
        #expect(await Self.thrownError(unexpected) as? SECError == .badData)
        let blocked = SECClient(transport: Self.throwing(SECError.blocked), clock: TestClock())
        #expect(await Self.thrownError(blocked) as? SECError == .blocked)
    }

    // MARK: - Cancellation

    @Test("URLError.cancelled is rethrown as it is")
    func urlCancelled() async {
        let client = SECClient(transport: Self.throwing(URLError(.cancelled)), clock: TestClock())
        let error = await Self.thrownError(client)
        #expect((error as? URLError)?.code == .cancelled)
        #expect(!(error is SECError))
    }

    @Test("A CancellationError from the transport is rethrown as it is")
    func cancellationFromTransport() async {
        let client = SECClient(transport: Self.throwing(CancellationError()), clock: TestClock())
        #expect(await Self.thrownError(client) is CancellationError)
    }

    @Test("A cancelled task stops while waiting for its slot, before the transport is called")
    func cancelledWhileWaiting() async {
        let recorder = Recorder()
        let client = SECClient(transport: Self.answering(200, recorder: recorder), clock: TestClock())
        let task = Task<Data, any Error> {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await client.data(from: Self.url)
        }
        let result = await task.result
        #expect(throws: CancellationError.self) { try result.get() }
        #expect(recorder.requests.isEmpty)
    }

    // MARK: - Spacing

    @Test("Five concurrent calls get slots at least 125 ms apart on the clock")
    func spacing() async throws {
        let clock = TestClock()
        let recorder = Recorder()
        let client = SECClient(transport: Self.answering(200, recorder: recorder), clock: clock)
        try await withThrowingTaskGroup(of: Data.self) { group in
            for cik in 1...5 {
                group.addTask { try await client.data(from: SECEndpoints.companyFacts(cik: 9900100 + cik)) }
            }
            for try await data in group { #expect(data == Self.body) }
        }

        #expect(recorder.requests.count == 5)
        let slots = clock.deadlines.map(\.offset).sorted()
        #expect(slots.count == 5)
        #expect(slots.first == .zero)
        for (earlier, later) in zip(slots, slots.dropFirst()) {
            #expect(later - earlier >= .milliseconds(125))
        }
        #expect(slots == (0..<5).map { Duration.milliseconds(125) * $0 })
    }

    @Test("After a pause the next slot is now, with no extra wait")
    func slotAfterPause() async throws {
        let clock = TestClock()
        let client = SECClient(transport: Self.answering(200), clock: clock)
        _ = try await client.data(from: Self.url)
        clock.advance(by: .seconds(1))
        _ = try await client.data(from: Self.url)
        _ = try await client.data(from: Self.url)
        #expect(clock.deadlines.map(\.offset) == [.zero, .seconds(1), .milliseconds(1125)])
    }
}
