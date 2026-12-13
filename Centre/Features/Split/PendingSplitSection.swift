import SwiftUI
import SwiftData

// Payments put in this group several at once (from Transactions or a
// bundle) that still need a split. They live only on this phone, greyed
// out and not counted, until you choose how each is split; saving that
// makes a normal group expense everyone sees.
struct PendingSplitSection: View {
    let groupID: UUID
    @Binding var setting: CentreExpense?

    @Environment(\.modelContext)
    private var context

    @Query private var payments: [CentreExpense]

    init(groupID: UUID, setting: Binding<CentreExpense?>) {
        self.groupID = groupID
        _setting = setting
        let id: String? = groupID.uuidString
        _payments = Query(
            filter: #Predicate<CentreExpense> { $0.splitGroupID == id && $0.splitExpenseID == nil },
            sort: \CentreExpense.date,
            order: .reverse
        )
    }

    var body: some View {
        if !payments.isEmpty {
            Section {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 40, height: 40)
                        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(payments.count == 1 ? "1 payment needs a split" : "\(payments.count) payments need a split")
                            .font(.body.weight(.semibold))
                        Text("\(addedFrom). Tap each one to choose how it's split. Until then it isn't counted and only you can see it.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)

                ForEach(payments) { payment in
                    Button {
                        setting = payment
                    } label: {
                        row(payment)
                    }
                    .swipeActions {
                        Button("Remove", systemImage: "minus.circle") { remove(payment) }
                            .tint(.gray)
                    }
                    .accessibilityHint("Choose how it's split")
                }
            }
        }
    }

    // "Added from Transactions", or "Added from Japan trip and Transactions".
    private var addedFrom: String {
        var sources: [String] = []
        for payment in payments {
            let source = payment.splitSource ?? "Transactions"
            if !sources.contains(source) { sources.append(source) }
        }
        return "Added from " + sources.formatted(.list(type: .and))
    }

    private func row(_ payment: CentreExpense) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "receipt")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 40, height: 40)
                .background(Color(.quaternarySystemFill), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(SplitPrefill(expense: payment).title)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Text("Added from \(payment.splitSource ?? "Transactions") · Not counted")
                    .font(.footnote)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(hkd(payment.amountInCents))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                Text("Set split")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
            }
        }
        .foregroundStyle(.secondary)
        .contentShape(Rectangle())
    }

    private func remove(_ payment: CentreExpense) {
        payment.splitGroupID = nil
        payment.splitSource = nil
        try? context.save()
    }

    // Called once its split is saved: now a normal, counted group expense.
    static func finish(_ payment: CentreExpense, saved: SplitExpense, context: ModelContext) {
        payment.splitExpenseID = saved.id.uuidString
        payment.splitSource = nil
        try? context.save()
    }
}
