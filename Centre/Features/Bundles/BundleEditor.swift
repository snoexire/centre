import SwiftUI
import SwiftData

// MARK: - New / edit bundle

struct BundleEditor: View {
    // nil creates a new bundle.
    var bundle: CentreBundle?
    var onSave: (CentreBundle) -> Void

    @Environment(\.modelContext)
    private var context

    @Environment(\.dismiss)
    private var dismiss

    @State private var name = ""
    @State private var symbol = BundleStyle.symbols[0]
    @State private var colorName = BundleStyle.colorNames[0]
    @State private var loaded = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 4)

    var body: some View {
        Form {
            Section {
                HStack {
                    Spacer()
                    BundleTile(symbol: symbol, color: BundleStyle.color(named: colorName), size: 84)
                    Spacer()
                }
                .listRowBackground(Color.clear)
            }

            Section {
                TextField("Name, like Japan trip", text: $name)
                    .font(.headline)
            }

            Section("Colour") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                    ForEach(BundleStyle.colorNames, id: \.self) { name in
                        Button {
                            colorName = name
                        } label: {
                            Circle()
                                .fill(BundleStyle.color(named: name))
                                .frame(width: 36, height: 36)
                                .overlay {
                                    if colorName == name {
                                        Image(systemName: "checkmark")
                                            .font(.subheadline.bold())
                                            .foregroundStyle(.white)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(name.capitalized)
                        .accessibilityAddTraits(colorName == name ? .isSelected : [])
                    }
                }
                .padding(.vertical, 6)
            }

            Section("Icon") {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(BundleStyle.symbols, id: \.self) { item in
                        Button {
                            symbol = item
                        } label: {
                            Image(systemName: item)
                                .font(.title3)
                                .frame(width: 52, height: 52)
                                .foregroundStyle(symbol == item ? .white : .primary)
                                .background(
                                    symbol == item
                                        ? AnyShapeStyle(BundleStyle.color(named: colorName))
                                        : AnyShapeStyle(Color(.tertiarySystemFill)),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item)
                        .accessibilityAddTraits(symbol == item ? .isSelected : [])
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .navigationTitle(bundle == nil ? "New Bundle" : "Edit Bundle")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(bundle == nil ? "Create" : "Save") { save() }
                    .disabled(trimmedName.isEmpty)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let bundle {
                name = bundle.name
                symbol = bundle.symbol
                colorName = bundle.colorName
            }
        }
    }

    private var trimmedName: String {
        String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
    }

    private func save() {
        let target: CentreBundle
        if let bundle {
            target = bundle
            target.name = trimmedName
            target.symbol = symbol
            target.colorName = colorName
        } else {
            target = CentreBundle(name: trimmedName, symbol: symbol, colorName: colorName)
            context.insert(target)
        }
        try? context.save()
        onSave(target)
    }
}
