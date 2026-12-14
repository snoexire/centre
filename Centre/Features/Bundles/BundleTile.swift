import SwiftUI

// MARK: - Tile

// A bundle's icon: a rounded square in its colour with a white symbol,
// like the category icons.
struct BundleTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                color,
                in: RoundedRectangle(cornerRadius: size * 0.325, style: .continuous)
            )
            .accessibilityHidden(true)
    }
}

extension CentreBundle {
    var tile: BundleTile { BundleTile(symbol: symbol, color: color) }

    func tile(size: CGFloat) -> BundleTile {
        BundleTile(symbol: symbol, color: color, size: size)
    }
}
