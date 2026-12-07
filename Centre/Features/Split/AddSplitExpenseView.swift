import SwiftUI

// Add or edit a group expense: a big amount in any currency (with an
// estimate in the group's currency), what it was for, who paid, how it's
// split and one row per person. SplitEngine checks it adds up.
struct AddSplitExpenseView: View {
    let groupID: UUID
    var editing: SplitExpense?
    // Filled in from a personal payment ("Split this").
    var prefill: SplitPrefill?
    // Called instead of closing, when the screen is part of a larger flow.
    var onSaved: ((SplitExpense) -> Void)?

    @Environment(SplitStore.self)
    private var store

    @Environment(\.dismiss)
    private var dismiss

    @State private var title = ""
    @State private var amount = ""
    @State private var currency = "HKD"
    @State private var date = Date()
    @State private var paidBy: UUID?
    @State private var splitType = SplitType.equal
    @State private var included: Set<UUID> = []
    @State private var values: [UUID: String] = [:]
    @State private var loaded = false

    // The rate to the group's currency for this currency and day.
    @State private var rate: Decimal?
    @State private var rateFailed = false

    @FocusState private var amountFocused: Bool
    @State private var pickingCurrency = false

    private var ledger: SplitLedger? { store.groups[groupID] }
    private var groupCurrency: String { ledger?.group?.currency ?? "HKD" }
    private var isForeign: Bool { currency != groupCurrency }
    private var me: UUID? { store.me(in: groupID) }

    // You first, then everyone else by name.
    private var members: [SplitMember] {
        (ledger?.members.values.map { $0 } ?? []).sorted {
            ($0.id == me ? 0 : 1, $0.displayName) < ($1.id == me ? 0 : 1, $1.displayName)
        }
    }

