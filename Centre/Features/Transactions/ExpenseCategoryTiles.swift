import SwiftUI

// Category picker on Add/Edit expense: round tinted icons, four per row.
// The seven common categories show first, then "More" opens the rest.
struct ExpenseCategoryTiles: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let selectedCategory: String
    let suggestedCategories: [String]
    let onSelect: (String) -> Void

    @State private var showingAll = false

    static let primaryCategories = [
        "Food", "Groceries", "Transport", "Shopping",
        "Entertainment", "Bills", "Health"
    ]

    // The full canonical list in its existing order. An unknown saved
    // category stays visible without renaming it.
    var categories: [String] {
        CentreOptions.categoryChoices(including: selectedCategory)
    }

    private var hiddenCategories: [String] {
        categories.filter { !Self.primaryCategories.contains($0) }
    }

    private var columns: [GridItem] {
        let count: Int
        if dynamicTypeSize.isAccessibilitySize {
            count = 2
        } else {
            count = dynamicTypeSize >= .xxLarge ? 3 : 4
        }
        return Array(repeating: GridItem(.flexible(minimum: 0), spacing: 4), count: count)
    }

    var body: some View {
        LazyVGrid(columns: columns, alignment: .center, spacing: 12) {
            ForEach(showingAll ? categories : Self.primaryCategories, id: \.self) { category in
                CategoryCircle(
                    title: category,
                    symbol: categorySymbol(category),
                    color: categoryColor(category),
                    isSelected: selectedCategory == category,
                    isSuggested: suggestedCategories.contains(category)
                ) {
                    onSelect(category)
                }
            }
            moreButton
        }
        // Recreate lazy layout when text size changes so cached row heights
        // cannot leave a selected tile blank during a live accessibility change.
        .id(dynamicTypeSize)
        .padding(.vertical, 4)
        .animation(reduceMotion ? nil : .snappy, value: showingAll)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Category, choose one")
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Collapsed with a hidden category chosen (Other is the usual default),
    // the last circle shows that choice so the selection is never hidden.
    @ViewBuilder private var moreButton: some View {
        if showingAll {
            CategoryCircle(
                title: "Less",
                symbol: "chevron.up",
                color: .secondary,
                isSelected: false,
                isSuggested: false,
                isNeutral: true
            ) { showingAll = false }
        } else if hiddenCategories.contains(selectedCategory) {
            CategoryCircle(
                title: selectedCategory,
                symbol: categorySymbol(selectedCategory),
                color: categoryColor(selectedCategory),
                isSelected: true,
                isSuggested: false,
                accessibilityHint: "Shows all categories"
            ) { showingAll = true }
        } else {
            CategoryCircle(
                title: "More",
                symbol: "ellipsis",
                color: .secondary,
                isSelected: false,
                isSuggested: hiddenCategories.contains(where: suggestedCategories.contains),
                isNeutral: true,
                accessibilityHint: "Shows all categories"
            ) { showingAll = true }
        }
    }
}

private struct CategoryCircle: View {
    let title: String
    let symbol: String
    let color: Color
    let isSelected: Bool
    let isSuggested: Bool
    var isNeutral = false
    var accessibilityHint: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(fill)
                    Image(systemName: symbol)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(isSelected ? Color.white : (isNeutral ? Color.secondary : color))
                }
                .frame(width: 52, height: 52)
                .padding(3)
                .overlay {
                    if isSelected {
                        Circle().strokeBorder(color, lineWidth: 2)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isSuggested && !isSelected {
                        Image(systemName: "sparkle")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color(.systemBackground))
                            .frame(width: 18, height: 18)
                            .background(Color.primary, in: Circle())
                            .accessibilityHidden(true)
                    }
                }

                Text(title)
                    .font(.caption.weight(isSelected ? .bold : .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint(hintText)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var fill: Color {
        if isSelected { return color }
        return isNeutral ? Color.primary.opacity(0.08) : color.opacity(0.18)
    }

    private var hintText: Text {
        if let accessibilityHint { return Text(accessibilityHint) }
        return isSuggested ? Text("Suggested for this venue. Select category") : Text("Select category")
    }
}
