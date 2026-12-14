import SwiftUI
import Foundation

extension ExpenseEditor {
    // Looks up the day's rate when the currency or date changes. An expense
    // opened for editing keeps the rate it was saved with.
    private var rateKey: String {
        "\(draft.currencyCode)|\(Calendar.current.startOfDay(for: draft.date).timeIntervalSince1970)"
    }

    var amountHeader: some View {
        VStack(spacing: 6) {
            amountRow
            currencyLine
        }
        .sheet(isPresented: $showingCurrencyPicker) {
            CurrencyPickerSheet(selected: draft.currencyCode) { code in
                draft.currencyCode = code
                draft.rateToHKD = nil
                usedSavedRate = true
            }
        }
        .task(id: rateKey) { await refreshRate() }
    }

    private var currencyLine: some View {
        HStack(spacing: 8) {
            Button {
                focusedField = nil
                showingCurrencyPicker = true
            } label: {
                HStack(spacing: 4) {
                    Text(draft.currencyCode)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.centreSmallSecondary)
            .accessibilityLabel("Currency, \(Money.name(draft.currencyCode))")
            .accessibilityHint("Choose another currency")

            if draft.currencyCode != "HKD" {
                if let cents = amountInCents {
                    Text("About \(hkd(cents))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else if rateFailed {
                    Text("Couldn't get today's rate. Check your connection.")
                        .font(.footnote)
                        .foregroundStyle(.red)
                } else if rate == nil {
                    ProgressView().controlSize(.small)
                }
            }
        }
    }

    private var amountRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(Money.symbol(draft.currencyCode))
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            // Size the field to its digits so the currency and amount centre together.
            Text(draft.amountInput.isEmpty ? "0.00" : draft.amountInput)
                .hidden()
                .padding(.horizontal, 3)
                .overlay {
                    TextField(Money.fractionDigits(draft.currencyCode) == 0 ? "0" : "0.00", text: $draft.amountInput)
                        .multilineTextAlignment(.center)
                        .keyboardType(Money.fractionDigits(draft.currencyCode) == 0 ? .numberPad : .decimalPad)
                        .onChange(of: draft.amountInput) { _, new in
                            let cleaned = Self.cleanAmount(new, decimals: Money.fractionDigits(draft.currencyCode))
                            if cleaned != new { draft.amountInput = cleaned }
                        }
                        .onChange(of: draft.currencyCode) {
                            draft.amountInput = Self.cleanAmount(draft.amountInput, decimals: Money.fractionDigits(draft.currencyCode))
                        }
                        .focused($focusedField, equals: .amount)
                        .accessibilityLabel("Amount in \(Money.name(draft.currencyCode))")
                }
                .font(.system(size: 56, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.45)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { focusedField = .amount }
    }

    var recipientCard: some View {
        HStack(spacing: 8) {
            TextField(
                "Who did you pay?",
                text: Binding(
                    get: { draft.merchant },
                    set: {
                        nearbyState = .idle
                        draft.setRecipient($0)
                    }
                ),
                axis: .vertical
            )
            .lineLimit(1...3)
            .focused($focusedField, equals: .recipient)
            .accessibilityLabel("Paid to")
            .textInputAutocapitalization(.words)
            .padding(.leading, 8)

            Button {
                focusedField = nil
                nearbyState = .searching
            } label: {
                HStack(spacing: 5) {
                    if nearbyState == .searching {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "mappin")
                            .accessibilityHidden(true)
                    }
                    Text("Nearby")
                }
            }
            .buttonStyle(.centreSmallSecondary)
            .fixedSize()
            .disabled(nearbyState == .searching)
            .accessibilityHint("Use the nearest business from Apple Maps to fill in Paid to")
        }
        .centreCard(padding: 8)
    }

    func choices(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote.bold())
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    func serviceChip(_ name: String, category: String) -> some View {
        CentreChip(title: name, isSelected: draft.merchant == name) {
            nearbyState = .idle
            draft.setRecipient(name)
            draft.setCategory(category)
        }
    }

    private var paymentMethods: [String] {
        let methods = CentreOptions.paymentMethods
        return methods.contains(draft.paymentMethod) ? methods : [draft.paymentMethod] + methods
    }

    var visiblePaymentMethods: [String] {
        if showingAllPaymentMethods { return paymentMethods }
        let common = Self.commonPaymentMethods
        return common.contains(draft.paymentMethod) ? common : common + [draft.paymentMethod]
    }

    var placeSection: some View {
        Section {
            LabeledContent {
                TextField(
                    "Mong Kok, or a restaurant name",
                    text: Binding(
                        get: { placeSelection.input },
                        set: { value in
                            placeSelection.enterManualPlace(value)
                            draft.acceptPlaceSelection(placeSelection)
                        }
                    ),
                    axis: .vertical
                )
                .lineLimit(1...3)
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.words)
                .focused($focusedField, equals: .place)
                .accessibilityLabel("Place, optional")
            } label: {
                VStack(alignment: .leading) {
                    Text("Place")
                    Text("Optional")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Button("Paid at CUHK") {
                nearbyState = .idle
                focusedField = nil
                showingPlacePicker = true
            }

            if placeSelection.place != nil {
                Button("Clear place", role: .destructive) {
                    placeSelection.clear()
                    draft.acceptPlaceSelection(placeSelection)
                }
            }
        } footer: {
            if case .pickerVenue = draft.recipientSource {
                Text("Changing the venue updates Paid to. Clearing it clears the autofilled recipient.")
            } else {
                Text("Enter Paid to or choose a CUHK venue to save. Place is optional.")
            }
        }
    }
}
