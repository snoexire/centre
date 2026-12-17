import SwiftUI
import SwiftData
import Foundation
import CoreLocation
import MapKit

// Which places, services and categories the detail screen suggests.
extension ExpenseDetailView {
    // MARK: - Suggestions

    var needsDetails: Bool {
        expense.category == "Needs details"
    }

    var isOctopus: Bool {
        expense.paymentMethod == "Octopus"
    }

    // Delivery apps and the like: there is no place to show.
    var isOnline: Bool {
        CampusMerchantAliases.isOnline(merchant: expense.merchant)
    }

    // An Octopus train fare: shown as a journey, never a campus place.
    var isMTRJourney: Bool {
        isOctopus
            && ExpensePlaceAnnotation.merchant(in: expense.merchant) == "MTR"
            && ExpensePlaceAnnotation.place(in: expense.merchant) == nil
    }

    var journeyStart: CLLocation? {
        AreaLookup.location(
            latitude: expense.journeyStartLatitude,
            longitude: expense.journeyStartLongitude,
            accuracy: expense.journeyStartAccuracy
        )
    }

    var journeyEnd: CLLocation? {
        AreaLookup.location(
            latitude: expense.latitude,
            longitude: expense.longitude,
            accuracy: expense.locationAccuracy
        )
    }

    // A saved location that is accurate enough to trust.
    var usableLocation: CLLocation? {
        CentrePlaceMatcher.usableLocation(
            latitude: expense.latitude,
            longitude: expense.longitude,
            accuracy: expense.locationAccuracy
        )
    }

    // What the user usually answers at this spot (learned on this iPhone).
    var spotSuggestion: LearnedPlaces.SpotSuggestion? {
        guard !isOnline, !isMTRJourney else { return nil }
        return LearnedPlaces.spotSuggestion(
            latitude: expense.latitude,
            longitude: expense.longitude,
            accuracy: expense.locationAccuracy
        )
    }

    var brandSuggestions: [BrandSpots.Spot] {
        guard needsDetails, isOctopus, !isMTRJourney, !isOnline,
              ExpensePlaceAnnotation.place(in: expense.merchant) == nil,
              spotSuggestion?.strength != .filledIn else { return [] }
        return BrandSpots.suggestions(
            latitude: expense.latitude,
            longitude: expense.longitude,
            accuracy: expense.locationAccuracy
        )
    }

    var showAreaHint: Bool {
        areaName != nil && nearbyShops.isEmpty && ExpensePlaceAnnotation.place(in: expense.merchant) == nil
    }

    // Already sorted closest first.
    var nearbyMatches: [CentrePlaceMatcher.Match] {
        guard !isOnline, !isMTRJourney else { return [] }
        return CentrePlaceMatcher.matches(
            latitude: expense.latitude,
            longitude: expense.longitude,
            accuracy: expense.locationAccuracy
        )
    }

    // Card payments: a known merchant alias (for example FOTD)
    // suggests a college. Location confirms or rejects it.
    var aliasSuggestion: AliasSuggestion? {
        guard !isOctopus,
              !isOnline,
              let group = CampusMerchantAliases.group(
                for: expense.merchant
              ) else {
            return nil
        }

        // No usable location: show the alias as a tentative guess.
        guard usableLocation != nil else {
            return AliasSuggestion(group: group, isTentative: true)
        }

        // Location present but no campus pin nearby: far away.
        guard !nearbyMatches.isEmpty else {
            return nil
        }

        if nearbyMatches.contains(where: { $0.place.group == group }) {
            return AliasSuggestion(group: group, isTentative: false)
        }

        return AliasSuggestion(group: group, isTentative: true)
    }

    // A known card merchant alias wins. Otherwise, for Octopus and
    // cards alike, use the saved location: the nearest group, plus any
    // other group whose closest pin is within 10 m of the nearest pin.
    var nearbyGroups: [CentrePlaceGroup] {
        if let alias = aliasSuggestion {
            return [alias.group]
        }

        guard let nearest = nearbyMatches.first else {
            return []
        }

        let closePlaces = nearbyMatches.filter {
            $0.distance <= nearest.distance + 10
        }

        return uniqueGroups(
            from: closePlaces.map(\.place)
        )
    }

