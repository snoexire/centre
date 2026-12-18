import SwiftUI
import SwiftData
import Foundation
import CoreLocation
import MapKit

// The list sections of the expense detail screen.
extension ExpenseDetailView {
    // MARK: - Purchase summary

    var summarySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text(ExpensePlaceAnnotation.displayText(in: expense.merchant))
                    .font(.headline)

                if expense.googlePlaceID != nil {
                    googleCredit
                }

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

                if let paidIn = CountryName.paidIn(expense) {
                    Text(paidIn)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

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

    // MARK: - Nearby shops

    var nearbyShopSection: some View {
        let shown = Array(nearbyShops.prefix(3))
        return Section {
            ForEach(shown.indices, id: \.self) { index in
                NearbyShopRow(shop: shown[index]) {
                    savePlaceSelection(shown[index])
                }
            }
            // Always open the sheet, so a shop that isn't listed can be typed.
            Button {
                showingAllShops = true
            } label: {
                HStack {
                    Text(nearbyShops.count > shown.count
                         ? "See all \(nearbyShops.count) nearby"
                         : "Type a shop name")
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } header: {
            Text("Which one was it?")
        } footer: {
            if shown.contains(where: { $0.source == .google }) {
                googleCredit
            }
        }
    }

    // Shown while the shop lookup runs, so the section keeps its place.
    var nearbyShopPlaceholderSection: some View {
        Section {
            NearbyShopPlaceholderRows()
        } header: {
            Text("Which one was it?")
        }
    }

    private var googleCredit: some View {
        Text("Google Maps")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    // MARK: - Nearby brands

    func brandSection(_ brands: [BrandSpots.Spot]) -> some View {
        Section {
            ForEach(brands) { brand in
                Button {
                    classifyBrand(brand)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(brand.name)
                            .font(.headline)
                        Text("\(brand.category) · you paid here by card")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("Was it…?")
        } footer: {
            Text("Places where you've paid by card. Only on this iPhone.")
        }
    }

    // MARK: - College / building selection

    var locationHeader: String {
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

    var locationSection: some View {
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

    var servicesSection: some View {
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

    var generalSection: some View {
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

            // Your college's laundry and bills, wherever you paid them.
            if let home = HomeCollege.current {
                ForEach([CentrePlaceService.laundry, .collegeBills]) { service in
                    Button("\(HomeCollege.label(for: home)) \(service.rawValue.lowercased())") {
                        classifyHome(service, in: home)
                    }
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

    var journeySection: some View {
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

    func journeyPlace(_ name: String?) -> String {
        name ?? (journeyLookupDone ? "Unknown" : "Finding…")
    }

    // MARK: - Split

    func splitSection(_ split: SplitSummary) -> some View {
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

    var detailsSection: some View {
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

    var actionsSection: some View {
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
}
