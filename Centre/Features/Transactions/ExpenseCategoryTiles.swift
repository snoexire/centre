import SwiftUI

struct ExpenseCategoryTiles: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let selectedCategory: String
    let suggestedCategories: [String]
    let onSelect: (String) -> Void

    // The tile source always includes the full canonical list in its existing
    // order. An unknown saved category remains visible without renaming it.
    var categories: [String] {
        CentreOptions.categoryChoices(including: selectedCategory)
    }

    private var columns: [GridItem] {
        if dynamicTypeSize.isAccessibilitySize {
            return [GridItem(.flexible())]
        }
        let count = dynamicTypeSize >= .xxLarge ? 2 : 4
        return Array(repeating: GridItem(.flexible(minimum: 0), spacing: 8), count: count)
    }

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            ForEach(categories, id: \.self) { category in
                ExpenseCategoryTile(
                    category: category,
                    isSelected: selectedCategory == category,
                    isSuggested: suggestedCategories.contains(category),
                    onSelect: onSelect
                )
            }
        }
        // Recreate lazy layout when text size changes so cached row heights
        // cannot leave a selected tile blank during a live accessibility change.
        .id(dynamicTypeSize)
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Category, choose one")
    }
}

private struct ExpenseCategoryTile: View {
    let category: String
    let isSelected: Bool
    let isSuggested: Bool
    let onSelect: (String) -> Void

    var body: some View {
        // An explicit action records ownership even for the currently selected tile.
        Button {
            onSelect(category)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: categorySymbol(category))
                        .font(.body)
                        .foregroundStyle(categoryColor(category))
                    Spacer(minLength: 4)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.caption)
                }
                Text(category)
                    .font(.caption.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                if isSuggested {
                    Text("Suggested")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 76, alignment: .topLeading)
            .foregroundStyle(.tint)
            .background(
                Color.accentColor.opacity(isSelected ? 0.15 : 0.05),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(
                        isSelected ? Color.accentColor : Color.secondary.opacity(0.25),
                        lineWidth: isSelected ? 2 : 1
                    )
            }
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(category)
        .accessibilityHint(isSuggested ? Text("Suggested for this venue. Select category") : Text("Select category"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
