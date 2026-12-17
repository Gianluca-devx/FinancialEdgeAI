//
//  ViewsARenderTests.swift
//  SnapshotTests
//
//  The visual check of the views of part A (Welcome, Search, Saved, the state views). Each test renders a content view
//  with its made-up preview data into PNG files, through UIKit (a UIHostingController in a UIWindow of the host app's
//  scene), so Lists, NavigationStacks and ScrollViews draw for real. It runs ONLY when SNAPSHOT_RENDER_DIR is set
//  (TEST_RUNNER_SNAPSHOT_RENDER_DIR=<folder> xcodebuild test ...); otherwise each test returns at once. The files are
//  named <View>-<light|dark|ax5>.png, plus -tall for a long screen drawn 402 x 2400.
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
        try await render(WelcomeView(onGetStarted: {}), name: "Welcome", variants: [.ax5], tall: true)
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
    }

    @Test func edgeStates() async throws {
        for sample in EdgeStateView.PreviewData.states {
            try await render(EdgeStateView.PreviewData.screen(sample.name), name: "Edge\(sample.name)")
        }
    }

    @Test func smallStateViews() async throws {
        try await render(ListStateView.PreviewData.gallery, name: "StateViews")
    }

    // MARK: Rendering

    /// Renders `view` in each variant into `<name>-<variant>.png` (or `<name>-<variant>-tall.png`).
    private func render<Content: View>(_ view: Content, name: String, variants: [Variant] = Variant.allCases,
                                       tall: Bool = false) async throws {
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
            window.layoutIfNeeded()
            // Let SwiftUI and the List settle: a few run-loop turns.
            for _ in 0..<3 {
                try await Task.sleep(for: .milliseconds(150))
                window.layoutIfNeeded()
            }
            let format = UIGraphicsImageRendererFormat()
            format.scale = Self.scale
            format.opaque = true
            let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            window.isHidden = true
            window.rootViewController = nil
            let suffix = tall ? "-tall" : ""
            let url = directory.appending(path: "\(name)-\(variant.rawValue)\(suffix).png")
            let data = try #require(image.pngData())
            try data.write(to: url)
        }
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
