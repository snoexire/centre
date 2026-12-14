import SwiftUI

// Pick the currency an expense was paid in: a checkmark list, with a
// search box for the long tail. Hong Kong dollars and the usual travel
// currencies come first.
struct CurrencyPickerSheet: View {
    @Environment(\.dismiss)
    private var dismiss

    let selected: String
    let onSelect: (String) -> Void

    @State private var search = ""

    private var matches: [String] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return Money.currencies }
        return Money.currencies.filter {
            $0.localizedCaseInsensitiveContains(query)
                || Money.name($0).localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List(matches, id: \.self) { code in
                Button {
                    onSelect(code)
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Money.name(code))
                                .foregroundStyle(.primary)
                            Text("\(code) · \(Money.symbol(code))")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if code == selected {
                            Image(systemName: "checkmark")
                                .fontWeight(.semibold)
                                .foregroundStyle(.primary)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .accessibilityAddTraits(code == selected ? .isSelected : [])
            }
            .searchable(text: $search, prompt: "Search currencies")
            .navigationTitle("Currency")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .tint(.primary)
        .presentationDetents([.large])
    }
}
