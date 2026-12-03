import Foundation

struct ExpensePlaceSelection: Equatable {
    // Preserve editing whitespace so typing a multiword place does not move the cursor.
    private(set) var input: String
    var place: String? { Self.normalized(input) }
    private(set) var venueID: String?

    init(place: String? = nil) {
        self.input = place ?? ""
    }

    var venue: CentrePlace? {
        venueID.flatMap { CentrePlaceCatalog.place(withID: $0) }
    }

    mutating func selectVenue(id: String) {
        guard let venue = CentrePlaceCatalog.place(withID: id) else { return }
        input = venue.manualSelectionName
        venueID = venue.id
    }

    mutating func selectSuggestion(_ suggestion: String) {
        venueID = nil
        input = suggestion
    }

    mutating func enterManualPlace(_ manualPlace: String) {
        venueID = nil
        input = manualPlace
    }

    mutating func clear() {
        venueID = nil
        input = ""
    }

    func applying(to merchant: String) -> String {
        ExpensePlaceAnnotation.applying(
            place: place,
            preserving: merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    func applying(to draft: ExpenseEditingDraft) -> ExpenseEditingDraft {
        var updatedDraft = draft
        updatedDraft.merchant = applying(to: draft.merchant)
        return updatedDraft
    }

    var primaryCategories: [String] {
        guard let venue else { return [] }
        if let groceryCategory = GroceryMerchantCategory.category(for: venue.name) {
            return [groceryCategory]
        }
        var seen = Set<String>()
        return venue.services.map(\.category).filter { seen.insert($0).inserted }
    }

    func canSave(merchant: String) -> Bool {
        // A custom area is optional context; a catalog venue fills Paid to before validation.
        !merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func normalized(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

// Browsing and searching edit only local state. Explicit venue/custom actions commit a selection.
struct ExpensePlacePickerState {
    var query = ""
    var selection: ExpensePlaceSelection
    var showsMoreNearby = false
    private(set) var requestedNearby = false
    private(set) var nearbyGroups: [CentrePlaceGroup] = []
    private(set) var nearbyMessage: LocalizedStringResource?

    var customPlace: String? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    // Only groups backed by catalog records are browseable.
    var campusGroups: [CentrePlaceGroup] {
        CentrePlaceGroup.allCases.filter { !venues(in: $0).isEmpty }
    }

    func venues(in group: CentrePlaceGroup) -> [CentrePlace] {
        CentrePlaceCatalog.places(in: group)
    }

    var searchResults: [CentrePlace] {
        guard let query = customPlace else { return [] }
        let aliasGroup = CampusMerchantAliases.group(for: query)
        return CentrePlaceCatalog.places.filter { place in
            place.name.localizedStandardContains(query)
                || place.group.rawValue.localizedStandardContains(query)
                || place.group == aliasGroup
        }
    }

    var visibleNearbyGroups: [CentrePlaceGroup] {
        showsMoreNearby ? nearbyGroups : Array(nearbyGroups.prefix(1))
    }

    @discardableResult
    mutating func useCustomPlace() -> Bool {
        guard let customPlace else { return false }
        selection.enterManualPlace(customPlace)
        return true
    }

    mutating func requestNearby() {
        requestedNearby = true
        showsMoreNearby = false
        nearbyGroups = []
        nearbyMessage = nil
    }

    mutating func receiveNearby(latitude: Double?, longitude: Double?, accuracy: Double?) {
        guard requestedNearby else { return }
        var seen = Set<CentrePlaceGroup>()
        nearbyGroups = CentrePlaceMatcher.matches(
            latitude: latitude,
            longitude: longitude,
            accuracy: accuracy
        ).compactMap { match in
            seen.insert(match.place.group).inserted ? match.place.group : nil
        }
        if latitude == nil || longitude == nil || accuracy == nil {
            nearbyMessage = "Location unavailable. You can still search or enter a place."
        } else if nearbyGroups.isEmpty {
            nearbyMessage = "No nearby CUHK places found. Search or enter a place."
        } else {
            nearbyMessage = nil
        }
    }
}


extension CentrePlaceGroup {
    var manualSelectionTitle: String {
        switch self {
        case .mc: return "MC · Morningside"
        case .cc: return "CC · Chung Chi"
        case .shho: return "SHHO · S.H. Ho"
        case .cuhk: return "CUHK · Campus buildings"
        default: return rawValue
        }
    }
}

extension CentrePlace {
    var manualSelectionName: String {
        let duplicateName = CentrePlaceCatalog.places.contains {
            $0.id != id && $0.name == name
        }
        guard duplicateName else { return name }
        // These catalog pins have no verified floor/building names. Distinguish
        // them with their supplied coordinates rather than inventing descriptions.
        return name + String(format: " (%.5f, %.5f)", latitude, longitude)
    }
}
