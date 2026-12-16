//
//  SECClient.swift
//  Snapshot
//
//  The one client of the SEC's APIs for the whole app (spec D2, Logic). It declares the app in its User-Agent and
//  spaces its requests at least 125 ms apart (at most 8 per second, under the SEC's limit of 10).
//

import Foundation

/// Fetches SEC URLs over an injected transport, spaced on an injected clock. Throws `SECError`; a cancellation
/// (`CancellationError` or `URLError.cancelled`) is rethrown as it is.
actor SECClient: SECFetching {

    /// One request: `URLSession.shared.data(for:)` in the app, a fake in tests.
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    /// The declared client name. The developer's contact address is added before any public release (spec D2).
    nonisolated static let userAgent = "Snapshot/1.0 (iOS app; contact: see app settings)"
    nonisolated static let acceptEncoding = "gzip, deflate"
    /// The least time between two request slots.
    nonisolated static let spacing: Duration = .milliseconds(125)

    private let transport: Transport
    private let clock: any Clock<Duration>
    /// The earliest instant the next request may start, on `clock`; nil before the first request.
    private var next: (any InstantProtocol<Duration>)?

    init(transport: @escaping Transport = { try await URLSession.shared.data(for: $0) },
         clock: any Clock<Duration> = ContinuousClock()) {
        self.transport = transport
        self.clock = clock
    }

    func data(from url: URL) async throws -> Data {
        let clock = clock  // a local, so the existential opens for the generic call
        try await waitForSlot(on: clock)
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(Self.acceptEncoding, forHTTPHeaderField: "Accept-Encoding")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport(request)
        } catch let error as URLError {
            throw Self.mapped(error)
        } catch let error as CancellationError {
            throw error
        } catch let error as SECError {
            throw error
        } catch {
            // Only a fake transport throws anything else; URLSession throws URLError.
            throw SECError.badData
        }

        guard let http = response as? HTTPURLResponse else { throw SECError.badData }
        if let error = Self.error(forStatus: http.statusCode) { throw error }
        return data
    }

    /// Reserves this request's slot before the first suspension, then sleeps until it (spec Logic):
    /// `slot = max(next, now)`, `next = slot + 125 ms`. Generic so the clock's own instant type is used.
    private func waitForSlot<C: Clock<Duration>>(on clock: C) async throws {
        let now = clock.now
        let slot: C.Instant
        if let previous = next as? C.Instant {
            slot = max(previous, now)
        } else {
            slot = now
        }
        next = slot.advanced(by: Self.spacing)
        try await clock.sleep(until: slot, tolerance: nil)
    }

    /// The `SECError` of an HTTP status, nil for 2xx.
    nonisolated static func error(forStatus status: Int) -> SECError? {
        switch status {
        case 200...299: nil
        case 404: .notFound
        case 403, 429: .blocked
        default: .http(status)
        }
    }

    /// The error thrown for a transport `URLError`. `.cancelled` is rethrown as it is. The three offline codes give
    /// `.offline`; any other code gives `.http(code)` with the URLError's own negative code (shown as "Couldn't reach
    /// the SEC"), which keeps the cause for the log.
    nonisolated static func mapped(_ error: URLError) -> any Error {
        switch error.code {
        case .cancelled: error
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: SECError.offline
        default: SECError.http(error.errorCode)
        }
    }
}
