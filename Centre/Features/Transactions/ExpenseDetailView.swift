import SwiftUI
import SwiftData
import Foundation
import CoreLocation
import MapKit

struct ExpenseDetailView: View {
    @Environment(\.modelContext)
    private var context

    @Environment(\.dismiss)
    private var dismiss

    let expense: CentreExpense

    @State private var showingEdit = false
    @State private var showingDelete = false
    @State private var showingSplit = false
    @State private var showingBundle = false

    @Query private var bundles: [CentreBundle]

    private var currentBundle: CentreBundle? {
        guard let id = expense.bundleID else { return nil }
        return bundles.first { $0.id == id }
    }

    @Environment(SplitStore.self)
    private var splitStore
    @State private var errorMessage: String?

    @State private var selectedGroup: CentrePlaceGroup?
    @State private var choosingLocation = false
    @State private var showingAllServices = false
    @State private var journeyFrom: String?
    @State private var journeyTo: String?
    @State private var journeyLookupDone = false

    private struct ServiceChoice: Identifiable {
        let service: CentrePlaceService
        let place: CentrePlace

        var id: String {
            service.id
        }
    }

    private struct AliasSuggestion {
        let group: CentrePlaceGroup
        let isTentative: Bool
    }

    private let generalCategories = [
        "Food", "Groceries", "Shopping", "Transport", "Transfer", "Other"
    ]

    // MARK: - Suggestions

    private var needsDetails: Bool {
        expense.category == "Needs details"
    }

    private var isOctopus: Bool {
        expense.paymentMethod == "Octopus"
    }

    // Delivery apps and the like: there is no place to show.
    private var isOnline: Bool {
        CampusMerchantAliases.isOnline(merchant: expense.merchant)
    }

    // An Octopus train fare: shown as a journey, never a campus place.
    private var isMTRJourney: Bool {
        isOctopus
            && ExpensePlaceAnnotation.merchant(in: expense.merchant) == "MTR"
            && ExpensePlaceAnnotation.place(in: expense.merchant) == nil
    }

    private var journeyStart: CLLocation? {
        AreaLookup.location(
            latitude: expense.journeyStartLatitude,
            longitude: expense.journeyStartLongitude,
            accuracy: expense.journeyStartAccuracy
        )
    }

    private var journeyEnd: CLLocation? {
        AreaLookup.location(
            latitude: expense.latitude,
            longitude: expense.longitude,
            accuracy: expense.locationAccuracy
        )
    }

    // A saved location that is accurate enough to trust.
    private var usableLocation: CLLocation? {
        CentrePlaceMatcher.usableLocation(
            latitude: expense.latitude,
            longitude: expense.longitude,
            accuracy: expense.locationAccuracy
        )
    }

    // What the user usually answers at this spot (learned on this iPhone).
    private var spotSuggestion: LearnedPlaces.SpotSuggestion? {
        guard !isOnline, !isMTRJourney else { return nil }
        return LearnedPlaces.spotSuggestion(
            latitude: expense.latitude,
            longitude: expense.longitude,
            accuracy: expense.locationAccuracy
        )
    }

    private var hasSavedCoordinates: Bool {
        expense.latitude != nil && expense.longitude != nil
    }

    // Already sorted closest first.
    private var nearbyMatches: [CentrePlaceMatcher.Match] {
        guard !isOnline, !isMTRJourney else { return [] }
        return CentrePlaceMatcher.matches(
            latitude: expense.latitude,
            longitude: expense.longitude,
            accuracy: expense.locationAccuracy
        )
    }

