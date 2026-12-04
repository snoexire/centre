import Observation
import StoreKit

// One-time "Support Centre" purchases. All three tiers unlock the same
// extras; Centre itself stays free. Product IDs must match App Store
// Connect and the Centre.storekit test file.
@Observable
@MainActor
final class SupporterStore {
    struct Tier: Identifiable {
        let id: String
        let name: String
        let fallbackPrice: String
    }

    static let tiers = [
        Tier(id: "centre.support.milktea", name: "A milk tea", fallbackPrice: "HK$15"),
        Tier(id: "centre.support.lunch", name: "A lunch set", fallbackPrice: "HK$38"),
        Tier(id: "centre.support.dinner", name: "Dinner out", fallbackPrice: "HK$78")
    ]

    enum PurchaseState: Equatable {
        case idle, purchasing, pending, failed(String)
    }

    private(set) var products: [String: Product] = [:]
    private(set) var supportedWith: Transaction?
    private(set) var state: PurchaseState = .idle

    var isSupporter: Bool { supportedWith != nil }

    private var updates: Task<Void, Never>?

    init() {
        // Purchases finished outside the app (Ask to Buy, another device).
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                await self?.handle(result)
            }
        }
    }

    func load() async {
        if let loaded = try? await Product.products(for: Self.tiers.map(\.id)) {
            products = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
        }
        await refreshEntitlements()
    }

    func price(for tier: Tier) -> String {
        products[tier.id]?.displayPrice ?? tier.fallbackPrice
    }

    func purchase(_ tier: Tier) async {
        guard let product = products[tier.id] else {
            state = .failed("Purchases aren't available right now. Try again later.")
            return
        }
        state = .purchasing
        do {
            switch try await product.purchase() {
            case .success(let result):
                await handle(result)
                state = .idle
            case .pending:
                state = .pending
            case .userCancelled:
                state = .idle
            @unknown default:
                state = .idle
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func clearError() {
        if case .failed = state { state = .idle }
    }

    func restore() async {
        try? await AppStore.sync()
        await refreshEntitlements()
    }

    private func refreshEntitlements() async {
        var latest: Transaction?
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               Self.tiers.contains(where: { $0.id == transaction.productID }),
               transaction.revocationDate == nil {
                latest = transaction
            }
        }
        supportedWith = latest
    }

    // Only purchases Apple has verified count.
    private func handle(_ result: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = result else { return }
        await transaction.finish()
        await refreshEntitlements()
    }
}
