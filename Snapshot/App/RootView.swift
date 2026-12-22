//
//  RootView.swift
//  Snapshot
//
//  The app's root (spec, UI and UX): Welcome on first launch, then two tabs, Search and Saved, each with its own
//  NavigationStack. A tab's stack pushes a company's snapshot, its number detail and All numbers (`Route`).
//

import SwiftUI

struct RootView: View {
    /// The UserDefaults key of the Welcome flag: true once "Get started" was tapped.
    nonisolated static let welcomeKey = "snapshot.welcomeSeen"

    private let environment: AppEnvironment

    @AppStorage private var welcomeSeen: Bool
    @State private var navigation: RootNavigation
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(environment: AppEnvironment, tab: AppTab = .search) {
        self.environment = environment
        _welcomeSeen = AppStorage(wrappedValue: false, Self.welcomeKey, store: environment.defaults)
        _navigation = State(initialValue: RootNavigation(tab: tab))
    }

    var body: some View {
        if welcomeSeen {
            tabs
        } else {
            WelcomeView(onGetStarted: {
                withAnimation { welcomeSeen = true }
            })
        }
    }

    private var tabs: some View {
        TabView(selection: $navigation.tab) {
            Tab(AppTab.search.title, systemImage: AppTab.search.systemImage, value: AppTab.search) {
                NavigationStack(path: $navigation.searchPath) {
                    SearchScreen(environment: environment, onOpen: { navigation.searchPath.append($0) })
                        .navigationDestination(for: Route.self) { route in
                            destination(route, open: { navigation.searchPath.append($0) })
                        }
                }
                // A tab's content is hosted apart from the TabView: a text size set above RootView (a cap, or the
                // previews' AX5) reaches it only when passed on.
                .environment(\.dynamicTypeSize, dynamicTypeSize)
            }
            Tab(AppTab.saved.title, systemImage: AppTab.saved.systemImage, value: AppTab.saved) {
                NavigationStack(path: $navigation.savedPath) {
                    LibraryScreen(environment: environment, onOpen: { navigation.savedPath.append($0) },
                                  onSearch: { navigation.showSearch() })
                        .navigationDestination(for: Route.self) { route in
                            destination(route, open: { navigation.savedPath.append($0) })
                        }
                }
                .environment(\.dynamicTypeSize, dynamicTypeSize)
            }
        }
        .tint(Color(Theme.accent))
    }

    @ViewBuilder
    private func destination(_ route: Route, open: @escaping (Route) -> Void) -> some View {
        switch route {
        case .snapshot(let cik, let listing):
            SnapshotScreen(cik: cik, listing: listing, environment: environment, onOpen: open)
        case .metric(let cik, let key):
            MetricDetailScreen(cik: cik, key: key, environment: environment)
        case .allNumbers(let cik):
            AllNumbersScreen(cik: cik, environment: environment, onOpen: open)
        }
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Root · welcome") { RootView(environment: .preview(welcomeSeen: false)) }
#Preview("Root · welcome · dark") { RootView(environment: .preview(welcomeSeen: false)).preferredColorScheme(.dark) }
#Preview("Root · welcome · AX5") { RootView(environment: .preview(welcomeSeen: false)).dynamicTypeSize(.accessibility5) }
#Preview("Root · Search") { RootView(environment: .preview()) }
#Preview("Root · Search · dark") { RootView(environment: .preview()).preferredColorScheme(.dark) }
#Preview("Root · Search · AX5") { RootView(environment: .preview()).dynamicTypeSize(.accessibility5) }
#Preview("Root · Saved") { RootView(environment: .preview(), tab: .saved) }
#Preview("Root · Saved · dark") { RootView(environment: .preview(), tab: .saved).preferredColorScheme(.dark) }
#Preview("Root · Saved · AX5") { RootView(environment: .preview(), tab: .saved).dynamicTypeSize(.accessibility5) }
#Preview("Root · Saved · empty") { RootView(environment: .preview(saved: []), tab: .saved) }
#endif
