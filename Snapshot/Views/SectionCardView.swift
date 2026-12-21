//
//  SectionCardView.swift
//  Snapshot
//
//  "In short" and "How it makes money" (spec, UI and UX, and the copy table for the text cards): the section title
//  above a card that holds the text or a message, its note, and "Writing…" while a text is being written.
//

import SwiftUI

struct SectionCardView: View {
    let card: SectionCardDisplay

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(card.title)
                .font(.footnote.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(Color(Theme.neutralText))
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)
            cardBody
        }
    }

    private var cardBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch card.kind {
            case .writing:
                writingRow
            case .message:
                VStack(alignment: .leading, spacing: 6) {
                    if let headline = card.headline {
                        Text(headline)
                            .font(.headline)
                    }
                    if let body = card.body {
                        Text(body)
                            .font(card.headline == nil ? .body : .subheadline)
                            .foregroundStyle(Color(Theme.neutralText))
                    }
                }
            case .text:
                if let body = card.body {
                    Text(body)
                        .font(.body)
                }
                if card.isWriting {
                    writingRow
                        .padding(.top, 10)
                }
            }
            if let note = card.note {
                Divider()
                    .padding(.top, 12)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: Self.symbol(for: card.noteSource))
                        .accessibilityHidden(true)
                    Text(note)
                }
                .font(.footnote)
                .foregroundStyle(Color(Theme.neutralText))
                .padding(.top, 10)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(Theme.cardBackground), in: .rect(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    /// "Writing…" with a spinner.
    private var writingRow: some View {
        HStack(spacing: 8) {
            ProgressView()
            Text(Copy.Sections.writing)
                .font(card.kind == .writing ? .body : .footnote)
                .foregroundStyle(Color(Theme.neutralText))
        }
        .frame(minHeight: 24)
    }

    /// The note's icon: the iPhone for Apple Intelligence (written on this iPhone), a page for the company's report.
    static func symbol(for source: SectionCardDisplay.NoteSource?) -> String {
        switch source {
        case .appleIntelligence: "iphone"
        case .companyReport, nil: "doc.text"
        }
    }
}

// MARK: - Previews

#if DEBUG
private struct SectionCardPreviewList: View {
    var body: some View {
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

#Preview("Every state") {
    SectionCardPreviewList()
}

#Preview("Written, shortened") {
    VStack(spacing: 24) {
        SectionCardView(card: PreviewSamples.sectionCard(.shortened, section: .overview))
        SectionCardView(card: PreviewSamples.sectionCard(.shortened, section: .business))
    }
    .padding(16)
    .background(Color(Theme.groupedBackground))
}

#Preview("Opening lines, not stated") {
    VStack(spacing: 24) {
        SectionCardView(card: PreviewSamples.quillonDisplay.overview)
        SectionCardView(card: PreviewSamples.quillonDisplay.business)
    }
    .padding(16)
    .background(Color(Theme.groupedBackground))
}

#Preview("Writing") {
    SectionCardView(card: PreviewSamples.sectionCard(.notWrittenRunning, section: .overview))
        .padding(16)
        .background(Color(Theme.groupedBackground))
}

#Preview("Dark") {
    SectionCardPreviewList()
        .preferredColorScheme(.dark)
}

#Preview("AX5") {
    SectionCardPreviewList()
        .environment(\.dynamicTypeSize, .accessibility5)
}
#endif
