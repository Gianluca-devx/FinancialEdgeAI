//
//  LibraryModel.swift
//  Snapshot
//
//  The Saved screen (spec, UI and UX > Saved, and D6 rule 5): one row per saved company, the newest first, read
//  "<name> · Annual report 2025 · saved Dec 16"; swipe to delete through the `BuildCoordinator`; an empty state that
//  points to Search.
//

import Foundation
import Observation

@MainActor @Observable
final class LibraryModel {

    /// A saved company and its row.
    nonisolated struct Row: Equatable, Sendable, Identifiable {
        let company: SavedCompany
        let display: SavedRowDisplay
        var id: Int { company.cik }
    }

    private let library: Library
    private let coordinator: BuildCoordinator
    private let connectivity: any Connectivity
    private let timeZone: TimeZone
    private let now: () -> Date

    /// - Parameters:
    ///   - timeZone: the zone `savedAt` is shown in (the device's; tests pass a fixed one).
    ///   - now: today, to drop the year of a date in the current year.
    init(library: Library, coordinator: BuildCoordinator, connectivity: any Connectivity,
         timeZone: TimeZone = .current, now: @escaping () -> Date = { Date() }) {
        self.library = library
        self.coordinator = coordinator
        self.connectivity = connectivity
        self.timeZone = timeZone
        self.now = now
    }

    /// The newest saved first.
    var rows: [Row] {
        let today = now()
        return library.companies.map {
            Row(company: $0, display: SnapshotPresenter.savedRow(name: $0.name, fiscalYear: $0.fiscalYear,
                                                                 savedAt: $0.savedAt, timeZone: timeZone, now: today))
        }
    }

    var isEmpty: Bool { library.companies.isEmpty }

    /// "3 companies · all available offline"; nil when nothing is saved (the empty state shows instead).
    var summary: String? {
        isEmpty ? nil : Copy.Saved.summary(count: library.companies.count)
    }

    /// The phone is online (saved companies open either way).
    var isOnline: Bool { connectivity.isOnline }

    /// Starts or joins the company's build before the snapshot screen is pushed: it shows the saved copy and
    /// completes it if needed.
    func open(cik: Int) {
        coordinator.open(cik: cik)
    }

    /// Swipe to delete: cancels the company's build, then deletes its file and its row.
    func delete(cik: Int) async {
        await coordinator.delete(cik: cik)
    }

    /// Swipe to delete from a list's offsets (in `rows` order).
    func delete(at offsets: IndexSet) async {
        let current = rows
        for cik in offsets.filter(current.indices.contains).map({ current[$0].company.cik }) {
            await coordinator.delete(cik: cik)
        }
    }
}
