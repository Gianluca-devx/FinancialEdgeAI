//
//  ViewsARenderTests.swift
//  SnapshotTests
//
//  The visual check of the views of part A (Welcome, Search, Saved, the state views). Each test renders a content view
//  with its made-up preview data into PNG files, through UIKit (a UIHostingController in a UIWindow of the host app's
//  scene), so Lists, NavigationStacks and ScrollViews draw for real. It runs ONLY when SNAPSHOT_RENDER_DIR is set
//  (TEST_RUNNER_SNAPSHOT_RENDER_DIR=<folder> xcodebuild test ...); otherwise each test returns at once. The files are
//  named <View>-<light|dark|ax5>.png, plus -tall for a long screen drawn 402 x 2400 and -end for one scrolled to its
//  end.
//
//  The contrast suite at the end always runs: the prominent button fill of these views keeps a white label readable.
//

import SwiftUI
import Testing
import UIKit
@testable import Snapshot

@MainActor
@Suite("Views A render (SNAPSHOT_RENDER_DIR only)")
struct ViewsARenderTests {

    enum Variant: String, CaseIterable {
        case light, dark, ax5
    }

    /// An iPhone 17 screen, in points.
    static let screenSize = CGSize(width: 402, height: 874)
    static let tallSize = CGSize(width: 402, height: 2400)

    static var outputDirectory: URL? {
        guard let path = ProcessInfo.processInfo.environment["SNAPSHOT_RENDER_DIR"], !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// The pixel scale of the PNGs (SNAPSHOT_RENDER_SCALE, default 1).
    static var scale: CGFloat {
        ProcessInfo.processInfo.environment["SNAPSHOT_RENDER_SCALE"].flatMap(Double.init).map { CGFloat($0) } ?? 1
    }

    // MARK: The screens

    @Test func welcome() async throws {
        try await render(WelcomeView(onGetStarted: {}), name: "Welcome")
        try await render(WelcomeView(onGetStarted: {}), name: "Welcome", variants: [.ax5], tall: true, end: true)
    }

    @Test func search() async throws {
        for sample in SearchContentView.PreviewData.Sample.allCases {
            try await render(SearchContentView.PreviewData.screen(sample), name: "Search\(sample.rawValue)")
        }
        try await render(SearchContentView.PreviewData.screen(.results), name: "SearchResults", variants: [.ax5],
                         tall: true)
    }

    @Test func library() async throws {
        try await render(LibraryContentView.PreviewData.screen(empty: false), name: "Library")
        try await render(LibraryContentView.PreviewData.screen(empty: true), name: "LibraryEmpty")
        try await render(LibraryContentView.PreviewData.screen(empty: false), name: "Library", variants: [.ax5],
                         tall: true)
        try await render(LibraryContentView.PreviewData.screen(empty: true), name: "LibraryEmpty", variants: [.ax5],
                         end: true)
    }

    @Test func edgeStates() async throws {
        for sample in EdgeStateView.PreviewData.states {
            try await render(EdgeStateView.PreviewData.screen(sample.name), name: "Edge\(sample.name)")
        }
        try await render(EdgeStateView.PreviewData.screen("Offline"), name: "EdgeOffline", variants: [.ax5],
                         end: true)
        try await render(EdgeStateView.PreviewData.gallery, name: "EdgeGallery", variants: [.light, .dark],
                         tall: true)
    }

    @Test func smallStateViews() async throws {
        try await render(ListStateView.PreviewData.gallery, name: "StateViews")
    }

    // MARK: Rendering

    /// Renders `view` in each variant into `<name>-<variant>.png`; `tall` draws it 402 x 2400 into
    /// `<name>-<variant>-tall.png`, and `end` also draws it scrolled to the end of its main scroll view into
    /// `<name>-<variant>[-tall]-end.png`. A window taller than about 2,730 points draws black on a 3x simulator (the
    /// 8,192-pixel texture limit), so content longer than 2400 points is checked with `end`.
    private func render<Content: View>(_ view: Content, name: String, variants: [Variant] = Variant.allCases,
                                       tall: Bool = false, end: Bool = false) async throws {
        guard let directory = Self.outputDirectory else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            Issue.record("The host app has no connected window scene")
            return
        }
        let size = tall ? Self.tallSize : Self.screenSize
        for variant in variants {
            let root = view.environment(\.dynamicTypeSize, variant == .ax5 ? .accessibility5 : .large)
            let host = UIHostingController(rootView: root)
            host.traitOverrides.preferredContentSizeCategory =
                variant == .ax5 ? .accessibilityExtraExtraExtraLarge : .large
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: size)
            window.overrideUserInterfaceStyle = variant == .dark ? .dark : .light
            window.rootViewController = host
            window.isHidden = false
            try await settle(window)
            let base = "\(name)-\(variant.rawValue)\(tall ? "-tall" : "")"
            try write(image(of: window), to: directory.appending(path: "\(base).png"))
            if end {
                let scrollView = try #require(Self.mainScrollView(in: window), "\(base): no scroll view")
                let insets = scrollView.adjustedContentInset
                let bottom = scrollView.contentSize.height + insets.bottom - scrollView.bounds.height
                scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: max(-insets.top, bottom)),
                                            animated: false)
                try await settle(window)
                try write(image(of: window), to: directory.appending(path: "\(base)-end.png"))
            }
            window.isHidden = true
            window.rootViewController = nil
        }
    }

    /// A few run-loop turns, so SwiftUI and the List settle.
    private func settle(_ window: UIWindow) async throws {
        window.layoutIfNeeded()
        for _ in 0..<3 {
            try await Task.sleep(for: .milliseconds(150))
            window.layoutIfNeeded()
        }
    }

    private func image(of window: UIWindow) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = Self.scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    private func write(_ image: UIImage, to url: URL) throws {
        try #require(image.pngData()).write(to: url)
    }

    /// The scroll view with the most content beyond its bounds (the screen's own, not a text field's).
    private static func mainScrollView(in view: UIView) -> UIScrollView? {
        var best: (view: UIScrollView, overflow: CGFloat)?
        var stack: [UIView] = [view]
        while let next = stack.popLast() {
            if let scrollView = next as? UIScrollView {
                let overflow = scrollView.contentSize.height - scrollView.bounds.height
                if overflow > (best?.overflow ?? -.infinity) { best = (scrollView, overflow) }
            }
            stack.append(contentsOf: next.subviews)
        }
        return best?.view
    }
}

