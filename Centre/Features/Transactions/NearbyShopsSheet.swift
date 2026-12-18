import SwiftUI

// Every shop near an Octopus payment that needs details, for a mall with
// dozens of them: search by name, filter by category, nearest first.
struct NearbyShopsSheet: View {
    @Environment(\.dismiss)
    private var dismiss

    let shops: [NearbyShop]
    let onSelect: (NearbyShop) -> Void

    @State private var search = ""
    @State private var category: String?

    private var sorted: [NearbyShop] {
        shops.sorted { $0.distance < $1.distance }
    }

    // Only the categories these shops have, in Centre's usual order.
    private var categories: [String] {
        let present = Set(shops.map(NearbyShopRow.category(of:)))
        let known = CentreOptions.categories.filter(present.contains)
        let others = present.subtracting(known).sorted()
        return known + others
    }

    private var matches: [NearbyShop] {
        let query = search.trimmingCharacters(in: .whitespaces)
        return sorted.filter { shop in
            (category == nil || NearbyShopRow.category(of: shop) == category)
                && (query.isEmpty || shop.displayName.localizedCaseInsensitiveContains(query))
        }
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
                if matches.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
            .searchable(text: $search, prompt: "Search shops")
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
