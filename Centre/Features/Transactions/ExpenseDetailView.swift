import SwiftUI
import SwiftData
import Foundation
import CoreLocation
import MapKit

struct ExpenseDetailView: View {
    @Environment(\.modelContext)
    var context

    @Environment(\.dismiss)
    var dismiss

    let expense: CentreExpense

    @State var showingEdit = false
    @State var showingDelete = false
    @State var showingSplit = false
    @State var showingBundle = false

    @Query var bundles: [CentreBundle]

    var currentBundle: CentreBundle? {
        guard let id = expense.bundleID else { return nil }
        return bundles.first { $0.id == id }
    }

    @Environment(SplitStore.self)
    var splitStore
    @State var errorMessage: String?

    @State var selectedGroup: CentrePlaceGroup?
    @State var choosingLocation = false
    @State var showingAllServices = false
    @State var nearbyShops: [NearbyShop] = []
    @State var showingAllShops = false
    // True from the first frame until the shop lookup answers, so the
    // "Which one was it?" section holds its place instead of popping in.
    @State var shopsLoading = true
    @State var shopsLookupRun = 0
    @Environment(\.accessibilityReduceMotion)
    var reduceMotion
    @State var journeyFrom: String?
    @State var journeyTo: String?
    @State var journeyLookupDone = false

    struct ServiceChoice: Identifiable {
        let service: CentrePlaceService
        let place: CentrePlace

        var id: String {
            service.id
        }
    }

    struct AliasSuggestion {
        let group: CentrePlaceGroup
        let isTentative: Bool
    }

    // CentreOptions.categories without Top-up, which only comes from a
    // recognised top-up.
    let generalCategories = CentreOptions.categories.filter { $0 != TopUpMerchants.category }


    // MARK: - Screen

