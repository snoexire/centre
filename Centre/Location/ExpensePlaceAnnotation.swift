import Foundation

enum ExpensePlaceAnnotation {
    private static let marker = " · Place: "
    private static let standalonePrefix = "Place: "

    // What the parsers call a payment when the notification names no one
    // (Octopus never does). Shown only until a place is known.
    static let unnamedRecipients: Set<String> = ["Octopus purchase"]

    static func isUnnamed(_ recipient: String) -> Bool {
        let trimmed = recipient.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || unnamedRecipients.contains(trimmed)
    }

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
        guard let place = nonEmpty(place) else {
            return baseMerchant
        }

        guard !baseMerchant.isEmpty else {
            return "Place: \(place)"
        }

        return "\(baseMerchant)\(marker)\(place)"
    }

    static func merchant(in value: String) -> String {
        if value.hasPrefix(standalonePrefix),
           nonEmpty(String(value.dropFirst(standalonePrefix.count))) != nil {
            return ""
        }
        return value.components(separatedBy: marker).first ?? value
    }

    static func place(in merchant: String) -> String? {
        guard let markerRange = merchant.range(of: marker, options: .backwards) else {
            guard merchant.hasPrefix(standalonePrefix) else { return nil }
            return nonEmpty(String(merchant.dropFirst(standalonePrefix.count)))
        }

        let place = String(merchant[markerRange.upperBound...])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return place.isEmpty ? nil : place
    }

    static func group(in merchant: String) -> CentrePlaceGroup? {
        place(in: merchant).flatMap(parts(of:))?.group
    }

    // "NA — Canteen" → NA and Canteen; nil for a group alone or free text.
    static func choice(inPlace place: String) -> CentrePlaceChoice? {
        guard let parts = parts(of: place),
              let serviceText = parts.service,
              let service = CentrePlaceService(rawValue: serviceText) else {
            return nil
        }
        return CentrePlaceChoice(group: parts.group, service: service)
    }

    // The one reader of the "Group — Service" text that applying(group:) writes.
    // "NA — Canteen" → (NA, "Canteen"); "NA" → (NA, nil).
    private static func parts(of place: String) -> (group: CentrePlaceGroup, service: String?)? {
        let pieces = place.split(separator: "—", maxSplits: 1).map {
            String($0).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let first = pieces.first,
              let group = CentrePlaceGroup(rawValue: first) else {
            return nil
        }
        return (group, pieces.count == 2 ? nonEmpty(pieces[1]) : nil)
    }

    // What the user sees: "Social Corner · Morningside Café", or the place
    // alone when no one is named ("Morningside College · Laundry").
    // Presentation only; equality never establishes recipient ownership.
    static func displayText(in value: String) -> String {
        let recipient = merchant(in: value)
        guard let place = place(in: value) else { return value }
        let placeName = catalogName(for: place) ?? place
        if isUnnamed(recipient) || recipient == place || recipient == placeName {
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
    // Laundry and air-con are named with the college ("Morningside
    // College · Laundry"), as their pin is the college itself.
    // Uses all bundled pins, so laundry and air-con never lose their name.
    private static func catalogName(for place: String) -> String? {
        guard let parts = parts(of: place), let serviceText = parts.service else {
            return nil
        }
        let group = parts.group
        if let service = CentrePlaceService(rawValue: serviceText),
           service == .laundry || service == .airConditioning {
            return "\(group.name) · \(service.rawValue)"
        }
        func names(_ places: [CentrePlace]) -> Set<String> {
            Set(
                places
                    .filter { $0.group == group }
                    .filter { $0.services.contains { $0.rawValue == serviceText } }
                    .map(\.name)
            )
        }
        // Built-in names first, so a learned spot never hides a real name.
        let bundled = names(CentrePlaceCatalog.bundledPlaces)
        let found = bundled.isEmpty ? names(LearnedPlaces.spotPlaces) : bundled
        if found.count == 1 { return found.first }
        // Matches learned pins: "New Asia Vending Machine".
        let generic = serviceText == CentrePlaceService.vendingMachine.rawValue
            ? "Vending Machine"
            : serviceText
        return "\(group.shortName) \(generic)"
    }

    // Trimmed text, or nil when empty. Also used by ExpensePlaceSelection.
    static func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
