import SwiftUI

// One bundle on the Bundles tab: name, dates, total and a category bar.
struct BundleCard: View {
    let name: String
    let figures: BundleFigures
    var splitCount = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.title3.bold())
                        .lineLimit(2)
                    Text(figures.subtitle())
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(hkd(figures.costCents))
                    .font(.headline.bold())
                    .monospacedDigit()
            }

            if figures.costCents > 0 {
                CategoryBar(parts: figures.summary.byCategory.map { ($0.label, $0.cents) }, height: 8, fills: true)
            }

            if figures.hasSplit {
                BundleShareFigures(figures: figures)
            } else if splitCount > 0 {
                BundleSplitCount(count: splitCount)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
