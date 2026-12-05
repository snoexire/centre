import SwiftUI

// Add or edit a group expense, split equally, by exact amounts,
// by percentage or by shares. SplitEngine checks it adds up.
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
    @State private var paidBy: UUID?
    @State private var splitType = SplitType.equal
    @State private var included: Set<UUID> = []
    @State private var values: [UUID: String] = [:]
    @State private var loaded = false

    private var ledger: SplitLedger? { store.groups[groupID] }

    private var members: [SplitMember] {
        (ledger?.members.values.map { $0 } ?? []).sorted { $0.displayName < $1.displayName }
    }

    var body: some View {
        Form {
            Section {
                TextField("What was it? Hotpot, taxi…", text: $title)
                TextField("Amount (HK$)", text: $amount)
                    .keyboardType(.decimalPad)
                Picker("Paid by", selection: $paidBy) {
                    ForEach(members) { member in
                        Text(label(member)).tag(Optional(member.id))
                    }
                }
            }

            Section {
                Picker("Split", selection: $splitType) {
                    Text("Equally").tag(SplitType.equal)
                    Text("HK$").tag(SplitType.exact)
                    Text("%").tag(SplitType.percentage)
                    Text("Shares").tag(SplitType.shares)
                }
                .pickerStyle(.segmented)

                ForEach(members) { member in
                    if splitType == .equal {
                        Toggle(label(member), isOn: Binding(
                            get: { included.contains(member.id) },
                            set: { if $0 { included.insert(member.id) } else { included.remove(member.id) } }
                        ))
                    } else {
                        LabeledContent(label(member)) {
                            TextField(placeholder, text: Binding(
                                get: { values[member.id] ?? "" },
                                set: { values[member.id] = $0 }
                            ))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                        }
                    }
                }
            } header: {
                Text("Split")
            } footer: {
                Text(status)
                    .foregroundStyle(validationError == nil ? Color.secondary : Color.orange)
            }

            if editing != nil {
                Section {
                    Button("Delete Expense", role: .destructive) {
                        if let editing { store.delete(editing, in: groupID) }
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(editing == nil ? "Add Expense" : "Edit Expense")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    if let expense = draft, validationError == nil {
                        store.save(expense, in: groupID)
                        if let onSaved { onSaved(expense) } else { dismiss() }
                    }
                }
                .disabled(draft == nil || validationError != nil)
            }
        }
        .onAppear(perform: load)
    }

    // MARK: - Building the expense

    private var amountCents: Int? { Self.cents(from: amount) }

    private var draft: SplitExpense? {
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, let amountCents, let paidBy else { return nil }
        var expense = editing ?? SplitExpense(title: trimmed, amountCents: amountCents, paidBy: paidBy,
                                              splitType: splitType, shares: [],
                                              date: prefill?.date ?? Date())
        expense.title = trimmed
        expense.amountCents = amountCents
        expense.paidBy = paidBy
        expense.splitType = splitType
        expense.shares = shares
        return expense
    }

    private var shares: [SplitShare] {
        switch splitType {
        case .equal:
            return members.filter { included.contains($0.id) }.map { SplitShare(memberID: $0.id, value: 1) }
        case .exact:
            return parsed { Self.cents(from: $0) }
        case .percentage:
            return parsed { Self.cents(from: $0) } // 50 → 5000 basis points
        case .shares:
            return parsed { Int($0.trimmingCharacters(in: .whitespaces)) }
        }
    }

    private func parsed(_ convert: (String) -> Int?) -> [SplitShare] {
        members.compactMap { member in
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
            return gap > 0 ? "\(hkd(gap)) left to assign" : "\(hkd(-gap)) too much"
        } catch SplitEngine.SplitError.percentagesDoNotAddUp(let actual) {
            return "Adds up to \((Decimal(actual) / 100).formatted())%, needs 100%"
        } catch {
            return "Include at least one person"
        }
    }

    private var status: String {
        if let validationError { return validationError }
        guard let draft, let owed = try? SplitEngine.owed(by: draft) else {
            return "Enter a name and amount."
        }
        return members.compactMap { member in
            owed[member.id].map { "\(label(member)) \(hkd($0))" }
        }.joined(separator: " · ")
    }

    private var placeholder: String {
        switch splitType {
        case .exact: "HK$0.00"
        case .percentage: "0%"
        default: "1"
        }
    }

    private func label(_ member: SplitMember) -> String {
        member.id == store.me(in: groupID) ? "You" : member.displayName
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        included = Set(members.map(\.id))
        guard let editing else {
            paidBy = store.me(in: groupID)
            if let prefill {
                title = prefill.title
                amount = (Decimal(prefill.amountCents) / 100).formatted(
                    .number.grouping(.never).locale(Locale(identifier: "en_US_POSIX"))
                )
            }
            return
        }
        title = editing.title
        amount = (Decimal(editing.amountCents) / 100).formatted()
        paidBy = editing.paidBy
        splitType = editing.splitType
        included = Set(editing.shares.map(\.memberID))
        for share in editing.shares {
            values[share.memberID] = switch editing.splitType {
            case .exact, .percentage: (Decimal(share.value) / 100).formatted()
            default: "\(share.value)"
            }
        }
    }

    // "12.5" → 1250. Rejects more than 2 decimals and silly sizes.
    static func cents(from text: String) -> Int? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "")
        guard let decimal = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX")),
              decimal > 0, decimal < 10_000_000 else { return nil }
        let scaled = decimal * 100
        var rounded = scaled
        var copy = scaled
        NSDecimalRound(&rounded, &copy, 0, .plain)
        guard rounded == scaled else { return nil }
        return NSDecimalNumber(decimal: rounded).intValue
    }
}
