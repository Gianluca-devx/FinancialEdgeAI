//
//  LibraryView.swift
//  Snapshot
//
//  The Saved screen's content (spec, UI and UX: Saved, and D6 rule 5; the canvas's Library board without its dropped
//  parts: no sizes, no "Check for new reports", no storage rows). It takes plain values: the rows and the actions. The
//  wiring step's screen view reads the library, wraps this in a NavigationStack and supplies the destination through
//  `onSelect` and the delete through `onDelete` (which goes through the BuildCoordinator).
//

import SwiftUI

struct LibraryContentView: View {

    /// A saved company and its CIK.
    struct Row: Identifiable, Equatable {
        let id: Int
        let display: SavedRowDisplay
    }

    /// The saved companies, newest first (`SnapshotPresenter.savedRow`).
    let rows: [Row]
    /// A row was tapped, with its CIK; it opens the saved copy.
    let onSelect: (Int) -> Void
    /// A row was swiped and deleted, with its CIK.
    let onDelete: (Int) -> Void
    /// The empty state's action: switch to the Search tab.
    let onSearch: () -> Void

    var body: some View {
        Group {
            if rows.isEmpty {
                emptyState
            } else {
                list
            }
        }
        .navigationTitle(Copy.Saved.title)
        .toolbarTitleDisplayMode(.inlineLarge)
        .tint(Color(Theme.accent))
    }

    // MARK: The list

    private var list: some View {
        List {
            Section {
                Text(Copy.Saved.summary(count: rows.count))
                    .font(.subheadline)
                    .foregroundStyle(Color(Theme.neutralText))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            }
            Section {
                ForEach(rows) { row in
                    rowButton(row)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                onDelete(row.id)
                            } label: {
                                Label(Copy.Saved.delete, systemImage: "trash")
                            }
                            // The system red of a destructive action: the accent tint set on the screen and the tabs
                            // would otherwise turn it into a blue button like the harmless ones.
                            .tint(.red)
                        }
                }
            } header: {
                // The canvas's secondary colour, which keeps 4.5:1 (the system header grey does not).
                Text(Copy.Search.resultsHeading)
                    .foregroundStyle(Color(Theme.neutralText))
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .contentMargins(.top, 0, for: .scrollContent)
    }

    /// One saved company: the name, "Annual report 2025 · saved Dec 16", and a disclosure chevron.
    private func rowButton(_ row: Row) -> some View {
        Button {
            onSelect(row.id)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.display.title)
                        .font(.body)
                        .foregroundStyle(Color.primary)
                    Text(row.display.subtitle)
                        .font(.footnote)
                        .foregroundStyle(Color(Theme.neutralText))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(.tertiaryLabel))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(row.display.accessibilityLabel)
    }

    // MARK: The empty state

    /// No saved company yet: it points to Search.
    private var emptyState: some View {
        ScrollView {
            ContentUnavailableView {
                Label(Copy.Saved.emptyTitle, systemImage: "bookmark")
            } description: {
                Text(Copy.Saved.emptyMessage)
                    .foregroundStyle(Color(Theme.neutralText))
            } actions: {
                Button(action: onSearch) {
                    Label(Copy.Saved.emptyAction, systemImage: "magnifyingglass")
                        .font(.headline)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(Theme.prominentFill))
            }
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .background(Color(.systemGroupedBackground))
    }
}

// MARK: - Previews

#if DEBUG
extension LibraryContentView {
    /// Made-up saved companies for the previews and the render test (the canvas's fictional companies, CIKs from
    /// 9,900,101), with dates in America/Los_Angeles and a fixed "now".
    enum PreviewData {
        static let timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .gmt
        /// Dec 17, 2026, 12:00 in Los Angeles.
        static let now = Date(timeIntervalSince1970: 1_797_537_600)

        static let rows: [Row] = [
            row(9_900_101, "Northvale Instruments", savedAt: 1_797_357_600),   // Dec 15, 2026
            row(9_900_106, "Larkspur Software", savedAt: 1_795_888_800),       // Nov 28, 2026
            row(9_900_107, "Pinecrest Utilities", savedAt: 1_791_046_800),     // Oct 3, 2026
            row(9_900_108, "Quillon Health", savedAt: 1_765_908_000, fiscalYear: 2024),  // Dec 16, 2025
        ]

        private static func row(_ cik: Int, _ name: String, savedAt seconds: TimeInterval,
                                fiscalYear: Int = 2025) -> Row {
            Row(id: cik, display: SnapshotPresenter.savedRow(name: name, fiscalYear: fiscalYear,
                                                             savedAt: Date(timeIntervalSince1970: seconds),
                                                             timeZone: timeZone, now: now))
        }

        /// The screen inside a NavigationStack, with rows or empty.
        static func screen(empty: Bool) -> some View {
            NavigationStack {
                LibraryContentView(rows: empty ? [] : rows, onSelect: { _ in }, onDelete: { _ in }, onSearch: {})
            }
        }
    }
}

#Preview("Saved") { LibraryContentView.PreviewData.screen(empty: false) }
#Preview("Saved · dark") { LibraryContentView.PreviewData.screen(empty: false).preferredColorScheme(.dark) }
#Preview("Saved · AX5") { LibraryContentView.PreviewData.screen(empty: false).dynamicTypeSize(.accessibility5) }
#Preview("Saved · empty") { LibraryContentView.PreviewData.screen(empty: true) }
#Preview("Saved · empty · dark") { LibraryContentView.PreviewData.screen(empty: true).preferredColorScheme(.dark) }
#Preview("Saved · empty · AX5") { LibraryContentView.PreviewData.screen(empty: true).dynamicTypeSize(.accessibility5) }
#endif
