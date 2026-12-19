import SwiftUI
import SwiftData

// Cards to record: the cards Centre has seen in your Wallet, as a
// Wallet-style stack. Tap a card to set it up; new cards wait below
// with a "Set up" badge.
struct PaymentSourcesView: View {
    @Environment(\.modelContext)
    private var context

    @Environment(\.dismiss)
    private var dismiss

    @Query(sort: \PaymentSourceSettings.createdAt)
    private var sources: [PaymentSourceSettings]

    @Query(
        filter: #Predicate<PaymentImportEvent> { event in
            event.status == "awaitingSourceApproval"
        }
    )
    private var waitingEvents: [PaymentImportEvent]

    @Query(sort: \CentreExpense.date, order: .reverse)
    private var expenses: [CentreExpense]

    @State private var settingUp: PaymentSourceSettings?
    @State private var stackWidth: CGFloat = 358
    @State private var initialApprovalSourceID: String?
    @State private var showingPaymentSetup = false

    // True when this screen was opened from Payment Setup, so its
    // Payment Setup button goes back instead of pushing a copy.
    private let returnsToPaymentSetup: Bool

    init(initialApprovalSourceID: String? = nil, returnsToPaymentSetup: Bool = false) {
        _initialApprovalSourceID = State(initialValue: initialApprovalSourceID)
        self.returnsToPaymentSetup = returnsToPaymentSetup
    }

    // A card is in the stack once it has been set up (on or off).
    static func isTracked(_ source: PaymentSourceSettings) -> Bool {
        !source.isRemoved
            && (source.hasReviewedDiscovery || source.hasEverEnabledRecording || source.recordingEnabled)
    }

    private var trackedSources: [PaymentSourceSettings] { sources.filter { Self.isTracked($0) } }
    private var newSources: [PaymentSourceSettings] {
        sources.filter { !Self.isTracked($0) && !$0.isRemoved }
    }
    private var removedSources: [PaymentSourceSettings] { sources.filter(\.isRemoved) }

    var body: some View {
        Group {
            if sources.isEmpty {
                ContentUnavailableView {
                    Label("No cards yet", systemImage: "creditcard")
                } description: {
                    Text("Cards show up here after their first payment.")
                } actions: {
                    Button("Payment Setup") {
                        if returnsToPaymentSetup {
                            dismiss()
                        } else {
                            showingPaymentSetup = true
                        }
                    }
                    .buttonStyle(.centrePrimaryCompact)
                }
            } else {
                content
            }
        }
        .navigationDestination(isPresented: $showingPaymentSetup) {
            PaymentSetupDestination()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Cards to record")
        .sheet(item: $settingUp) { source in
            CardSetupView(
                source: source,
                color: color(of: source),
                month: month(for: source),
                latest: latestPayment(for: source),
                waitingEvents: waitingEvents
            )
        }
        .onAppear {
            saveMissingColors()
            openInitialSetupIfAvailable()
        }
        .onChange(of: sources.map(\.id)) { openInitialSetupIfAvailable() }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Cards Centre has seen in your Wallet. Tap one to set it up.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                if !trackedSources.isEmpty {
                    stack
                }

                ForEach(newSources) { source in
                    newCardRow(source)
                }

                if !categoryKey.isEmpty {
                    HStack(spacing: 14) {
                        ForEach(categoryKey, id: \.self) { category in
                            HStack(spacing: 5) {
                                Circle().fill(categoryColor(category)).frame(width: 8, height: 8)
                                Text(category)
                            }
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }

                Text("New cards show up after their first payment. Only cards you turn on count.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)

                if !removedSources.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Removed cards")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 6)
                        ForEach(removedSources) { source in
                            Button {
                                settingUp = source
                            } label: {
                                HStack {
                                    Text(source.notificationLabel).foregroundStyle(.primary)
                                    Spacer()
                                    Text("Add again")
                                }
                                .padding(.vertical, 12)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.tint)
                            Divider()
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
    }

    // Back cards show only their top strip; the last card is in front.
    private var stack: some View {
        VStack(spacing: 0) {
            ForEach(Array(trackedSources.enumerated()), id: \.element.id) { index, source in
                let isFront = index == trackedSources.count - 1
                Button {
                    settingUp = source
                } label: {
                    WalletCardView(
                        label: source.notificationLabel,
                        paymentType: source.paymentType,
                        color: color(of: source),
                        isRecording: source.recordingEnabled,
                        month: month(for: source),
                        size: CGSize(width: stackWidth, height: stackWidth / 1.586)
                    )
                }
                .buttonStyle(.plain)
                .frame(height: isFront ? nil : 62, alignment: .top)
                .zIndex(Double(index))
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { stackWidth = $0 }
    }

    private func newCardRow(_ source: PaymentSourceSettings) -> some View {
        Button {
            settingUp = source
        } label: {
            HStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(.systemGray3))
                    .frame(width: 44, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.notificationLabel)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(newCardDetail(source))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer()
                Text("Set up")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.orange, in: Capsule())
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 96)
            .background(Color.centreCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color(.separator), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
            }
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    // "New card · paid HK$45.00 today"
    private func newCardDetail(_ source: PaymentSourceSettings) -> String {
        guard let latest = latestPayment(for: source) else { return "New card" }
        return "New card · paid \(latest.amount) \(ExpenseRow.when(latest.date, now: Date(), calendar: .current).lowercasedDay)"
    }

    // MARK: - Data

    // A card keeps the colour it was given. One without a colour yet gets
    // the least used of black, slate and silver.
    private func color(of source: PaymentSourceSettings) -> CardColor {
        if let saved = CardColor(saved: source.colorName) { return saved }
        return CardColor.leastUsed(by: trackedSources.filter { $0.id != source.id })
    }

    // Older cards had no saved colour: give them one now so they don't
    // change when another card is added. Colours from before cards were
    // greyscale are saved as their nearest grey.
    private func saveMissingColors() {
        var changed = false
        for source in trackedSources {
            if let saved = CardColor(saved: source.colorName) {
                if saved.rawValue != source.colorName {
                    source.colorName = saved.rawValue
                    changed = true
                }
            } else {
                source.colorName = CardColor.leastUsed(by: trackedSources.filter { CardColor(saved: $0.colorName) != nil }).rawValue
                changed = true
            }
        }
        if changed { try? context.save() }
    }

    private func month(for source: PaymentSourceSettings) -> CardMonth {
        CardMonth(payments: expenses
            .filter { $0.paymentSourceLabel == source.normalizedLabel && sameMonth($0.date, as: Date()) }
            .map { ($0.amountInCents, $0.category) })
    }

    private func latestPayment(for source: PaymentSourceSettings) -> CardSetupView.Latest? {
        Self.latestPayment(
            waiting: waitingEvents.first { $0.id == source.pendingPaymentEventID },
            recorded: expenses.first { $0.paymentSourceLabel == source.normalizedLabel }
        )
    }

    static func latestPayment(waiting: PaymentImportEvent?, recorded: CentreExpense?) -> CardSetupView.Latest? {
        if let event = waiting, let minor = event.parsedAmountInCents {
            return .init(amount: Money.format(minor, event.parsedCurrencyCode ?? "HKD"),
                         merchant: event.parsedMerchant ?? "", date: event.notificationDate, isWaiting: true)
        }
        if let expense = recorded {
            return .init(amount: expense.originalAmountText ?? hkd(expense.amountInCents),
                         merchant: ExpenseRow.title(for: expense), date: expense.date, isWaiting: false)
        }
        return nil
    }

    private var categoryKey: [String] {
        var seen: [String] = []
        for source in trackedSources where source.recordingEnabled {
            for part in month(for: source).byCategory where !seen.contains(part.category) {
                seen.append(part.category)
            }
        }
        return seen
    }

    private func openInitialSetupIfAvailable() {
        guard let id = initialApprovalSourceID,
              let source = sources.first(where: { $0.id == id }) else { return }
        initialApprovalSourceID = nil
        settingUp = source
    }
}

private extension String {
    // "Yesterday" → "yesterday"; times and dates read as "today" or "on 4 Dec".
    var lowercasedDay: String {
        if self == "Yesterday" { return "yesterday" }
        if contains(":") { return "today" }
        return "on \(self)"
    }
}

// Pushes Payment Setup from Cards to record. When this screen was itself
// pushed, SwiftUI rebuilds it on every update of the stack; pushing
// PaymentSetupView directly (it holds queries and state, so it never
// compares equal) made each rebuild redraw it, which updated the stack
// again: an endless loop that froze the app. This wrapper has no
// properties, so it always compares equal and the loop stops.
private struct PaymentSetupDestination: View {
    var body: some View { PaymentSetupView() }
}
