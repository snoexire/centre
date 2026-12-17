import SwiftUI
import SwiftData

// Card setup: the card lifts into a sheet. Choose Credit or Debit,
// switch recording on or off, and see the latest payment. A new card's
// waiting payment is added to spending when you turn it on and tap Done.
struct CardSetupView: View {
    nonisolated struct Latest {
        let amount: String
        let merchant: String
        let date: Date
        let isWaiting: Bool
    }

    let source: PaymentSourceSettings
    let color: CardColor
    let month: CardMonth
    let latest: Latest?
    let waitingEvents: [PaymentImportEvent]

    @Environment(\.modelContext)
    private var context

    @Environment(\.dismiss)
    private var dismiss

    @Environment(SupporterStore.self)
    private var supporter

    @State private var paymentType = ""
    @State private var recording = false
    @State private var colorName = ""
    @State private var loaded = false
    @State private var confirmingRemove = false
    @State private var notice: String?
    @State private var errorMessage: String?

    private var isNew: Bool { !PaymentSourcesView.isTracked(source) }

    private var shownColor: CardColor { CardColor(rawValue: colorName) ?? color }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    WalletCardView(
                        label: source.notificationLabel,
                        paymentType: paymentType,
                        color: shownColor,
                        isRecording: recording,
                        month: month
                    )
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                Section {
                    HStack(spacing: 10) {
                        typeTile("Credit", type: "Credit card", symbol: "creditcard.fill")
                        typeTile("Debit", type: "Debit card", symbol: "building.columns.fill")
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                } header: {
                    Text("What kind of card is it?")
                }

                Section {
                    Toggle("Record payments", isOn: $recording)
                        .tint(.green)

                    if supporter.isSupporter {
                        NavigationLink {
                            CardColorPicker(selection: $colorName, current: shownColor)
                        } label: {
                            LabeledContent("Card colours", value: shownColor.name)
                        }
                    } else if SupportCentreView.isAvailable {
                        NavigationLink {
                            SupportCentreView()
                        } label: {
                            LabeledContent("Card colours", value: shownColor.name)
                        }
                    }

                    if let latest {
                        LabeledContent("Latest payment") {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(latest.amount)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .monospacedDigit()
                                Text([latest.merchant, dayText(latest.date)]
                                    .filter { !$0.isEmpty }
                                    .joined(separator: " · "))
                                    .font(.footnote)
                            }
                        }
                    }
                } footer: {
                    Text(footer)
                }

                if let notice {
                    Section { Text(notice).foregroundStyle(.orange) }
                }

                if !isNew {
                    Section {
                        Button("Remove card", role: .destructive) { confirmingRemove = true }
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Card setup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .tint(.primary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: done)
                        .buttonStyle(.glassProminent)
                        .tint(.primary)
                }
            }
            .alert(
                "Remove \(source.notificationLabel)?",
                isPresented: $confirmingRemove
            ) {
                Button("Cancel", role: .cancel) {}
                Button("Remove card", role: .destructive, action: remove)
            } message: {
                Text("Centre stops recording this card. Payments already recorded stay in your spending.")
            }
            .alert("Couldn't save", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .onAppear(perform: load)
        }
        .settingsTint()
    }

    private var footer: String {
        if isNew, latest?.isWaiting == true, recording {
            return "Its latest payment is added to your spending when you tap Done. The thin bar on the card shows where its money went this month."
        }
        let bar = "The thin bar on the card shows where its money went this month."
        return SupportCentreView.isAvailable ? bar + " Supporters can pick their own card colour." : bar
    }

    private func typeTile(_ title: String, type: String, symbol: String) -> some View {
        let selected = paymentType == type
        return Button {
            paymentType = type
        } label: {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.title2)
                    .frame(height: 30)
                Text(title).font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Color.centreCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary, lineWidth: selected ? 2.5 : 0)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func dayText(_ date: Date) -> String {
        let text = ExpenseRow.when(date, now: Date(), calendar: .current)
        return text.contains(":") ? "Today" : text
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        paymentType = source.paymentType
        colorName = source.colorName
        // A new card is set up to record; that's why it was opened.
        recording = isNew ? true : source.recordingEnabled
    }

    private func done() {
        source.paymentType = paymentType
        // Keep the colour it was shown with, so it never changes by itself.
        source.colorName = shownColor.rawValue
        do {
            if isNew && recording {
                // Save the type first: the approval records the waiting
                // payment with it.
                try context.save()
                let candidate = PaymentImportService.approvalCandidate(for: source, waitingEvents: waitingEvents)
                switch try PaymentImportService.approve(candidate) {
                case .requiresReconfirmation:
                    notice = "The waiting payment changed. Check it and tap Done again."
                    return
                default:
                    CardDiscoveryNotifications.clear(sourceID: source.id)
                }
            } else {
                source.isRemoved = false
                source.hasReviewedDiscovery = true
                source.recordingEnabled = recording
                if recording { source.hasEverEnabledRecording = true }
                try context.save()
                if isNew { CardDiscoveryNotifications.clear(sourceID: source.id) }
            }
            dismiss()
        } catch {
            context.rollback()
            errorMessage = error.localizedDescription
        }
    }

    private func remove() {
        do {
            try PaymentImportService.removeSource(source, context: context)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// Supporters' card colours: a list with a checkmark.
private struct CardColorPicker: View {
    @Binding var selection: String
    let current: CardColor

    var body: some View {
        List(CardColor.allCases) { color in
            Button {
                selection = color.rawValue
            } label: {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(color.fill)
                        .frame(width: 36, height: 24)
                    Text(color.name)
                    Spacer()
                    if current == color {
                        Image(systemName: "checkmark")
                            .fontWeight(.semibold)
                            .foregroundStyle(.tint)
                    }
                }
            }
            .foregroundStyle(.primary)
            .accessibilityAddTraits(current == color ? .isSelected : [])
        }
        .navigationTitle("Card colours")
    }
}