    var body: some View {
        List {
            amountHeader
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

            Section {
                LabeledContent("For") {
                    TextField("Hotpot, taxi…", text: $title)
                        .multilineTextAlignment(.leading)
                }
                DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
            }
            .labeledContentStyle(FormRowStyle())

            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(members) { member in
                            payerChip(member)
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } header: {
                Text("Paid by")
            }

            Section {
                Picker("Split", selection: $splitType) {
                    Text("Equally").tag(SplitType.equal)
                    Text("Amounts").tag(SplitType.exact)
                    Text("%").tag(SplitType.percentage)
                    Text("Shares").tag(SplitType.shares)
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            Section {
                ForEach(members) { member in
                    personRow(member)
                }
            } footer: {
                Text(summary)
                    .foregroundStyle(validationError == nil ? Color.secondary : Color.moneyOwe)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }

            if editing != nil {
                Section {
                    Button("Delete expense", role: .destructive) {
                        if let editing { store.delete(editing, in: groupID) }
                        dismiss()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(14)
        .navigationTitle(editing == nil ? "Add expense" : "Edit expense")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Filled in from a payment, this screen is pushed and has Back.
            if prefill == nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .buttonStyle(.glassProminent)
                    .disabled(draft == nil || validationError != nil)
            }
        }
        .navigationDestination(isPresented: $pickingCurrency) {
            CurrencyPickerView(selection: $currency)
        }
        .onAppear(perform: load)
        .task(id: "\(currency)-\(date.formatted(.iso8601.year().month().day()))") { await loadRate() }
    }

    // MARK: - Amount

    private var amountHeader: some View {
        VStack(spacing: 6) {
            Button {
                pickingCurrency = true
            } label: {
                HStack(spacing: 6) {
                    Text("\(currency) \(Money.symbol(currency))")
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(Color.centreCard, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Currency, \(Money.name(currency))")

            TextField(Money.fractionDigits(currency) == 0 ? "0" : "0.00", text: $amount)
                .font(.system(size: 52, weight: .bold))
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .keyboardType(Money.fractionDigits(currency) == 0 ? .numberPad : .decimalPad)
                .focused($amountFocused)
                .minimumScaleFactor(0.5)
                .accessibilityLabel("Amount in \(Money.name(currency))")

            if let estimateText {
                Text(estimateText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    private var estimate: Int? {
        guard isForeign, let amountMinor, let rate else { return nil }
        return Money.convert(amountMinor, from: currency, to: groupCurrency, rate: rate)
    }

    // "≈ HK$170.00 at today's rate"
    private var estimateText: String? {
        guard isForeign else { return nil }
        if let estimate {
            let day = Calendar.current.isDateInToday(date) ? "today's" : "\(date.formatted(.dateTime.day().month(.abbreviated)))'s"
            return "≈ \(Money.format(estimate, groupCurrency)) at \(day) rate"
        }
        if rateFailed { return "The \(groupCurrency) estimate is added when you're online." }
        return amountMinor == nil ? nil : "Getting today's rate…"
    }

    private func loadRate() async {
        rate = nil
        rateFailed = false
        guard isForeign else { return }
        do {
            rate = try await ExchangeRates.shared.rate(from: currency, to: groupCurrency, on: date)
        } catch {
            rateFailed = true
        }
    }

    // MARK: - Paid by and people

    private func payerChip(_ member: SplitMember) -> some View {
        let selected = paidBy == member.id
        return Button {
            paidBy = member.id
        } label: {
            HStack(spacing: 6) {
                MemberAvatar(name: member.displayName, id: member.id, size: 28, photo: member.photo)
                Text(label(member))
                    .font(.subheadline.weight(.semibold))
            }
            .padding(.leading, 5)
            .padding(.trailing, 12)
            .frame(height: 38)
            .foregroundStyle(selected ? Color(.systemBackground) : Color.primary)
            .background(selected ? Color.primary : Color.centreCard, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func personRow(_ member: SplitMember) -> some View {
        let isIn = included.contains(member.id)
        return HStack(spacing: 12) {
            Button {
                toggle(member.id)
            } label: {
                Image(systemName: isIn ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isIn ? Color.primary : Color.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isIn ? "Included" : "Not included")

            MemberAvatar(name: member.displayName, id: member.id, size: 30, photo: member.photo)
                .opacity(isIn ? 1 : 0.6)
            Text(label(member))
                .foregroundStyle(isIn ? Color.primary : Color.secondary)
            Spacer()

            if splitType == .equal || !isIn {
                Text(isIn ? equalShareText(member.id) : "–")
                    .monospacedDigit()
                    .foregroundStyle(isIn ? Color.primary : Color.secondary)
            } else {
                TextField(placeholder, text: Binding(
                    get: { values[member.id] ?? "" },
                    set: { values[member.id] = $0 }
                ))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(maxWidth: 110)
            }
        }
        .contentShape(Rectangle())
    }

    private func toggle(_ id: UUID) {
        if included.contains(id) {
            included.remove(id)
            values[id] = nil
        } else {
            included.insert(id)
        }
    }

    private func equalShareText(_ id: UUID) -> String {
        guard let draft, let owed = try? SplitEngine.owed(by: draft), let part = owed[id] else { return "–" }
        return Money.format(part, currency)
    }

    // MARK: - Building the expense

    private var amountMinor: Int? { Money.minorUnits(from: amount, currency: currency) }

    private var draft: SplitExpense? {
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, let amountMinor, let paidBy else { return nil }
        var expense = editing ?? SplitExpense(title: trimmed, amountCents: amountMinor, paidBy: paidBy,
                                              splitType: splitType, shares: [])
        expense.title = trimmed
        expense.amountCents = amountMinor
        expense.paidBy = paidBy
        expense.splitType = splitType
        expense.shares = shares
        expense.date = date
        expense.currency = isForeign ? currency : nil
        expense.groupAmountCents = isForeign ? estimate : nil
        return expense
    }

    private var shares: [SplitShare] {
        let people = members.filter { included.contains($0.id) }
        switch splitType {
        case .equal:
            return people.map { SplitShare(memberID: $0.id, value: 1) }
        case .exact:
            return parsed(people) { Money.minorUnits(from: $0, currency: currency) }
        case .percentage:
            return parsed(people) { Money.minorUnits(from: $0, currency: "HKD") } // 50 → 5000 basis points
        case .shares:
            return parsed(people) { Int($0.trimmingCharacters(in: .whitespaces)) }
        }
    }

    private func parsed(_ people: [SplitMember], _ convert: (String) -> Int?) -> [SplitShare] {
        people.compactMap { member in
            guard let text = values[member.id], let value = convert(text), value > 0 else { return nil }
            return SplitShare(memberID: member.id, value: value)
        }
    }

    private var validationError: String? {
        guard let draft else { return nil }
        do {
            _ = try SplitEngine.owed(by: draft)
            return nil
        } catch SplitEngine.SplitError.exactDoesNotAddUp(let expected, let actual) {
            let gap = expected - actual
            return gap > 0 ? "\(Money.format(gap, currency)) left to assign" : "\(Money.format(-gap, currency)) too much"
        } catch SplitEngine.SplitError.percentagesDoNotAddUp(let actual) {
            return "Adds up to \((Decimal(actual) / 100).formatted())%, needs 100%"
        } catch {
            return "Include at least one person"
        }
    }

    // "¥850 each (≈ HK$42.50) · 4 of 5 people"
    private var summary: String {
        if let validationError { return validationError }
        guard let draft, let owed = try? SplitEngine.owed(by: draft) else {
            return "Enter what it was for and the amount."
        }
        let count = "\(owed.count) of \(members.count) people"
        if splitType == .equal, let part = owed.values.max() {
            var text = "\(Money.format(part, currency)) each"
            if isForeign, let rate {
                text += " (≈ \(Money.format(Money.convert(part, from: currency, to: groupCurrency, rate: rate), groupCurrency)))"
            }
            return "\(text) · \(count)"
        }
        return "Adds up · \(count)"
    }

    private var placeholder: String {
        switch splitType {
        case .exact: Money.format(0, currency)
        case .percentage: "0%"
        default: "1"
        }
    }

    private func label(_ member: SplitMember) -> String {
        member.id == me ? "You" : String(member.displayName.split(separator: " ").first ?? "")
    }

    private func save() {
        guard let expense = draft, validationError == nil else { return }
        store.save(expense, in: groupID)
        if expense.currency != nil && expense.groupAmountCents == nil {
            Task { await store.fillMissingEstimates() }
        }
        if let onSaved { onSaved(expense) } else { dismiss() }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        currency = groupCurrency
        included = Set(members.map(\.id))
        guard let editing else {
            paidBy = me
            if let prefill {
                title = prefill.title
                amount = Money.editableText(prefill.amountCents, "HKD")
                date = prefill.date
            } else {
                amountFocused = true
            }
            return
        }
        title = editing.title
        currency = editing.currency ?? groupCurrency
        amount = Money.editableText(editing.amountCents, currency)
        date = editing.date
        paidBy = editing.paidBy
        splitType = editing.splitType
        included = Set(editing.shares.map(\.memberID))
        for share in editing.shares {
            values[share.memberID] = switch editing.splitType {
            case .exact: Money.editableText(share.value, currency)
            case .percentage: Money.editableText(share.value, "HKD")
            default: "\(share.value)"
            }
        }
    }
}

// "For  Taxi to Shinjuku": a grey label column, then the field.
private struct FormRowStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.label
                .foregroundStyle(.secondary)
                .frame(width: 84, alignment: .leading)
            configuration.content
        }
    }
}

// Every currency with daily rates: a list with a checkmark.
struct CurrencyPickerView: View {
    @Binding var selection: String

    @Environment(\.dismiss)
    private var dismiss

    var body: some View {
        List(Money.currencies, id: \.self) { code in
            Button {
                selection = code
                dismiss()
            } label: {
                HStack {
                    Text(code).font(.body.weight(.semibold)).frame(width: 52, alignment: .leading)
                    Text(Money.name(code)).foregroundStyle(.secondary)
                    Spacer()
                    if selection == code {
                        Image(systemName: "checkmark").fontWeight(.semibold)
                    }
                }
            }
            .foregroundStyle(.primary)
            .accessibilityAddTraits(selection == code ? .isSelected : [])
        }
        .navigationTitle("Currency")
        .navigationBarTitleDisplayMode(.inline)
    }
}
