import Foundation
import SwiftData

@Model
final class CentreExpense {
    var notificationID: String = UUID().uuidString
    var amountInCents: Int
    var merchant: String
    var category: String
    var paymentMethod: String
    var date: Date

    var latitude: Double? = nil
    var longitude: Double? = nil
    var locationAccuracy: Double? = nil
    var locationCapturedAt: Date? = nil

    // MTR only: where the journey began, from the Octopus
    // "Trip in Progress" notification. The location above is the exit.
    var journeyStartLatitude: Double? = nil
    var journeyStartLongitude: Double? = nil
    var journeyStartAccuracy: Double? = nil

    // Set when this payment was split with a group: the Split group and
    // the group expense made from it. The payment itself stays private.
    var splitGroupID: String? = nil
    var splitExpenseID: String? = nil
    // Put in a group several at once, before choosing how it's split:
    // where it came from ("Transactions" or a bundle's name). While
    // splitGroupID is set and splitExpenseID isn't, it waits on this
    // phone only and isn't counted in the group.
    var splitSource: String? = nil

    var isWaitingForSplit: Bool { splitGroupID != nil && splitExpenseID == nil }

    // The bundle this payment is in (CentreBundle.id), if any.
    var bundleID: String? = nil

    // Card payments: the card's normalised Wallet label (for example
    // "hsbc red"), so Cards to record can show each card's month.
    // Empty for Octopus, manual entries and payments from older builds.
    var paymentSourceLabel: String? = nil

    // Paid in another currency (a Japan trip, Suica): what was really
    // paid, in that currency's smallest unit, and the rate used for the
    // HK$ estimate. amountInCents is always the HK$ figure, so budgets,
    // bundles and totals need no changes. A currency with no rate yet is
    // "waiting for a rate": amountInCents is 0 until it's filled in.
    var originalAmountMinor: Int? = nil
    var originalCurrency: String? = nil
    var rateToHKD: Double? = nil

    var isForeign: Bool {
        guard let originalCurrency else { return false }
        return originalCurrency != "HKD"
    }
    var isWaitingForRate: Bool { isForeign && rateToHKD == nil }

    // "¥3,400" for a foreign payment, nil for HK$.
    var originalAmountText: String? {
        guard isForeign, let originalCurrency, let originalAmountMinor else { return nil }
        return Money.format(originalAmountMinor, originalCurrency)
    }

    // Off campus: the area the payment was made in ("Mong Kok"), looked
    // up once with Apple Maps from the saved location.
    var areaName: String? = nil
    var placeLookupAt: Date? = nil
    var googlePlaceID: String? = nil
    var countryCode: String? = nil

    init(
        amountInCents: Int,
        merchant: String,
        category: String,
        paymentMethod: String,
        date: Date
    ) {
        self.amountInCents = amountInCents
        self.merchant = merchant
        self.category = category
        self.paymentMethod = paymentMethod
        self.date = date
    }
}
