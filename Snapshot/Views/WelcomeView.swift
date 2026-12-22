//
//  WelcomeView.swift
//  Snapshot
//
//  The first-launch screen (spec, UI and UX: Welcome; the canvas's Welcome board, with the spec's privacy line): the
//  app's icon, "Snapshot", the title and subtitle, three feature lines, the Apple Intelligence card and "Get started".
//  It scrolls at every size. RootView shows it once (`@AppStorage`) and calls `onGetStarted`.
//

import SwiftUI

struct WelcomeView: View {
    let onGetStarted: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var markSize = 64
    @ScaledMetric(relativeTo: .title3) private var featureIconSize = 44

    /// The SF Symbols of the three feature lines, in the order of `Copy.Welcome.features` (one each, tested).
    static let featureSymbols = ["chart.bar", "arrow.down.to.line", "lock"]
    /// The Apple Intelligence card's symbol.
    static let appleIntelligenceSymbol = "iphone"
    /// The app's mark: an image set holding a copy of the app icon (an app icon asset cannot be loaded as an Image).
    static let markImageName = "WelcomeMark"
    /// The corner radius of the mark as a share of its side, close to the system's icon shape.
    static let markCornerRatio: CGFloat = 0.225

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    features
                        .padding(.top, 28)
                    Spacer(minLength: 28)
                    appleIntelligenceCard
                    getStartedButton
                        .padding(.top, 16)
                }
                .padding(.horizontal, 24)
                .padding(.top, 24)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color(.systemBackground))
        .tint(Color(Theme.accent))
    }

    // MARK: Parts

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(Self.markImageName)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .frame(width: markSize, height: markSize)
                .background(Color(Theme.prominentFill))
                .clipShape(RoundedRectangle(cornerRadius: markSize * Self.markCornerRatio, style: .continuous))
                .accessibilityHidden(true)
            Text(Copy.appName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color(Theme.accent))
                .padding(.top, 20)
            Text(Copy.Welcome.title)
                .font(.title.weight(.bold))
                .padding(.top, 6)
                .accessibilityAddTraits(.isHeader)
            Text(Copy.Welcome.subtitle)
                .font(.body)
                .foregroundStyle(Color(Theme.neutralText))
                .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var features: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(Copy.Welcome.features.enumerated()), id: \.offset) { index, feature in
                featureLine(feature, symbol: Self.featureSymbols[index % Self.featureSymbols.count])
            }
        }
    }

    /// One feature: a tinted tile with the symbol, then the title and the detail. At accessibility sizes the tile goes
    /// above the text, so the text keeps the full width.
    private func featureLine(_ feature: Copy.Welcome.Feature, symbol: String) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        return layout {
            RoundedRectangle(cornerRadius: featureIconSize * 12 / 44, style: .continuous)
                .fill(Color(Theme.accentTint))
                .frame(width: featureIconSize, height: featureIconSize)
                .overlay {
                    Image(systemName: symbol)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color(Theme.accent))
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(feature.title)
                    .font(.callout.weight(.semibold))
                Text(feature.detail)
                    .font(.subheadline)
                    .foregroundStyle(Color(Theme.neutralText))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    /// The Apple Intelligence card: the iPhone symbol, then the text; at accessibility sizes the symbol goes above.
    private var appleIntelligenceCard: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        return layout {
            Image(systemName: Self.appleIntelligenceSymbol)
                .font(.body)
                .foregroundStyle(Color(Theme.neutralText))
                .accessibilityHidden(true)
            Text(Copy.Welcome.appleIntelligence)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var getStartedButton: some View {
        Button(action: onGetStarted) {
            Text(Copy.Welcome.getStarted)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 50)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 14))
        .tint(Color(Theme.prominentFill))
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Welcome") { WelcomeView(onGetStarted: {}) }
#Preview("Welcome · dark") { WelcomeView(onGetStarted: {}).preferredColorScheme(.dark) }
#Preview("Welcome · AX5") { WelcomeView(onGetStarted: {}).environment(\.dynamicTypeSize, .accessibility5) }
#endif
