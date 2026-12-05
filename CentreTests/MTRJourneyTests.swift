import Foundation
import SwiftData
import Testing
@testable import Centre

@Suite("MTR journeys")
@MainActor
struct MTRJourneyTests {
    private let entry = (latitude: 22.3372, longitude: 114.1760)   // Kowloon Tong
    private let exit = (latitude: 22.2819, longitude: 114.1581)    // Central
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("The fare keeps where the journey began and clears the saved entry")
    func journeyStart() throws {
        let context = try makeContext()
        try trip(at: start, context: context)
        try fare(at: start.addingTimeInterval(25 * 60), context: context)

        let expense = try #require(try context.fetch(FetchDescriptor<CentreExpense>()).first)
        #expect(expense.merchant == "MTR")
        #expect(expense.journeyStartLatitude == entry.latitude)
        #expect(expense.journeyStartLongitude == entry.longitude)
        #expect(expense.latitude == exit.latitude)

        let events = try context.fetch(FetchDescriptor<PaymentImportEvent>())
        #expect(events.allSatisfy { $0.parsedLatitude == nil })
    }

    @Test("An entry from hours earlier is not used")
    func staleStart() throws {
        let context = try makeContext()
        try trip(at: start, context: context)
        try fare(at: start.addingTimeInterval(4 * 60 * 60), context: context)

        let expense = try #require(try context.fetch(FetchDescriptor<CentreExpense>()).first)
        #expect(expense.journeyStartLatitude == nil)
        let events = try context.fetch(FetchDescriptor<PaymentImportEvent>())
        #expect(events.allSatisfy { $0.parsedLatitude == nil })
    }

    @Test("Each entry is used by one fare only")
    func usedOnce() throws {
        let context = try makeContext()
        try trip(at: start, context: context)
        try fare(at: start.addingTimeInterval(20 * 60), context: context)
        try fare(at: start.addingTimeInterval(40 * 60), context: context)

        let expenses = try context.fetch(
            FetchDescriptor<CentreExpense>(sortBy: [SortDescriptor(\.date)])
        )
        #expect(expenses.count == 2)
        #expect(expenses[0].journeyStartLatitude != nil)
        #expect(expenses[1].journeyStartLatitude == nil)
    }

    @Test("Station names are shortened; other transport is skipped")
    func stationNames() {
        #expect(AreaLookup.stationName("Kowloon Tong Station") == "Kowloon Tong")
        #expect(AreaLookup.stationName("Central MTR Station") == "Central")
        #expect(AreaLookup.stationName("MTR University Station") == "University")
        #expect(AreaLookup.stationName("Bus Stop 123") == nil)
        #expect(AreaLookup.stationName(nil) == nil)
    }

    @Test("Area names skip a city that only says Hong Kong")
    func areaNames() {
        #expect(AreaLookup.areaName(city: "Central", region: "Hong Kong", shortAddress: "Queen's Rd") == "Central")
        #expect(AreaLookup.areaName(city: "Hong Kong", region: "Hong Kong", shortAddress: "Wan Chai") == "Wan Chai")
        #expect(AreaLookup.areaName(city: nil, region: nil, shortAddress: nil) == nil)
    }

    // MARK: - Helpers

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: CentreExpense.self, PaymentImportEvent.self, PaymentSourceSettings.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        return ModelContext(container)
    }

    private func trip(at date: Date, context: ModelContext) throws {
        _ = try PaymentImportService.record(
            title: "Octopus", subtitle: "Trip in Progress", body: "Balance HK$100.00",
            date: date, source: "synthetic-test",
            latitude: entry.latitude, longitude: entry.longitude, accuracy: 50,
            context: context
        )
    }

    private func fare(at date: Date, context: ModelContext) throws {
        _ = try PaymentImportService.record(
            title: "Octopus", subtitle: "HK$9.20 for Train", body: "Balance HK$90.80",
            date: date, source: "synthetic-test",
            latitude: exit.latitude, longitude: exit.longitude, accuracy: 50,
            context: context
        )
    }
}
