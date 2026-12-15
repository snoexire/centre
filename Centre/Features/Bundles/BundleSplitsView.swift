import SwiftUI

// The Split groups a bundle's payments are in, from "In 2 splits" on the
// bundle page. Each row opens the group.
struct BundleSplitsView: View {
    let bundleName: String
    let payments: [CentreExpense]

    @Environment(SplitStore.self)
    private var store

    private struct Row: Identifiable {
        let id: UUID
        let name: String
        let count: Int
        let waiting: Int
        let cents: Int
    }

    // Groups with the most of the bundle first.
    private var rows: [Row] {
        var byGroup: [UUID: [CentreExpense]] = [:]
        for payment in payments {
            guard let text = payment.splitGroupID, let id = UUID(uuidString: text),
                  store.groups[id]?.group != nil else { continue }
            byGroup[id, default: []].append(payment)
        }
        return byGroup.map { id, items in
            Row(id: id, name: store.groups[id]?.group?.name ?? "Group",
                count: items.count,
                waiting: items.filter(\.isWaitingForSplit).count,
                cents: items.reduce(0) { $0 + $1.amountInCents })
        }
        .sorted { ($0.cents, $1.name) > ($1.cents, $0.name) }
    }

    var body: some View {
        List {
            if rows.isEmpty {
                Text("None of these payments are in a split any more.")
                    .foregroundStyle(.secondary)
            }
            Section {
                ForEach(rows) { row in
                    NavigationLink {
                        GroupDetailView(groupID: row.id)
                    } label: {
                        HStack(spacing: 12) {
                            Image("SplitGlyph")
                                .renderingMode(.template)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 20, height: 20)
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .background(Color.indigo, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.name)
                                    .font(.body.weight(.semibold))
                                    .lineLimit(1)
                                Text(detail(row))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Text(hkd(row.cents))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                        }
                    }
                }
            } footer: {
                if !rows.isEmpty {
                    Text("Payments from \(bundleName) and the splits they're in.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(rows.count == 1 ? "1 split" : "\(rows.count) splits")
        .navigationBarTitleDisplayMode(.inline)
    }

    // "3 payments · 1 needs a split"
    private func detail(_ row: Row) -> String {
        var text = row.count == 1 ? "1 payment" : "\(row.count) payments"
        if row.waiting > 0 {
            text += row.waiting == 1 ? " · 1 needs a split" : " · \(row.waiting) need a split"
        }
        return text
    }
}
