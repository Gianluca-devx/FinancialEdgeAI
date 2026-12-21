//
//  ViewsBRenderTests.swift
//  SnapshotTests
//
//  Renders the snapshot, number detail and All numbers content views with made-up data into PNG files, in light,
//  dark and accessibility5, for a visual check. Runs only when SNAPSHOT_RENDER_DIR is set (pass it to xcodebuild as
//  TEST_RUNNER_SNAPSHOT_RENDER_DIR); otherwise every test returns at once.
//
//  The views go through UIKit for real: a UIHostingController in a UIWindow of the test host's scene, sized to an
//  iPhone 17 screen (402 x 874 points). A long screen is also rendered tall and cut into pages.
//

import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Snapshot

@MainActor
@Suite("Views B render (only with SNAPSHOT_RENDER_DIR)", .serialized)
struct ViewsBRenderTests {

    nonisolated enum Variant: String, CaseIterable, Sendable {
        case light, dark, ax5
        /// The largest size before the accessibility sizes, where layouts still use two columns.
        case xxxl

        /// The variants every view is rendered in.
        static let standard: [Variant] = [.light, .dark, .ax5]

        var dynamicTypeSize: DynamicTypeSize {
            switch self {
            case .ax5: .accessibility5
            case .xxxl: .xxxLarge
            case .light, .dark: .large
            }
        }
    }

    static let directory: URL? = {
        guard let path = ProcessInfo.processInfo.environment["SNAPSHOT_RENDER_DIR"], !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }()

    static let screen = CGSize(width: 402, height: 874)
    /// Heights for a whole long screen; accessibility5 needs far more room.
    static let tallHeights: [Variant: CGFloat] = [.light: 2_400, .dark: 2_400, .ax5: 9_600, .xxxl: 3_600]
    static let pageHeight: CGFloat = 1_200

    // MARK: - Snapshot

    @Test func snapshotScreen() async throws {
        try await render("SnapshotContentView") {
            NavigationStack { SnapshotContentView(display: PreviewSamples.display()) }
        }
        try await renderTall("SnapshotContentViewTall") {
            NavigationStack { SnapshotContentView(display: PreviewSamples.display()) }
        }
    }

    @Test func snapshotLoading() async throws {
        try await render("SnapshotContentViewLoading") {
            NavigationStack {
                SnapshotContentView(display: PreviewSamples.loadingDisplay, stageText: PreviewSamples.loadingStage)
            }
        }
    }

    @Test func snapshotMissingNumbers() async throws {
        try await renderTall("SnapshotContentViewQuillon", variants: [.light, .ax5]) {
            NavigationStack { SnapshotContentView(display: PreviewSamples.quillonDisplay) }
        }
    }

    @Test func snapshotScrolled() async throws {
        try await render("SnapshotContentViewScrolled", variants: [.light, .dark]) {
            NavigationStack {
                SnapshotContentView(display: PreviewSamples.display())
                    .defaultScrollAnchor(.bottom)
            }
        }
    }

    @Test func snapshotLargestStandardSize() async throws {
        try await renderTall("SnapshotContentViewQuillon", variants: [.xxxl]) {
            NavigationStack { SnapshotContentView(display: PreviewSamples.quillonDisplay) }
        }
    }

    /// A long word in the company name steps down a text style at accessibility5 instead of breaking.
    @Test func snapshotLongName() async throws {
        try await render("SnapshotContentViewLongName", variants: [.light, .ax5]) {
            NavigationStack { SnapshotContentView(display: PreviewSamples.longNameDisplay) }
        }
    }

    @Test func snapshotBanner() async throws {
        try await render("SnapshotContentViewBanner", variants: [.light, .dark]) {
            NavigationStack {
                SnapshotContentView(display: PreviewSamples.display(),
                                    bannerMessage: Copy.SnapshotScreen.refreshFailed)
            }
        }
    }

    // MARK: - Cards

