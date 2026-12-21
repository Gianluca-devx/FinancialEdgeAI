//
//  AllNumbersView.swift
//  Snapshot
//
//  "All numbers" (spec, UI and UX): every metric, grouped Income, Cash flow, Balance sheet, Ratios. Each row shows the
//  value and the change, or its missing label, and opens the number detail. The row view is shared with the
//  snapshot's "More numbers".
//

import SwiftUI

struct AllNumbersContentView: View {
    let groups: [MetricGroupDisplay]
    var onSelect: (MetricKey) -> Void = { _ in }

    var body: some View {
        List {
            ForEach(groups) { group in
                Section {
                    ForEach(group.rows) { row in
                        Button {
                            onSelect(row.key)
                        } label: {
                            MoreNumberRowView(row: row, showsChange: true)
                                .foregroundStyle(Color.primary)
                                .contentShape(.rect)
                        }
                        .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                    }
                } header: {
                    // The canvas's secondary colour, which keeps 4.5:1 (the system header grey does not).
                    Text(group.title)
                        .foregroundStyle(Color(Theme.neutralText))
                        .accessibilityAddTraits(.isHeader)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(Copy.SnapshotScreen.allNumbersTitle)
        .navigationBarTitleDisplayMode(.large)
    }
}

// MARK: - A row of More numbers and All numbers

/// The label (with "Computed by the app", "Basic EPS" or "Includes restricted cash" under it), the value or its
/// missing label, the change when asked for, and a chevron. At accessibility sizes the value goes under the label.
struct MoreNumberRowView: View {
    let row: MetricRowDisplay
    /// All numbers shows the change under the value; More numbers shows the value alone, as on the canvas.
    var showsChange: Bool = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The label keeps at least this width beside the value; a long change pill wraps between words instead.
    @ScaledMetric(relativeTo: .body) private var labelMinimumWidth: CGFloat = 104

    var body: some View {
        HStack(spacing: 12) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    labels
                    values(alignment: .leading, wraps: true)
                }
                Spacer(minLength: 0)
            } else {
                labels
                    .frame(minWidth: labelMinimumWidth, alignment: .leading)
                Spacer(minLength: 12)
                values(alignment: .trailing, wraps: false)
                    .layoutPriority(1)
            }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel)
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(row.label)
                .font(.body)
                .foregroundStyle(.primary)
            if let subtitle = row.subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Color(Theme.neutralText))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func values(alignment: HorizontalAlignment, wraps: Bool) -> some View {
        VStack(alignment: alignment, spacing: 4) {
            MetricCardView.FittingText(row.valueText, styles: Self.valueStyles, alignment: alignment, wraps: wraps)
                .foregroundStyle(Color(Theme.neutralText))
                .monospacedDigit()
            if showsChange, let change = row.change {
                ChangePillView(pill: change, textStyle: .caption)
            }
        }
    }

    static let valueStyles: [Font] = [.body, .subheadline, .footnote]
}

// MARK: - Previews

#if DEBUG
#Preview("All numbers") {
    NavigationStack {
        AllNumbersContentView(groups: PreviewSamples.allNumbers)
    }
}

#Preview("Missing numbers") {
    NavigationStack {
        AllNumbersContentView(groups: PreviewSamples.quillonAllNumbers)
    }
}

#Preview("Dark") {
    NavigationStack {
        AllNumbersContentView(groups: PreviewSamples.allNumbers)
    }
    .preferredColorScheme(.dark)
}

#Preview("AX5") {
    NavigationStack {
        AllNumbersContentView(groups: PreviewSamples.allNumbers)
    }
    .environment(\.dynamicTypeSize, .accessibility5)
}

/// The More numbers rows on a card; it scrolls, so the largest text sizes fit.
private struct MoreNumberRowPreviewList: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(MetricKey.moreNumbers, id: \.self) { key in
                    MoreNumberRowView(row: PreviewSamples.row(key))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    Divider()
                }
            }
            .background(Color(Theme.cardBackground))
        }
        .background(Color(Theme.groupedBackground))
    }
}

#Preview("Rows") { MoreNumberRowPreviewList() }
#Preview("Rows · dark") { MoreNumberRowPreviewList().preferredColorScheme(.dark) }
#Preview("Rows · AX5") { MoreNumberRowPreviewList().dynamicTypeSize(.accessibility5) }
#endif
