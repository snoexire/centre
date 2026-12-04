import Foundation

// Turns a Wallet notification into a payment. Octopus has its own format;
// card notifications go through CardNotificationParser once their label
// is approved in Cards to record.
enum WalletNotificationRouter {
    struct Payment: Equatable {
        let amountInCents: Int
        let currencyCode: String
        let merchant: String
        let category: String
        let paymentMethod: String
        let date: Date
        let parserID: String

        func with(paymentMethod: String) -> Payment {
            Payment(
                amountInCents: amountInCents,
                currencyCode: currencyCode,
                merchant: merchant,
                category: category,
                paymentMethod: paymentMethod,
                date: date,
                parserID: parserID
            )
        }
    }

    enum IgnoreReason: Equatable {
        case journeyInProgress
    }

    enum Result: Equatable {
        case payment(Payment)
        case ignored(IgnoreReason)
        case unsupported
    }

    static func parse(
        title: String,
        subtitle: String,
        body: String,
        date: Date
    ) -> Result {
        OctopusNotificationParser.parse(
            title: title,
            subtitle: subtitle,
            date: date
        )
    }
}
