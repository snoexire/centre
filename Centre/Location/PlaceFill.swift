import CoreLocation
import Foundation
import MapKit
import SwiftData

@MainActor
enum PlaceFill {
    typealias Geocode = (CLLocation) async throws -> (area: String?, country: String?)

    // Use the same context as the screen after the import transaction commits.
    static func afterImport(in context: ModelContext) {
        guard !context.container.configurations.allSatisfy(\.isStoredInMemoryOnly) else { return }
        let mainContext = context.container.mainContext
        Task { await fillWaiting(in: mainContext) }
    }

    static func fillWaiting(in context: ModelContext) async {
        guard Connectivity.shared.isOnline else { return }
        await fillWaiting(in: context, nearby: .shared, geocode: AreaLookup.reverseGeocode)
    }

    // Launch, foreground and imports may overlap while Maps is answering.
    private static var inFlight: Set<String> = []

    static func fillWaiting(in context: ModelContext, nearby: NearbyShops, geocode: Geocode) async {
        let pending = #Predicate<CentreExpense> { expense in
            expense.placeLookupAt == nil && expense.latitude != nil && expense.longitude != nil
        }
        let request = FetchDescriptor(predicate: pending, sortBy: [SortDescriptor(\.date, order: .reverse)])
        guard let expenses = try? context.fetch(request) else { return }
        let waiting = Array(expenses.lazy.filter { location(for: $0) != nil }.prefix(10))
        let batch = waiting.filter { !inFlight.contains($0.notificationID) }
        guard !batch.isEmpty else { return }
        let ids = batch.map(\.notificationID)
        inFlight.formUnion(ids)
        defer { inFlight.subtract(ids) }

        for expense in batch {
            guard !Task.isCancelled else { return }
            guard expense.modelContext != nil, expense.placeLookupAt == nil,
                  let location = location(for: expense) else { continue }
            let address: (area: String?, country: String?)
            do {
                address = try await geocode(location)
            } catch MKError.placemarkNotFound, CLError.geocodeFoundNoResult {
                // Maps can have shops even when there is no street address.
                address = (nil, nil)
            } catch {
                // A failed or throttled geocode is not an answer.
                continue
            }
            guard stillEligible(expense, at: location) else { continue }
            if ExpensePlaceAnnotation.nonEmpty(expense.areaName) == nil, let area = address.area {
                expense.areaName = String(area.prefix(60))
            }
            if let country = address.country { expense.countryCode = country }
            let merchant = ExpensePlaceAnnotation.merchant(in: expense.merchant)
            if !ExpensePlaceAnnotation.isUnnamed(merchant) {
                let answer = await nearby.shops(for: expense.notificationID, near: location, useGoogle: false)
                guard answer.online, stillEligible(expense, at: location),
                      ExpensePlaceAnnotation.merchant(in: expense.merchant) == merchant else { continue }
                let abroad = expense.countryCode.map { $0 != "HK" } ?? false
                if let shop = MerchantNameMatcher.match(merchant: merchant, among: answer.shops, abroad: abroad) {
                    apply(shop, to: expense, matching: merchant)
                    continue
                }
            }
            expense.placeLookupAt = .now
        }
        if context.hasChanges { try? context.save() }
    }

    // Also used for detail chips. An unnamed Octopus expense only needs
    // geocoding during the automatic pass, then the shops when opened.
    static func location(for expense: CentreExpense) -> CLLocation? {
        guard !expense.isDeleted, expense.category != TopUpMerchants.category,
              ExpensePlaceAnnotation.place(in: expense.merchant) == nil,
              ExpensePlaceAnnotation.merchant(in: expense.merchant) != "MTR",
              !CampusMerchantAliases.isOnline(merchant: expense.merchant),
              let location = CentrePlaceMatcher.usableLocation(
                latitude: expense.latitude, longitude: expense.longitude, accuracy: expense.locationAccuracy
              ),
              CentrePlaceMatcher.matches(latitude: expense.latitude, longitude: expense.longitude,
                                         accuracy: expense.locationAccuracy).isEmpty else { return nil }
        return location
    }

    private static func stillEligible(_ expense: CentreExpense, at location: CLLocation) -> Bool {
        guard !Task.isCancelled, expense.modelContext != nil, expense.placeLookupAt == nil,
              expense.latitude == location.coordinate.latitude,
              expense.longitude == location.coordinate.longitude,
              expense.locationAccuracy == location.horizontalAccuracy else { return false }
        return self.location(for: expense) != nil
    }

    // For automatic matches the bank names the brand. For a chip the
    // selected shop is the only descriptor.
    nonisolated private static func placeName(for shop: NearbyShop, matching merchant: String?) -> String? {
        let name = BrandMerchants.match(for: merchant ?? shop.name)?.name ?? shop.displayName
        if let merchant {
            func compact(_ value: String) -> String {
                value.uppercased().filter { !$0.isWhitespace && !$0.isPunctuation }
            }
            if compact(name) == compact(merchant) { return nil }
        }
        return name
    }

    static func apply(_ shop: NearbyShop, to expense: CentreExpense, matching merchant: String? = nil) {
        let name = placeName(for: shop, matching: merchant)
        expense.merchant = ExpensePlaceAnnotation.applying(place: name, preserving: expense.merchant)
        // Keep Google's ID only when the name is Google's own, which marks it
        // as one that stays on this iPhone (hasGoogleName).
        expense.googlePlaceID = shop.source == .google && shop.keptName == nil ? shop.googlePlaceID : nil
        // A picked shop also says what the payment was for.
        if merchant == nil, expense.category == "Needs details", let category = shop.category {
            expense.category = category
        }
        expense.placeLookupAt = .now
    }

    static func hasGoogleName(_ expense: CentreExpense) -> Bool {
        guard expense.googlePlaceID != nil,
              let place = ExpensePlaceAnnotation.place(in: expense.merchant) else { return false }
        // A branch name can contain a brand without being Centre's own name.
        return !BrandMerchants.brands.contains { $0.name == place }
    }
}