    // Card payments: a known merchant alias (for example FOTD)
    // suggests a college. Location confirms or rejects it.
    private var aliasSuggestion: AliasSuggestion? {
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
    private var nearbyGroups: [CentrePlaceGroup] {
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

    private var visibleGroups: [CentrePlaceGroup] {
        guard let selectedGroup,
              !nearbyGroups.contains(selectedGroup) else {
            return nearbyGroups
        }

        return [selectedGroup] + nearbyGroups
    }

    private var hasCollegeSuggestion: Bool {
        !nearbyGroups.isEmpty || selectedGroup != nil
    }

    private func uniqueGroups(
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
    private func orderedPlaces(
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
    private func pinServiceChoices(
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
    private func effectiveIncludeAll(
        for group: CentrePlaceGroup
    ) -> Bool {
        showingAllServices
            || pinServiceChoices(
                in: group,
                includeAll: false
            ).isEmpty
    }

    private var visibleServices: [ServiceChoice] {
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

    private var hasMoreServices: Bool {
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

    // MARK: - Screen

    var body: some View {
        List {
            summarySection

            if isMTRJourney {
                if journeyStart != nil || journeyEnd != nil {
                    journeySection
                }
            } else if isOnline {
                // No place for online payments.
            } else if needsDetails {
                if hasCollegeSuggestion {
                    locationSection

                    if selectedGroup != nil,
                       !choosingLocation {
                        servicesSection
                    }
                } else {
                    generalSection
                }
            } else if hasCollegeSuggestion || hasSavedCoordinates {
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
        .task {
            await lookupArea()
            await lookupJourney()
        }
        .navigationTitle("Transaction")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingEdit) {
            ExpenseEditor(expenseID: expense.notificationID)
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

    // MARK: - Purchase summary

    private var summarySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text(ExpensePlaceAnnotation.displayText(in: expense.merchant))
                    .font(.headline)

                Text(expense.originalAmountText ?? hkd(expense.amountInCents))
                    .font(
                        .system(
                            size: 36,
                            weight: .semibold,
                            design: .rounded
                        )
                    )
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .monospacedDigit()

                if expense.isForeign {
                    Text(expense.isWaitingForRate
                         ? "Waiting for today's rate. About HK$ will appear when you're online."
                         : "About \(hkd(expense.amountInCents)) at the rate on the day. Counts toward your budget.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Text(
                    "\(expense.paymentMethod) · "
                    + expense.date.formatted(
                        date: .abbreviated,
                        time: .shortened
                    )
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 12)
        }
    }

    // MARK: - College / building selection

    private var locationHeader: String {
        if choosingLocation {
            return "Change location"
        }

        // The place is already saved, or the merchant is known:
        // state it rather than guess.
        if ExpensePlaceAnnotation.group(in: expense.merchant) != nil {
            return "Place"
        }

        if let alias = aliasSuggestion, selectedGroup == alias.group {
            let merchant = ExpensePlaceAnnotation.merchant(in: expense.merchant)
            return alias.isTentative ? "\(merchant) is usually at…" : "Place"
        }

        // Only a location-based guess (for example Octopus) is phrased as one.
        if hasCollegeSuggestion {
            return "Looks like you made a purchase at…"
        }

        return "Where was this purchase?"
    }

    private var locationSection: some View {
        Section {
            if let group = selectedGroup,
               !choosingLocation {
                Button {
                    choosingLocation = true
                } label: {
                    HStack {
                        Text(group.name)
                            .font(.headline)
                            .foregroundStyle(.primary)

                        Spacer()

                        Image(systemName: "chevron.down")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(
                        maxWidth: .infinity,
                        minHeight: 36,
                        alignment: .leading
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    "\(group.name), change location"
                )

                Text("Not here? Tap the location to change it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                if visibleGroups.isEmpty {
                    if let areaName {
                        Label("Near \(areaName)", systemImage: "mappin.and.ellipse")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("No nearby location could be suggested.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(visibleGroups) { group in
                        Button {
                            selectGroup(group)
                        } label: {
                            HStack {
                                Text(group.name)
                                    .font(.headline)
                                    .foregroundStyle(.primary)

                                Spacer()

                                Image(
                                    systemName: selectedGroup == group
                                        ? "checkmark"
                                        : "chevron.right"
                                )
                                .font(.subheadline)
                                .foregroundStyle(.tint)
                                .accessibilityHidden(true)
                            }
                            .frame(
                                maxWidth: .infinity,
                                minHeight: 36,
                                alignment: .leading
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Second-last action while changing location.
                Button("Somewhere else / enter a place or details") {
                    showingEdit = true
                }

                // Always the last action while changing location.
                if choosingLocation {
                    Button("Cancel", role: .cancel) {
                        choosingLocation = false

                        if selectedGroup == nil {
                            suggestInitialLocation()
                        }
                    }
                }
            }
        } header: {
            Text(locationHeader)
        }
    }

    // MARK: - Service selection

    private var servicesSection: some View {
        Section {
            ForEach(visibleServices) { choice in
                Button(choice.service.rawValue) {
                    classify(choice)
                }
            }

            if hasMoreServices {
                Button("Show all options at this location") {
                    showingAllServices = true
                }
            }

            Button("Other / enter details") {
                showingEdit = true
            }
        } header: {
            Text("What was it for?")
        } footer: {
            Text(
                showingAllServices
                    ? "Showing all configured services at this location."
                    : spotSuggestion?.choice.group == selectedGroup
                        ? "What you usually pick here is shown first."
                        : "Nearby options are shown closest first. "
                            + "Location is only a suggestion."
            )
        }
    }

    // MARK: - General categories (no college suggestion)

    private var generalSection: some View {
        Section {
            if let areaName {
                Label(
                    "Near \(areaName)",
                    systemImage: "mappin.and.ellipse"
                )
                .foregroundStyle(.secondary)
            }

            ForEach(generalCategories, id: \.self) { category in
                Button(category) {
                    classifyGeneral(category)
                }
            }

            // Second-last action.
            Button("Somewhere else / enter a place or details") {
                showingEdit = true
            }
        } header: {
            Text("What was it for?")
        } footer: {
            Text(
                isOctopus
                    ? "Octopus does not identify who you paid. "
                        + "The area is only a hint."
                    : "Paid to keeps the recipient name from your card."
            )
        }
    }

    // MARK: - MTR journey

    private var journeySection: some View {
        Section {
            if journeyStart != nil {
                LabeledContent("From", value: journeyPlace(journeyFrom))
            }
            if journeyEnd != nil {
                LabeledContent("To", value: journeyPlace(journeyTo))
            }
        } header: {
            Text("Journey")
        } footer: {
            Text("Stations are worked out from where your phone was.")
        }
    }

    private func journeyPlace(_ name: String?) -> String {
        name ?? (journeyLookupDone ? "Unknown" : "Finding…")
    }

    // MARK: - Split

    private func splitSection(_ split: SplitSummary) -> some View {
        Section {
            LabeledContent("Your share", value: hkd(split.myShareCents))
            if split.owedBackCents > 0 {
                LabeledContent("To get back", value: hkd(split.owedBackCents))
            }
        } header: {
            Text("Split in \(split.groupName)")
        }
    }

    // MARK: - Saved expense details

    private var detailsSection: some View {
        Section("Details") {
            LabeledContent(
                "Category",
                value: expense.category
            )

            LabeledContent(
                "Payment method",
                value: expense.paymentMethod
            )

            LabeledContent(
                "Date",
                value: expense.date.formatted(
                    date: .abbreviated,
                    time: .shortened
                )
            )

            if let currentBundle {
                NavigationLink {
                    BundleDetailView(bundle: currentBundle)
                } label: {
                    LabeledContent("Bundle") {
                        HStack(spacing: 8) {
                            currentBundle.tile(size: 24)
                            Text(currentBundle.name)
                        }
                    }
                }
            }
        }
    }

    private var actionsSection: some View {
        Section {
            Button("Edit expense") {
                showingEdit = true
            }

            Button(currentBundle == nil ? "Add to bundle" : "Move to another bundle") {
                showingBundle = true
            }

            // New splits start from the swipe action in the list; a payment
            // that is already split can still be edited here.
            if SplitSummary(expense: expense, store: splitStore) != nil {
                Button("Edit split") {
                    showingSplit = true
                }
            }

            Button(
                "Delete expense",
                role: .destructive
            ) {
                showingDelete = true
            }
        }
    }

    // MARK: - Selection actions

    private func suggestInitialLocation() {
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

    private func selectGroup(
        _ group: CentrePlaceGroup
    ) {
        selectedGroup = group
        showingAllServices = false
        choosingLocation = false

        if !needsDetails {
            savePlaceSelection(group)
        }
    }

    // MARK: - Area lookup (off campus)

    private var areaName: String? { expense.areaName }

    // No hint is shown if the lookup fails or is offline.
    private func lookupArea() async {
        guard !isOnline, !isMTRJourney, nearbyGroups.isEmpty else { return }
        await AreaLookup.fillArea(of: expense)
    }

    private func lookupJourney() async {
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

    private func classify(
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

    private func classifyGeneral(
        _ category: String
    ) {
        expense.category = category
        save()
    }

    private func savePlaceSelection(_ group: CentrePlaceGroup) {
        expense.merchant = ExpensePlaceAnnotation.applying(
            group: group,
            preserving: expense.merchant
        )
        save()
    }

    private func deleteExpense() {
        context.delete(expense)
        if save() {
            dismiss()
        }
    }

    @discardableResult
    private func save() -> Bool {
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
