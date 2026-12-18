import SwiftUI

// Every shop near an Octopus payment that needs details, for a mall with
// dozens of them: search by name, filter by category, in the order given.
// A name that isn't in the list can be typed and used as a new shop.
struct NearbyShopsSheet: View {
    @Environment(\.dismiss)
    private var dismiss

    let shops: [NearbyShop]
    let onSelect: (NearbyShop) -> Void

    @State private var search = ""
    @State private var category: String?

    // Only the categories these shops have, in Centre's usual order.
    private var categories: [String] {
        let present = Set(shops.map(NearbyShopRow.category(of:)))
        let known = CentreOptions.categories.filter(present.contains)
        let others = present.subtracting(known).sorted()
        return known + others
    }

    private var query: String {
        search.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var matches: [NearbyShop] {
        shops.filter { shop in
            (category == nil || NearbyShopRow.category(of: shop) == category)
                && (query.isEmpty || shop.displayName.localizedCaseInsensitiveContains(query))
        }
    }

    // The typed name, when no shop already has it. Ignores the chip.
    private var typedName: String? {
        let name = String(query.prefix(80))
        guard !name.isEmpty,
              !shops.contains(where: { MerchantNameMatcher.sameShop($0.displayName, name) })
        else { return nil }
        return name
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(matches.indices, id: \.self) { index in
                        let shop = matches[index]
                        NearbyShopRow(shop: shop) {
                            onSelect(shop)
                            dismiss()
                        }
                    }
                } footer: {
                    if matches.contains(where: { $0.source == .google }) {
                        Text("Google Maps")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if let typedName {
                    Section {
                        TypedShopRow(name: typedName) {
                            onSelect(NearbyShop(
                                name: typedName, distance: 0, googlePlaceID: nil,
                                source: .listed, keptName: typedName
                            ))
                            dismiss()
                        }
                    }
                }
            }
            .listSectionSpacing(.compact)
            .contentMargins(.top, 8, for: .scrollContent)
            // Chips sit right under the nav bar, ~8 pt above and below.
            .safeAreaBar(edge: .top, spacing: 0) {
                if categories.count > 1 {
                    filterRow
                        .padding(.vertical, 8)
                }
            }
            .overlay {
                if matches.isEmpty, query.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
            .searchable(text: $search, prompt: "Search or type a shop")
            .navigationTitle("Nearby")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .tint(.primary)
        .presentationDetents([.medium, .large])
    }

    private var filterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                CentreChip(title: "All", isSelected: category == nil) {
                    category = nil
                }
                ForEach(categories, id: \.self) { name in
                    CentreChip(title: name, isSelected: category == name) {
                        category = category == name ? nil : name
                    }
                }
            }
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
    }
}

// One nearby shop: category icon, name, "Food · 12 m". Used inline on the
// detail screen and in the sheet.
struct NearbyShopRow: View {
    let shop: NearbyShop
    let action: () -> Void

    static func category(of shop: NearbyShop) -> String {
        shop.category ?? "Other"
    }

    // Under 10 m reads "<10 m"; otherwise to the nearest 5 m.
    static func roundedDistance(_ metres: Double) -> Int? {
        metres < 10 ? nil : Int((metres / 5).rounded()) * 5
    }

    static func distanceText(_ metres: Double) -> String {
        roundedDistance(metres).map { "\($0) m" } ?? "<10 m"
    }

    static func distanceSpoken(_ metres: Double) -> String {
        roundedDistance(metres).map { "\($0) metres" } ?? "under 10 metres"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                CategoryIcon(category: Self.category(of: shop), size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(shop.displayName)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text("\(shop.category ?? "Shop") · \(Self.distanceText(shop.distance))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(shop.displayName), \(shop.category ?? "Shop"), \(Self.distanceSpoken(shop.distance))"
        )
        .accessibilityAddTraits(.isButton)
    }
}

// "Use “Name”": saves a typed name as a new shop. Looks like NearbyShopRow.
struct TypedShopRow: View {
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "plus")
                    .font(.system(size: 36 * 0.42, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 36, height: 36)
                    .background(
                        Color(.tertiarySystemFill),
                        in: RoundedRectangle(cornerRadius: 36 * 0.325, style: .continuous)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text("Use “\(name)”")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text("Add as a new shop")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Use \(name) as a new shop")
        .accessibilityAddTraits(.isButton)
    }
}

// Three redacted NearbyShopRows that pulse gently while shops load.
struct NearbyShopPlaceholderRows: View {
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    @State private var dimmed = false

    private static let samples = [
        NearbyShop(name: "Nearby shop name", distance: 20, googlePlaceID: nil, source: .apple, category: "Food"),
        NearbyShop(name: "Another shop", distance: 30, googlePlaceID: nil, source: .apple, category: "Shopping"),
        NearbyShop(name: "A third shop here", distance: 40, googlePlaceID: nil, source: .apple, category: "Groceries")
    ]

    var body: some View {
        ForEach(Self.samples.indices, id: \.self) { index in
            NearbyShopRow(shop: Self.samples[index]) {}
                .redacted(reason: .placeholder)
                .disabled(true)
                .opacity(dimmed ? 0.45 : 1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Finding nearby shops")
                .accessibilityRemoveTraits(.isButton)
                .accessibilityHidden(index > 0)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                dimmed = true
            }
        }
        .onChange(of: reduceMotion) {
            if reduceMotion { dimmed = false }
        }
    }
}

#Preview("Typed shop row") {
    List {
        TypedShopRow(name: "Lucky Noodle Bar") {}
    }
}

#Preview("Nearby shops") {
    let shops: [(String, Double, String?, NearbyShop.Source)] = [
        ("Ming Court", 12, "Food", .google),
        ("Wellcome", 4, "Groceries", .apple),
        ("Uniqlo", 27, "Shopping", .google),
        ("Broadway Cinema", 41, "Entertainment", .google),
        ("Watsons", 18, "Health", .listed),
        ("Pacific Coffee", 22, "Food", .google),
        ("A very long shop name that should truncate on one line", 33, nil, .apple),
        ("Mannings", 56, "Health", .google)
    ]
    NearbyShopsSheet(
        shops: shops.map {
            NearbyShop(name: $0.0, distance: $0.1, googlePlaceID: nil, source: $0.3, category: $0.2)
        },
        onSelect: { _ in }
    )
}
