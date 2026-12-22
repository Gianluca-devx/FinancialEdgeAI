//
//  Services.swift
//  Snapshot
//
//  Contracts (spec product-2-snapshot-v1, Step 2): the errors, states and protocols that cross module borders.
//  View models take these protocols in their initializers, so tests and previews use fakes.
//

import Foundation
import Observation

// MARK: - Errors and states

/// An SEC request failed.
nonisolated enum SECError: Error, Equatable, Sendable {
    case offline, notFound, blocked, http(Int), badData
}

/// Opening a company failed before its numbers were ready.
nonisolated enum BuildError: Error, Equatable, Sendable {
    case noAnnualReport
    case foreignFiler(String)
    case unsupportedFiler
    case numbersNotReady
    case network(SECError)
}

/// Whether Apple's on-device model can write the texts right now.
nonisolated enum WriterAvailability: Equatable, Sendable {
    case available
    case unavailable(Reason)

    nonisolated enum Reason: String, Codable, Equatable, Sendable {
        case deviceNotEligible, appleIntelligenceNotEnabled, modelNotReady, other
    }
}

/// A text could not be written.
nonisolated enum SectionWriterError: Error, Equatable, Sendable {
    case contextExceeded, guardrail, refusal, rateLimited, other(String)
}

/// The model's answer as it came, before `SectionLength`.
nonisolated struct RawSection: Equatable, Sendable {
    let text: String
    /// The answer reached the 256-token limit.
    let wasCut: Bool
}

/// The state of the company list.
nonisolated enum DirectoryState: Equatable, Sendable {
    case empty, loading, ready(Date), failed(SECError)
}

/// The judgement of a change, from the metric's direction.
nonisolated enum Tone: Equatable, Sendable { case better, worse, neutral }

// MARK: - Protocols

/// Fetches one SEC URL. Throws `SECError`; a cancellation is rethrown as it is.
nonisolated protocol SECFetching: Sendable {
    func data(from url: URL) async throws -> Data
}

/// Writes one text from the business text. Throws `SectionWriterError`.
nonisolated protocol SectionWriter: Sendable {
    var availability: WriterAvailability { get }
    func write(_ section: SectionLength.Section, from text: String) async throws -> RawSection
}

/// The saved companies.
nonisolated protocol CompanyStoring: Sendable {
    /// The newest saved first; a bad file is skipped.
    func all() async -> [CompanySnapshot]
    func load(cik: Int) async -> CompanySnapshot?
    func save(_ snapshot: CompanySnapshot) async throws
    func delete(cik: Int) async throws
}

/// The steps of opening a company. Every parse runs off the main actor.
nonisolated protocol SnapshotBuilding: Sendable {
    /// Submissions and facts: a snapshot whose texts are nil. Throws `BuildError`.
    func numbers(for listing: CompanyListing) async throws -> CompanySnapshot
    /// The same, telling `progress` the stage reached: `.readingNumbers` once the annual report is found, before the
    /// facts are fetched. The stage line follows it, so "Finding the annual report…" shows while the submissions load.
    func numbers(for listing: CompanyListing,
                 progress: @escaping @Sendable (LoadStage) async -> Void) async throws -> CompanySnapshot
    /// The document and Item 1. Nil when Item 1 is not found. Throws `BuildError`.
    func businessText(for snapshot: CompanySnapshot) async throws -> BusinessText?
    /// The two texts, by spec D5.
    func texts(from business: BusinessText?, writer: any SectionWriter) async -> CompanyTexts
    /// The same, with Apple's model asked for `sections` only; the texts not asked for may be nil. Completing one text
    /// of a saved copy uses it, so the other is not written and thrown away.
    func texts(from business: BusinessText?, writer: any SectionWriter,
               sections: Set<SectionLength.Section>) async -> CompanyTexts
}

extension SnapshotBuilding {
    /// A builder with no per-section step writes both texts.
    func texts(from business: BusinessText?, writer: any SectionWriter,
               sections: Set<SectionLength.Section>) async -> CompanyTexts {
        await texts(from: business, writer: writer)
    }

    /// A builder with no finer steps reports `.readingNumbers` at once.
    func numbers(for listing: CompanyListing,
                 progress: @escaping @Sendable (LoadStage) async -> Void) async throws -> CompanySnapshot {
        await progress(.readingNumbers)
        return try await numbers(for: listing)
    }
}

/// The SEC's company list, cached.
nonisolated protocol CompanyDirectory: Sendable {
    func refresh(online: Bool) async -> DirectoryState
    func state() async -> DirectoryState
    func search(_ query: String, limit: Int) async -> [CompanyListing]
}

/// Whether the phone is online.
@MainActor protocol Connectivity: AnyObject, Observable {
    var isOnline: Bool { get }
}
