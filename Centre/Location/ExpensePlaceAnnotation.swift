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

    // What the user sees: "Social Corner · Morningside Café".
    // Presentation only; equality never establishes recipient ownership.
    static func displayText(in value: String) -> String {
        let recipient = merchant(in: value)
        guard let place = place(in: value) else { return value }
        let placeName = catalogName(for: place) ?? place
        if recipient.isEmpty || recipient == place || recipient == placeName {
            return placeName
        }
        return "\(recipient) · \(placeName)"
    }

    // The place alone, as the user sees it: "Morningside Café".
    static func placeName(in value: String) -> String? {
        guard let place = place(in: value) else { return nil }
        return catalogName(for: place) ?? place
    }

    // "MC — Café" → "Morningside Café" when one catalog place offers that
    // service in the group, otherwise a generic "New Asia Canteen".
    // Uses all bundled pins, so laundry and air-con never lose their name.
    private static func catalogName(for place: String) -> String? {
        let parts = place.components(separatedBy: " — ")
        guard parts.count == 2,
              let group = CentrePlaceGroup(rawValue: parts[0]) else {
            return nil
        }
        let names = Set(
            (CentrePlaceCatalog.bundledPlaces + LearnedVendingMachines.places)
                .filter { $0.group == group }
                .filter { $0.services.contains { $0.rawValue == parts[1] } }
                .map(\.name)
        )
        return names.count == 1 ? names.first : "\(group.shortName) \(parts[1])"
    }

    private static func normalized(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
