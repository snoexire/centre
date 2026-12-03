import Foundation

enum ExpensePlaceAnnotation {
    private static let marker = " · Place: "
    private static let standalonePrefix = "Place: "

    static func applying(
        group: CentrePlaceGroup,
        service: String? = nil,
        preserving merchant: String
    ) -> String {
        let place = [group.rawValue, service]
            .compactMap { $0 }
            .joined(separator: " — ")
        return applying(place: place, preserving: merchant)
    }

    static func applying(
        place: String?,
        preserving merchant: String
    ) -> String {
        let baseMerchant = self.merchant(in: merchant)
        guard let place = normalized(place) else {
            return baseMerchant
        }

        guard !baseMerchant.isEmpty else {
            return "Place: \(place)"
        }

        return "\(baseMerchant)\(marker)\(place)"
    }

    static func merchant(in value: String) -> String {
        if value.hasPrefix(standalonePrefix),
           normalized(String(value.dropFirst(standalonePrefix.count))) != nil {
            return ""
        }
        return value.components(separatedBy: marker).first ?? value
    }

    static func place(in merchant: String) -> String? {
        guard let markerRange = merchant.range(of: marker, options: .backwards) else {
            guard merchant.hasPrefix(standalonePrefix) else { return nil }
            return normalized(String(merchant.dropFirst(standalonePrefix.count)))
        }

        let place = String(merchant[markerRange.upperBound...])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return place.isEmpty ? nil : place
    }

    static func group(in merchant: String) -> CentrePlaceGroup? {
        guard let annotation = place(in: merchant) else { return nil }
        let groupValue = annotation
            .split(separator: "—", maxSplits: 1)
            .first
            .map {
                String($0).trimmingCharacters(in: .whitespacesAndNewlines)
            }

        guard let groupValue else { return nil }
        return CentrePlaceGroup(rawValue: groupValue)
    }

    // Presentation deduplication only; equality never establishes recipient ownership.
    static func displayText(in value: String) -> String {
        let recipient = merchant(in: value)
        guard let place = place(in: value) else { return value }
        if recipient.isEmpty || recipient == place {
            return place
        }
        return value
    }

    private static func normalized(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