    @Test func sectionCards() async throws {
        try await renderTall("SectionCardView", heights: [.light: 3_600, .dark: 3_600, .ax5: 13_200]) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    ForEach(PreviewSamples.TextState.allCases, id: \.self) { state in
                        SectionCardView(card: PreviewSamples.sectionCard(state, section: .overview))
                        SectionCardView(card: PreviewSamples.sectionCard(state, section: .business))
                    }
                }
                .padding(16)
            }
            .background(Color(Theme.groupedBackground))
        }
    }

    @Test func metricCards() async throws {
        try await renderTall("MetricCardView") {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(PreviewSamples.northvaleKeyCards + PreviewSamples.quillonKeyCards,
                            id: \.accessibilityLabel) { card in
                        MetricCardView(card: card)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(MetricKey.allCases, id: \.self) { key in
                            if let pill = PreviewSamples.row(key).change {
                                ChangePillView(pill: pill)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16)
            }
            .background(Color(Theme.groupedBackground))
        }
    }

    // MARK: - Number detail

    @Test func detailRevenue() async throws {
        try await render("MetricDetailContentView", variants: Variant.allCases) { detail(.revenue) }
        try await renderTall("MetricDetailContentViewTall", variants: [.ax5]) { detail(.revenue) }
    }

    @Test func detailNegativeYear() async throws {
        try await render("MetricDetailContentViewNegative") { detail(.netIncome) }
    }

    @Test func detailOtherCases() async throws {
        try await render("MetricDetailContentViewBreak", variants: [.light]) { detail(.epsDiluted) }
        try await render("MetricDetailContentViewMissingYear", variants: [.light, .ax5]) { detail(.operatingCashFlow) }
        try await render("MetricDetailContentViewNoPrior", variants: [.light]) { detail(.operatingMargin) }
        try await render("MetricDetailContentViewRevised", variants: [.light]) { detail(.shareholdersEquity) }
        // The stacked source rows at accessibility5: a revised date and a period, each kept whole.
        try await renderTall("MetricDetailContentViewRevisedTall", variants: [.ax5]) { detail(.shareholdersEquity) }
        try await render("MetricDetailContentViewNeutral", variants: [.dark]) { detail(.cash) }
        try await render("MetricDetailContentViewFreeCashFlow", variants: [.light]) { detail(.freeCashFlow) }
    }

    /// The detail pushed on the snapshot, as the wiring step will do: the back button carries the company name.
    @Test func detailPushed() async throws {
        try await render("MetricDetailContentViewPushed", variants: [.light, .dark]) {
            NavigationStack(path: .constant([MetricKey.revenue])) {
                SnapshotContentView(display: PreviewSamples.display())
                    .navigationDestination(for: MetricKey.self) { key in
                        MetricDetailContentView(display: PreviewSamples.detail(key))
                    }
            }
        }
    }

    @Test func detailMissing() async throws {
        try await render("MetricDetailContentViewMissing") {
            NavigationStack {
                MetricDetailContentView(display: PreviewSamples.detail(.debtToEquity, in: PreviewSamples.quillon))
            }
        }
    }

    private func detail(_ key: MetricKey) -> some View {
        NavigationStack { MetricDetailContentView(display: PreviewSamples.detail(key)) }
    }

    // MARK: - All numbers

    @Test func allNumbers() async throws {
        try await render("AllNumbersContentView") {
            NavigationStack { AllNumbersContentView(groups: PreviewSamples.allNumbers) }
        }
        try await renderTall("AllNumbersContentViewTall") {
            NavigationStack { AllNumbersContentView(groups: PreviewSamples.allNumbers) }
        }
        try await render("AllNumbersContentViewQuillon", variants: [.light, .xxxl]) {
            NavigationStack { AllNumbersContentView(groups: PreviewSamples.quillonAllNumbers) }
        }
    }

    // MARK: - Rendering

    /// Renders the view at the iPhone 17 screen size, one PNG per variant: <name>-<variant>.png.
    private func render<Content: View>(_ name: String, variants: [Variant] = Variant.standard,
                                       @ViewBuilder _ content: () -> Content) async throws {
        guard let directory = Self.directory else { return }
        for variant in variants {
            let image = try await snapshot(content(), variant: variant, size: Self.screen, scale: 2)
            try write(image, to: directory.appending(path: "\(name)-\(variant.rawValue).png"))
        }
    }

    /// Renders the whole of a long screen as pages of 402 x 1,200 points: <name>-<variant>-p<n>.png. The view is laid
    /// out at the full height and shifted up one page at a time, since one very tall window renders black.
    private func renderTall<Content: View>(_ name: String, variants: [Variant] = Variant.standard,
                                           heights: [Variant: CGFloat] = [:],
                                           @ViewBuilder _ content: () -> Content) async throws {
        guard let directory = Self.directory else { return }
        let width = Self.screen.width
        for variant in variants {
            let height = heights[variant] ?? Self.tallHeights[variant] ?? 2_400
            let pages = Int((height / Self.pageHeight).rounded(.up))
            for page in 0..<pages {
                let paged = content()
                    .frame(width: width, height: height)
                    .offset(y: -CGFloat(page) * Self.pageHeight)
                    .frame(width: width, height: Self.pageHeight, alignment: .top)
                    .clipped()
                    .ignoresSafeArea()
                let image = try await snapshot(paged, variant: variant,
                                               size: CGSize(width: width, height: Self.pageHeight), scale: 1)
                try write(image, to: directory.appending(path: "\(name)-\(variant.rawValue)-p\(page + 1).png"))
            }
        }
    }

    private func snapshot<Content: View>(_ content: Content, variant: Variant, size: CGSize,
                                         scale: CGFloat) async throws -> UIImage {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let root = content.environment(\.dynamicTypeSize, variant.dynamicTypeSize)
        let controller = UIHostingController(rootView: root)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.overrideUserInterfaceStyle = variant == .dark ? .dark : .light
        window.rootViewController = controller
        window.isHidden = false
        controller.view.frame = window.bounds
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(500))
        controller.view.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            window.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: true)
        }
        window.isHidden = true
        window.rootViewController = nil
        return image
    }

    private func write(_ image: UIImage, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try #require(image.pngData()).write(to: url)
    }
}