// MARK: - Contrast of the prominent buttons

@Suite("Views A contrast")
struct ViewsAContrastTests {

    @Test("A white label on the prominent button fill keeps 4.5:1", arguments: Appearance.allCases)
    func whiteOnProminentFill(_ appearance: Appearance) {
        let fill = EdgeStateView.prominentButtonTint.resolved(appearance)
        let ratio = Theme.contrastRatio(RGBColor(0xFFFFFF), fill)
        #expect(ratio >= Theme.textMinimum, "\(appearance): \(ratio)")
    }

    @Test("The dark accent alone would fail with a white label (why the fill exists)")
    func darkAccentFailsWithWhite() {
        #expect(Theme.contrastRatio(RGBColor(0xFFFFFF), Theme.accent.resolved(.dark)) < Theme.textMinimum)
    }
}

// MARK: - The edge states built from a build error

@MainActor
@Suite("Views A edge states")
struct ViewsAEdgeStateTests {

    nonisolated static let errors: [BuildError] = [
        .noAnnualReport, .foreignFiler("20-F"), .unsupportedFiler, .numbersNotReady,
        .network(.offline), .network(.blocked), .network(.notFound), .network(.http(500)), .network(.badData),
    ]

    @Test("Each error gives its copy, and only the offline one the saved-companies line", arguments: errors)
    func copyAndFootnote(_ error: BuildError) {
        let view = EdgeStateView(error: error, companyName: "Northvale Instruments", savedCount: 3, onAction: {})
        #expect(view.state == Copy.Edge.state(for: error, companyName: "Northvale Instruments"))
        if error == .network(.offline) {
            #expect(view.footnote == "Your 3 saved companies still work offline.")
            #expect(view.state.action == .ok)
        } else {
            #expect(view.footnote == nil)
        }
    }

    @Test("Retry only where the spec gives it", arguments: errors)
    func retry(_ error: BuildError) {
        let view = EdgeStateView(error: error, companyName: "Northvale Instruments", onAction: {})
        let retries: Bool = switch error {
        case .numbersNotReady, .network(.blocked), .network(.notFound), .network(.http), .network(.badData): true
        default: false
        }
        #expect((view.state.action == .retry) == retries)
    }

    @Test("The symbol from the copy matches the symbol from the error", arguments: errors)
    func symbols(_ error: BuildError) {
        let view = EdgeStateView(error: error, companyName: "Northvale Instruments", onAction: {})
        #expect(EdgeStateView.symbol(for: view.state) == view.systemImage)
    }

    @Test func offlineWithNothingSaved() {
        let view = EdgeStateView(offlineCompanyName: "Northvale Instruments", savedCount: 0, onAction: {})
        #expect(view.state == Copy.Edge.offline(companyName: "Northvale Instruments"))
        #expect(view.footnote == nil)
        #expect(view.systemImage == "wifi.slash")
    }
}
