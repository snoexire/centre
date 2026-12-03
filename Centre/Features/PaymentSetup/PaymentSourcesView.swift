import SwiftUI
import SwiftData

struct PaymentSourcesView: View {
    @Environment(\.modelContext)
    private var context

    @Query(sort: \PaymentSourceSettings.createdAt)
    private var sources: [PaymentSourceSettings]

    @Query(
        filter: #Predicate<PaymentImportEvent> { event in
            event.status == "awaitingSourceApproval"
        }
    )
    private var waitingEvents: [PaymentImportEvent]

    @State private var errorMessage: String?
    @State private var sourceToRemove: PaymentSourceSettings?
    @State private var showingRemoveConfirmation = false
    @State private var showingAvailableLabels = false
    @State private var approvalSession = CardApprovalSession(
        approve: { try PaymentImportService.approve($0) }
    )
    @State private var initialApprovalSourceID: String?

    init(initialApprovalSourceID: String? = nil) {
        _initialApprovalSourceID = State(
            initialValue: initialApprovalSourceID
        )
    }

    private let paymentTypes = [
        "Credit card",
        "Debit card",
        "Other"
    ]

    private var trackedSources: [PaymentSourceSettings] {
        sources.filter {
            !$0.isRemoved
                && (
                    $0.hasReviewedDiscovery
                    || $0.hasEverEnabledRecording
                    || $0.recordingEnabled
                )
        }
    }

    private var availableSources: [PaymentSourceSettings] {
        let available = sources.filter {
            $0.isRemoved
                || (
                    !$0.hasReviewedDiscovery
                    && !$0.hasEverEnabledRecording
                    && !$0.recordingEnabled
                )
        }

        let newlyDetected = available.filter { !$0.isRemoved }
        let previouslyRemoved = available.filter { $0.isRemoved }

        return newlyDetected + previouslyRemoved
    }

    var body: some View {
        Form {
            Section {
                Text(
                    "Use + to review detected cards and their waiting payment. "
                    + "Toggles control future recording; they do not approve waiting payments. "
                    + "For automatic recording instructions, open Payment Setup in Control panel."
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }

            Section {
                if trackedSources.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("No cards added")
                            .font(.headline)

                        Text(
                            "A card appears here after Centre receives a supported "
                            + "payment through your Shortcut. Tap + to review it. "
                            + "A dismissed alert does not remove the detected card; "
                            + "you can review it now without another payment."
                        )
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                } else {
                    ForEach(trackedSources) { source in
                        sourceRow(source)
                            .swipeActions(
                                edge: .trailing,
                                allowsFullSwipe: false
                            ) {
                                Button(role: .destructive) {
                                    sourceToRemove = source
                                    showingRemoveConfirmation = true
                                } label: {
                                    Label(
                                        "Delete",
                                        systemImage: "trash"
                                    )
                                }
                                .tint(.red)
                            }
                    }
                }
            } header: {
                Text("Cards to record")
            } footer: {
                Text(
                    "Cards are identified by the name in the payment "
                    + "notification, such as HSBC. If multiple cards "
                    + "share that name, this setting applies to all "
                    + "of them. Deleting a card here preserves "
                    + "existing expenses."
                )
            }
        }
        .navigationTitle("Cards to record")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingAvailableLabels = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add detected card")
            }
        }
        .sheet(isPresented: $showingAvailableLabels) {
            availableLabelsSheet
        }
        .onAppear(perform: openInitialApprovalIfAvailable)
        .onChange(of: sources.map(\.id)) {
            openInitialApprovalIfAvailable()
        }
        .onChange(of: waitingEvents.map(\.id)) {
            openInitialApprovalIfAvailable()
        }
        .confirmationDialog(
            "Delete this card?",
            isPresented: $showingRemoveConfirmation,
            titleVisibility: .visible,
            presenting: sourceToRemove
        ) { source in
            Button(
                "Delete \(source.notificationLabel)",
                role: .destructive
            ) {
                remove(source)
            }

            Button("Cancel", role: .cancel) {}
        } message: { source in
            Text(
                "Stop recording payments for \(source.notificationLabel)? "
                + "Existing expenses will remain. Any payment waiting "
                + "for review will be discarded. You can add this card "
                + "again using +."
            )
        }
        .alert(
            "Could not complete action",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { presented in
                    if !presented {
                        errorMessage = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var availableLabelsSheet: some View {
        NavigationStack {
            List {
                Section {
                    if availableSources.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("No detected cards yet")
                                .font(.headline)
                            Text(
                                "After a supported card payment reaches Centre, "
                                + "you can review the card here. A dismissed alert "
                                + "doesn’t remove it from this list."
                            )
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    } else {
                        ForEach(availableSources) { source in
                            Button {
                                beginApproval(for: source)
                            } label: {
                                VStack(
                                    alignment: .leading,
                                    spacing: 10
                                ) {
                                    Text(source.notificationLabel)
                                        .font(.headline)
                                        .foregroundStyle(.primary)

                                    if source.isRemoved {
                                        Text("Previously deleted")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    } else {
                                        waitingPaymentDetails(
                                            for: source
                                        )
                                    }
                                }
                                .frame(
                                    maxWidth: .infinity,
                                    alignment: .leading
                                )
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } footer: {
                    Text(
                        "Tap a card to review it. A waiting payment is added to "
                        + "spending only after you confirm. Adding a card enables "
                        + "future supported payments."
                    )
                }
            }
            .navigationTitle("Detected cards")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        showingAvailableLabels = false
                    }
                }
            }
            .navigationDestination(
                isPresented: Binding(
                    get: { approvalSession.isPresented },
                    set: { if !$0 { approvalSession.cancel() } }
                )
            ) {
                if let candidate = approvalSession.candidate {
                    CardApprovalConfirmationView(
                        candidate: candidate,
                        notice: approvalSession.notice,
                        onCancel: cancelApproval,
                        onConfirm: confirmApproval
                    )
                    .id(candidate)
                }
            }
        }
    }

    private func sourceRow(
        _ source: PaymentSourceSettings
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(
                isOn: Binding(
                    get: { source.recordingEnabled },
                    set: { enabled in
                        source.recordingEnabled = enabled
                        source.hasReviewedDiscovery = true

                        if enabled {
                            source.hasEverEnabledRecording = true
                        }

                        saveChanges()
                    }
                )
            ) {
                Text(source.notificationLabel)
            }

            Picker(
                "Payment type",
                selection: Binding(
                    get: { source.paymentType },
                    set: { type in
                        source.paymentType = type
                        saveChanges()
                    }
                )
            ) {
                ForEach(paymentTypes, id: \.self) { type in
                    Text(type).tag(type)
                }
            }

            waitingPaymentDetails(for: source)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func waitingPaymentDetails(
        for source: PaymentSourceSettings
    ) -> some View {
        if let event = waitingEvents.first(where: {
            $0.id == source.pendingPaymentEventID
        }) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Latest payment waiting for review")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let cents = event.parsedAmountInCents {
                    Text(
                        (Double(cents) / 100).formatted(
                            .currency(
                                code: event.parsedCurrencyCode ?? "HKD"
                            )
                        )
                    )
                    .font(.headline)
                }

                if let merchant = event.parsedMerchant {
                    Text(merchant)
                        .font(.subheadline)
                }

                Text(
                    event.notificationDate,
                    format: .dateTime
                        .year()
                        .month()
                        .day()
                        .hour()
                        .minute()
                )
                .font(.caption)
                .foregroundStyle(.secondary)

                Text("Not included in spending.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func beginApproval(for source: PaymentSourceSettings) {
        approvalSession.begin(
            PaymentImportService.approvalCandidate(
                for: source,
                waitingEvents: waitingEvents
            )
        )
    }

    private func openInitialApprovalIfAvailable() {
        guard let sourceID = initialApprovalSourceID,
              let source = sources.first(where: { $0.id == sourceID }) else {
            return
        }
        initialApprovalSourceID = nil
        approvalSession.begin(
            PaymentImportService.approvalCandidate(
                for: source,
                waitingEvents: waitingEvents
            )
        )
        showingAvailableLabels = true
    }

    private func cancelApproval() {
        approvalSession.cancel()
    }

    @MainActor
    private func confirmApproval() {
        guard let sourceID = approvalSession.candidate?.sourceID else { return }
        switch approvalSession.confirm() {
        case .completed:
            CardDiscoveryNotifications.clear(sourceID: sourceID)
            showingAvailableLabels = false
        case .requiresReconfirmation:
            break
        case .failed(let message):
            errorMessage = message
        }
    }

    @MainActor
    private func remove(_ source: PaymentSourceSettings) {
        do {
            try PaymentImportService.removeSource(
                source,
                context: context
            )
        } catch {
            errorMessage = error.localizedDescription
        }

        sourceToRemove = nil
    }

    @MainActor
    private func saveChanges() {
        do {
            try context.save()
        } catch {
            context.rollback()
            errorMessage = error.localizedDescription
        }
    }
}

private struct CardApprovalConfirmationView: View {
    let candidate: CardApprovalCandidate
    let notice: String?
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        Form {
            Section("Card") {
                Text(candidate.sourceLabel)
                    .font(.headline)
            }

            if let payment = candidate.payment {
                Section("Latest detected payment") {
                    LabeledContent(
                        "Amount",
                        value: (Double(payment.amountInCents) / 100)
                            .formatted(.currency(code: payment.currencyCode))
                    )
                    LabeledContent("Paid to", value: payment.merchant)
                    LabeledContent(
                        "Date",
                        value: payment.date.formatted(
                            date: .abbreviated,
                            time: .shortened
                        )
                    )
                    Text("Your most recent detected payment will be recorded.")
                    Text("Future supported payments from this card will also be recorded.")
                }
            } else {
                Section {
                    Text("Future supported payments from this card will be recorded.")
                }
            }

            if let notice {
                Section {
                    Text(notice)
                        .foregroundStyle(.orange)
                }
            }
        }
        .navigationTitle("Add card")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Not now", action: onCancel)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(
                    candidate.payment == nil ? "Add card" : "Add card & record",
                    action: onConfirm
                )
            }
        }
    }
}