// MARK: - Values kept whole

/// The invisible marks that keep a value on one line: always on in the views, so tested in every run.
@Suite("Views B, values kept whole")
struct ViewsBWholeNumbersTests {

    static let joiner = "\u{2060}"
    static let space = "\u{00A0}"

    static func visible(_ text: String) -> String {
        text.replacingOccurrences(of: joiner, with: "").replacingOccurrences(of: space, with: " ")
    }

    @Test func signsStayOnTheirNumbers() {
        #expect(MetricCardView.keepingNumbersWhole("\u{2212}$0.12") == "\u{2212}\(Self.joiner)$0.12")
        #expect(MetricCardView.keepingNumbersWhole("+9.1%") == "+\(Self.joiner)9.1%")
        #expect(MetricCardView.keepingNumbersWhole("+1.2 pts") == "+\(Self.joiner)1.2\(Self.space)pts")
    }

    @Test func datesAndFormsStayWhole() {
        let revised = MetricCardView.keepingNumbersWhole("Revised in Form 10-K/A filed Mar 3, 2026")
        #expect(revised == "Revised in Form\(Self.space)10-\(Self.joiner)K/A filed Mar\(Self.space)3,\(Self.space)2026")
        let period = MetricCardView.keepingNumbersWhole("Sep 29, 2024 \u{2013} Sep 27, 2025")
        // The en dash stays on the first date's line, so it never stands alone on a line.
        #expect(period
                == "Sep\(Self.space)29,\(Self.space)2024\(Self.space)\u{2013} Sep\(Self.space)27,\(Self.space)2025")
    }

    @Test func otherSpacesStayBreakable() {
        #expect(MetricCardView.keepingNumbersWhole("fiscal year 2025") == "fiscal year 2025")
        #expect(MetricCardView.keepingNumbersWhole("Computed \u{00B7} 2024: 1.12") == "Computed \u{00B7} 2024: 1.12")
        #expect(MetricCardView.keepingNumbersWhole("") == "")
    }

    @Test(arguments: [
        "+$351M (+9.1%) vs 2024", "Revised in Form 10-K/A filed Mar 3, 2026", "On Sep 27, 2025", "\u{2212}0.09",
        "Computed from operating income $589,400,000 and revenue $4,210,000,000",
        "Annual report 2025 \u{00B7} filed Feb 24, 2026",
    ])
    func onlyInvisibleMarksAreAdded(_ text: String) {
        #expect(Self.visible(MetricCardView.keepingNumbersWhole(text)) == text)
    }
}
