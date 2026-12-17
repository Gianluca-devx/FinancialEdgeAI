//
//  MetricCardView.swift
//  Snapshot
//
//  A key card of the snapshot (spec, UI and UX: "Key numbers"): the label, the value, the change pill and the extra
//  line, or the missing label and its reason. Plus the change pill, shared by the cards, the rows and the detail, and
//  the text that never breaks inside a number.
//

import SwiftUI

// MARK: - Key card

struct MetricCardView: View {
    let card: MetricCardDisplay
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            content
        }
        .buttonStyle(.plain)
        .accessibilityLabel(card.accessibilityLabel)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(card.label)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if card.isMissing {
                if let label = card.missingLabel {
                    Text(label)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                if let reason = card.missingReason {
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                if let value = card.valueText {
                    FittingText(value, styles: Self.valueStyles)
                        .foregroundStyle(.primary)
                }
                if let pill = card.pill {
                    ChangePillView(pill: pill)
                }
                if let extra = card.extraLine {
                    Text(Self.attachingSigns(extra))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frame(minHeight: 44)
        .padding(14)
        .background(Color(Theme.cardBackground), in: .rect(cornerRadius: 14, style: .continuous))
        .contentShape(.rect(cornerRadius: 14, style: .continuous))
    }

    /// Glues a sign to the number after it ("−$0.12", "+9.1%") with a word joiner (U+2060), and the points unit to
    /// its number ("+1.2 pts") with a no-break space, so a line never breaks inside a value. Neither has a visible
    /// effect, and VoiceOver reads the accessibility labels instead.
    nonisolated static func attachingSigns(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count + 4)
        var previous: Character?
        for character in text {
            if let previous, "+\u{2212}-".contains(previous), character == "$" || character.isNumber {
                result.append("\u{2060}")
            }
            result.append(character)
            previous = character
        }
        let points = " " + Copy.Change.pointsSuffix
        return result.replacingOccurrences(of: points, with: "\u{00A0}" + Copy.Change.pointsSuffix)
    }

    /// The value's text styles, largest first (the canvas's 22-point semibold, then smaller ones).
    static let valueStyles: [Font] = [
        .title2.weight(.semibold), .title3.weight(.semibold), .headline, .subheadline.weight(.semibold),
        .footnote.weight(.semibold),
    ]
}

// MARK: - Text that never breaks inside a word

extension MetricCardView {

    /// Text that wraps only between words, so a number is never broken or truncated: when a word does not fit on one
    /// line in the first text style, the next, smaller style is used. A single word that fits no style is scaled down
    /// rather than cut.
    struct FittingText: View {
        /// The text as shown, with each sign glued to its number.
        let text: String
        /// The text as given, for VoiceOver.
        let spokenText: String
        let styles: [Font]
        var alignment: HorizontalAlignment
        /// False keeps the whole text on one line (its ideal width is then the whole text, for a row's value).
        var wraps: Bool

        init(_ text: String, styles: [Font], alignment: HorizontalAlignment = .leading, wraps: Bool = true) {
            self.text = MetricCardView.attachingSigns(text)
            self.spokenText = text
            self.styles = styles.isEmpty ? [.body] : styles
            self.alignment = alignment
            self.wraps = wraps
        }

        var body: some View {
            ViewThatFits(in: .horizontal) {
                ForEach(styles.indices, id: \.self) { index in
                    if wraps {
                        candidate(styles[index])
                    } else {
                        Text(text).font(styles[index]).lineLimit(1).fixedSize()
                    }
                }
                lastResort
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenText)
        }

        private var words: [String] {
            var seen = Set<String>()
            return text.split(whereSeparator: \.isWhitespace).map(String.init).filter { seen.insert($0).inserted }
        }

        private var frameAlignment: Alignment { Alignment(horizontal: alignment, vertical: .top) }

        private var textAlignment: TextAlignment {
            switch alignment {
            case .trailing: .trailing
            case .center: .center
            default: .leading
            }
        }

        /// The text in one style. Its ideal width is its widest word, so it fits when every word fits on a line.
        private func candidate(_ style: Font) -> some View {
            ZStack(alignment: frameAlignment) {
                ForEach(words, id: \.self) { word in
                    Text(word).font(style).lineLimit(1).fixedSize().hidden()
                }
                Text(text)
                    .font(style)
                    .multilineTextAlignment(textAlignment)
                    .frame(idealWidth: 0, maxWidth: .infinity, alignment: frameAlignment)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        /// Used only when no style fits: a single word (or a text kept on one line) shrinks to fit.
        private var lastResort: some View {
            Text(text)
                .font(styles[styles.count - 1])
                .lineLimit(words.count <= 1 || !wraps ? 1 : nil)
                .minimumScaleFactor(0.4)
                .multilineTextAlignment(textAlignment)
                .frame(maxWidth: .infinity, alignment: frameAlignment)
        }
    }
}

// MARK: - Change pill

/// The change from the prior year: the arrow, the change text and the visible word ("+9.1% · Better"), in the tone's
/// colours. A neutral change uses the secondary label colour on a system fill; a change that rounds to zero has no
/// arrow. It sizes by padding and wraps only between words.
struct ChangePillView: View {
    let pill: PillDisplay
    var textStyle: Font.TextStyle = .footnote

    @ScaledMetric(relativeTo: .footnote) private var cornerRadius: CGFloat = 12

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if let symbol = Self.symbol(for: pill.arrow) {
                Image(systemName: symbol)
                    .font(.system(textStyle, weight: .bold))
                    .imageScale(.small)
            }
            Text(displayText)
                .font(.system(textStyle, weight: .semibold))
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Color(Theme.pillText(pill.tone)))
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Color(Theme.pillBackground(pill.tone)),
                    in: .rect(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pill.accessibilityLabel)
    }

    /// "+9.1% · Better", with the word kept on the line of its " · " so a wrapped pill never ends on a dot.
    private var displayText: String {
        let text = MetricCardView.attachingSigns(pill.text)
        guard let word = pill.word else { return text }
        return text + Copy.separator.replacingOccurrences(of: "\u{00B7} ", with: "\u{00B7}\u{00A0}") + word
    }

    /// The SF Symbol of an arrow; nil when the change rounds to zero.
    static func symbol(for arrow: ChangeArrow) -> String? {
        switch arrow {
        case .up: "arrow.up"
        case .down: "arrow.down"
        case .none: nil
        }
    }
}

// MARK: - Previews

#if DEBUG
private struct MetricCardPreviewGrid: View {
    let cards: [MetricCardDisplay]

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                ForEach(cards) { card in
                    MetricCardView(card: card)
                }
            }
            .padding(16)
        }
        .background(Color(Theme.groupedBackground))
    }
}

#Preview("Cards: better, worse, zero") {
    MetricCardPreviewGrid(cards: PreviewSamples.northvaleKeyCards)
}

#Preview("Cards: missing, no prior") {
    MetricCardPreviewGrid(cards: PreviewSamples.quillonKeyCards)
}

#Preview("Dark") {
    MetricCardPreviewGrid(cards: PreviewSamples.northvaleKeyCards + PreviewSamples.quillonKeyCards)
        .preferredColorScheme(.dark)
}

#Preview("AX5") {
    MetricCardPreviewGrid(cards: PreviewSamples.northvaleKeyCards + PreviewSamples.quillonKeyCards)
        .environment(\.dynamicTypeSize, .accessibility5)
}

#Preview("Pills") {
    VStack(alignment: .leading, spacing: 8) {
        ForEach(MetricKey.allCases, id: \.self) { key in
            if let pill = PreviewSamples.row(key).change {
                ChangePillView(pill: pill)
            }
        }
    }
    .padding()
}
#endif