    var visibleGroups: [CentrePlaceGroup] {
        var groups = nearbyGroups
        if let selectedGroup, !groups.contains(selectedGroup) {
            groups.insert(selectedGroup, at: 0)
        }
        // On campus, your own college is always a choice (laundry and
        // bills are offered by home college, not by how close you were).
        if !groups.isEmpty, let home = HomeCollege.current, !groups.contains(home) {
            groups.append(home)
        }
        return groups
    }

    var hasCollegeSuggestion: Bool {
        !nearbyGroups.isEmpty || selectedGroup != nil
    }

    func uniqueGroups(
        from places: [CentrePlace]
    ) -> [CentrePlaceGroup] {
        var result: [CentrePlaceGroup] = []

        for place in places {
            if !result.contains(place.group) {
                result.append(place.group)
            }
        }

        return result
    }

    // Nearby pins first; other pins retain catalog order.
    func orderedPlaces(
        in group: CentrePlaceGroup,
        includeAll: Bool
    ) -> [CentrePlace] {
        let nearby = nearbyMatches
            .map(\.place)
            .filter { $0.group == group }

        guard includeAll else {
            return nearby
        }

        let nearbyIDs = Set(nearby.map(\.id))

        let remaining = CentrePlaceCatalog.places.filter {
            $0.group == group
                && !nearbyIDs.contains($0.id)
        }

        return nearby + remaining
    }

    // Services from catalog pins: nearby pins only, or all pins in the group.
    func pinServiceChoices(
        in group: CentrePlaceGroup,
        includeAll: Bool
    ) -> [ServiceChoice] {
        var result: [ServiceChoice] = []
        var seen = Set<String>()

        for place in orderedPlaces(
            in: group,
            includeAll: includeAll
        ) {
            for service in place.services {
                if seen.insert(service.id).inserted {
                    result.append(
                        ServiceChoice(
                            service: service,
                            place: place
                        )
                    )
                }
            }
        }

        return result
    }

    // With no nearby pin (for example a tentative alias with
    // no location), fall back to every service in the group.
    func effectiveIncludeAll(
        for group: CentrePlaceGroup
    ) -> Bool {
        showingAllServices
            || pinServiceChoices(
                in: group,
                includeAll: false
            ).isEmpty
    }

    var visibleServices: [ServiceChoice] {
        guard let selectedGroup else {
            return []
        }

        var choices = pinServiceChoices(
            in: selectedGroup,
            includeAll: effectiveIncludeAll(for: selectedGroup)
        )

        // Vending machines (and laundry and air-con in your college) are
        // always offered, even without a pin nearby.
        let general = CentrePlaceCatalog.generalPlace(in: selectedGroup)
        for service in general.services
        where !choices.contains(where: { $0.service == service }) {
            choices.append(ServiceChoice(service: service, place: general))
        }

        // The answer the user usually gives here goes first.
        if let usual = spotSuggestion?.choice, usual.group == selectedGroup {
            if let index = choices.firstIndex(where: { $0.service == usual.service }) {
                choices.insert(choices.remove(at: index), at: 0)
            } else if let place = CentrePlaceCatalog.allPlaces.first(where: {
                $0.group == usual.group && $0.services.contains(usual.service)
            }) {
                choices.insert(ServiceChoice(service: usual.service, place: place), at: 0)
            }
        }
        return choices
    }

    var hasMoreServices: Bool {
        guard let selectedGroup,
              !effectiveIncludeAll(for: selectedGroup) else {
            return false
        }

        let nearbyIDs = Set(
            pinServiceChoices(
                in: selectedGroup,
                includeAll: false
            )
            .map(\.id)
        )

        let allIDs = Set(
            pinServiceChoices(
                in: selectedGroup,
                includeAll: true
            )
            .map(\.id)
        )

        return !allIDs.subtracting(nearbyIDs).isEmpty
    }
}