    var body: some View {
        List {
            summarySection

            if shopsLoading, Connectivity.shared.isOnline, shopLocation != nil {
                nearbyShopPlaceholderSection
                    .transition(.opacity)
            } else if shopLocation != nil {
                nearbyShopSection
            }

            if isMTRJourney {
                if journeyStart != nil || journeyEnd != nil {
                    journeySection
                }
            } else if isOnline {
                // No place for online payments.
            } else if needsDetails {
                let brands = brandSuggestions
                if !brands.isEmpty {
                    brandSection(brands)
                }

                if hasCollegeSuggestion {
                    locationSection

                    if selectedGroup != nil,
                       !choosingLocation {
                        servicesSection
                    }
                } else {
                    generalSection
                }
            } else if hasCollegeSuggestion || showAreaHint {
                locationSection
            }

            if let split = SplitSummary(expense: expense, store: splitStore) {
                splitSection(split)
            }

            detailsSection

            actionsSection
        }
        .onAppear {
            suggestInitialLocation()
        }
        .onChange(of: nearbyMatches.map(\.id)) {
            suggestInitialLocation()
        }
        .onChange(of: ExpensePlaceAnnotation.place(in: expense.merchant)) {
            selectedGroup = ExpensePlaceAnnotation.group(in: expense.merchant)
            choosingLocation = false
        }
        .task(id: Connectivity.shared.isOnline ? expense.notificationID : nil) {
            await lookupShops()
        }
        .task { await lookupJourney() }
        .navigationTitle("Transaction")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingEdit) {
            ExpenseEditor(expenseID: expense.notificationID)
        }
        .sheet(isPresented: $showingAllShops) {
            NearbyShopsSheet(shops: nearbyShops) { shop in
                savePlaceSelection(shop)
            }
        }
        .sheet(isPresented: $showingSplit) {
            SplitPaymentSheet(expense: expense)
        }
        .sheet(isPresented: $showingBundle) {
            BundlePickerSheet(expenses: [expense])
        }
        .alert(
            "Permanently delete this transaction?",
            isPresented: $showingDelete
        ) {
            Button("Cancel", role: .cancel) {}

            Button(
                "Delete permanently",
                role: .destructive
            ) {
                deleteExpense()
            }
        } message: {
            Text(
                "This cannot be undone. Its amount will also "
                + "be removed from your spending total."
            )
        }
        .alert(
            "Couldn't save changes",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { isPresented in
                    if !isPresented {
                        errorMessage = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: - Selection actions

    func suggestInitialLocation() {
        guard selectedGroup == nil,
              !choosingLocation else {
            return
        }

        if let savedGroup = ExpensePlaceAnnotation.group(in: expense.merchant) {
            selectedGroup = savedGroup
            return
        }

        guard let nearestGroup = spotSuggestion?.choice.group ?? nearbyGroups.first else { return }

        selectedGroup = nearestGroup
        showingAllServices = false
    }

    func selectGroup(
        _ group: CentrePlaceGroup
    ) {
        selectedGroup = group
        showingAllServices = false
        choosingLocation = false

        if !needsDetails {
            savePlaceSelection(group)
        }
    }

    // MARK: - Nearby shops and MTR journeys

    var areaName: String? { expense.areaName }

    private var shopLocation: CLLocation? {
        guard isOctopus,
              ExpensePlaceAnnotation.isUnnamed(ExpensePlaceAnnotation.merchant(in: expense.merchant))
        else { return nil }
        return PlaceFill.location(for: expense)
    }

    func lookupShops() async {
        nearbyShops = []
        shopsLookupRun += 1
        let run = shopsLookupRun
        // A newer lookup (the task id changed) owns the loading flag.
        defer {
            if shopsLookupRun == run {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                    shopsLoading = false
                }
            }
        }
        guard let location = shopLocation else { return }
        func show(_ shops: [NearbyShop]) {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                nearbyShops = PickedShops.shared.order(shops, near: location)
                shopsLoading = false
            }
        }
        guard Connectivity.shared.isOnline else {
            show([]) // Saved picks still work offline.
            return
        }
        shopsLoading = true
        let arrival = SharedArrival()
        let shared = Task {
            let shops = await SharedShops.shared.nearby(location)
            arrival.shops = shops
            return shops
        }
        let answer = await NearbyShops.shared.shops(for: expense.notificationID, near: location, useGoogle: true)
        guard !Task.isCancelled, shopsLookupRun == run else { shared.cancel(); return }
        // iCloud usually answers with Google; wait a moment so the list is drawn once.
        for _ in 0..<12 where arrival.shops == nil && !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
        }
        if let early = arrival.shops {
            guard !Task.isCancelled, shopsLookupRun == run else { return }
            show(early.isEmpty ? answer.shops : await SharedShops.merge(answer.shops, shared: early))
            return
        }
        guard !Task.isCancelled, shopsLookupRun == run else { shared.cancel(); return }
        show(answer.shops) // Let people pick while iCloud is still answering.
        let late = await shared.value
        guard !late.isEmpty, !Task.isCancelled, shopsLookupRun == run, shopLocation != nil else { return }
        // Late shops go at the end, so rows never move under a finger.
        let merged = await SharedShops.merge(nearbyShops, shared: late)
        guard !Task.isCancelled, shopsLookupRun == run, merged.count > nearbyShops.count else { return }
        let added = merged.dropFirst(nearbyShops.count)
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
            nearbyShops.append(contentsOf: added)
        }
    }

    func savePlaceSelection(_ shop: NearbyShop) {
        guard let location = shopLocation else { return }
        PlaceFill.apply(shop, to: expense)
        guard save() else { return }
        PickedShops.shared.record(shop, at: location)
        SharedShops.shared.report(shop, at: location)
    }

    func lookupJourney() async {
        guard isMTRJourney, !journeyLookupDone else { return }
        if let journeyStart {
            journeyFrom = await AreaLookup.stationOrArea(near: journeyStart)
        }
        if let journeyEnd {
            journeyTo = await AreaLookup.stationOrArea(near: journeyEnd)
        }
        journeyLookupDone = true
    }

    // MARK: - Save classification

    func classifyBrand(_ brand: BrandSpots.Spot) {
        expense.merchant = ExpensePlaceAnnotation.applying(place: nil, preserving: brand.name)
        expense.googlePlaceID = nil
        expense.category = brand.category
        guard save() else { return }
        BrandSpots.confirm(brand, for: expense)
    }

    func classify(
        _ choice: ServiceChoice
    ) {
        guard let selectedGroup,
              choice.place.group == selectedGroup,
              choice.place.services.contains(choice.service)
        else {
            return
        }

        expense.merchant = ExpensePlaceAnnotation.applying(
            group: selectedGroup,
            service: choice.service.rawValue,
            preserving: expense.merchant
        )

        expense.googlePlaceID = nil
        expense.category = choice.service.category

        guard save() else { return }

        // Card notifications name the merchant; Octopus ones never do.
        LearnedPlaces.learn(
            CentrePlaceChoice(group: selectedGroup, service: choice.service),
            merchant: isOctopus ? nil : ExpensePlaceAnnotation.merchant(in: expense.merchant),
            latitude: expense.latitude,
            longitude: expense.longitude,
            accuracy: expense.locationAccuracy
        )

        Task { await PlaceReporter.sendPending() }
    }

    // Laundry or bills in your own college, chosen off campus (an online
    // payment, say). Not learned: there's no place to learn from.
    func classifyHome(_ service: CentrePlaceService, in home: CentrePlaceGroup) {
        expense.merchant = ExpensePlaceAnnotation.applying(
            group: home,
            service: service.rawValue,
            preserving: expense.merchant
        )
        expense.googlePlaceID = nil
        expense.category = service.category
        save()
    }

    func classifyGeneral(
        _ category: String
    ) {
        expense.category = category
        save()
    }

    func savePlaceSelection(_ group: CentrePlaceGroup) {
        expense.googlePlaceID = nil
        expense.merchant = ExpensePlaceAnnotation.applying(
            group: group,
            preserving: expense.merchant
        )
        save()
    }

    func deleteExpense() {
        context.delete(expense)
        if save() {
            dismiss()
        }
    }

    @discardableResult
    func save() -> Bool {
        do {
            try context.save()
            return true
        } catch {
            context.rollback()
            errorMessage = error.localizedDescription
            return false
        }
    }
}

// Shared shops from iCloud, once they've arrived for one shop lookup.
@MainActor
private final class SharedArrival {
    var shops: [NearbyShop]?
}
