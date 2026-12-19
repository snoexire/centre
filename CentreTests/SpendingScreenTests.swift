import Foundation
import Testing
@testable import Centre

@Suite("Spending screen")
@MainActor
struct SpendingScreenTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Hong_Kong")!
        return calendar
    }()

    private func date(_ day: Int, hour: Int = 12, month: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    @Test("Left this month, and a daily amount for the days still to come")
    func pace() throws {
        let pace = try #require(BudgetPace(spentCents: 218_000, budgetCents: 300_000,
                                           month: date(1), now: date(19), calendar: calendar))
        #expect(pace.leftCents == 82_000)
        #expect(pace.daysLeft == 13)
        #expect(pace.perDayCents == 6_307)
        #expect(!pace.isOver)
        #expect(hkdWhole(pace.perDayCents!) == "HK$63")
    }

    @Test("Over budget, past months, and no budget")
    func otherCases() throws {
        let over = try #require(BudgetPace(spentCents: 312_000, budgetCents: 300_000,
                                           month: date(1), now: date(19), calendar: calendar))
        #expect(over.isOver)
        #expect(over.perDayCents == nil)
        let past = try #require(BudgetPace(spentCents: 100_000, budgetCents: 300_000,
                                           month: date(1, month: 11), now: date(19), calendar: calendar))
        #expect(past.daysLeft == nil)
        #expect(BudgetPace(spentCents: 100, budgetCents: 0, month: date(1)) == nil)
    }

    @Test("Rows: recipient, then place or category, payment type and time")
    func rows() {
        let now = date(5, hour: 15)
        let cafe = CentreExpense(
            amountInCents: 2_800,
            merchant: ExpensePlaceAnnotation.applying(group: .mc, service: "Café", preserving: "Social Corner"),
            category: "Food", paymentMethod: "Credit card", date: date(5, hour: 10))
        #expect(ExpenseRow.title(for: cafe) == "Social Corner")
        #expect(ExpenseRow.subtitle(for: cafe, now: now, calendar: calendar).hasPrefix("Morningside Café · Card · "))

        let mtr = CentreExpense(amountInCents: 1_280, merchant: "MTR", category: "Transport",
                                paymentMethod: "Octopus", date: date(4))
        #expect(ExpenseRow.subtitle(for: mtr, now: now, calendar: calendar) == "Transport · Octopus · Yesterday")

        let unknown = CentreExpense(amountInCents: 4_500, merchant: "Card payment", category: "Needs details",
                                    paymentMethod: "Credit card", date: date(1))
        #expect(ExpenseRow.subtitle(for: unknown, now: now, calendar: calendar) == "tap to add details")

        // Off campus: Octopus names no one, so the area is shown under it.
        let offCampus = CentreExpense(amountInCents: 3_200, merchant: "Octopus purchase", category: "Needs details",
                                      paymentMethod: "Octopus", date: date(4))
        offCampus.areaName = "Mong Kok"
        #expect(ExpenseRow.title(for: offCampus) == "Octopus purchase")
        #expect(ExpenseRow.subtitle(for: offCampus, now: now, calendar: calendar) == "Near Mong Kok · tap to add details")
        offCampus.category = "Food"
        #expect(ExpenseRow.subtitle(for: offCampus, now: now, calendar: calendar) == "Near Mong Kok · Octopus · Yesterday")
    }
}

@Suite("Control panel")
@MainActor
struct ControlPanelTests {
    @Test("My college lists nine colleges, then I-House and PGH")
    func colleges() {
        #expect(HomeCollege.colleges.count == 9)
        #expect(HomeCollege.halls == [.ihouse, .pgh])
        #expect(HomeCollege.label(for: .cwc) == "C.W. Chu")
        #expect(HomeCollege.label(for: .ihouse) == "International House (I-House)")
        #expect(!HomeCollege.choices.contains(.cuhk))
    }

    @Test("Split profile row: name and FPS")
    func profileSummary() {
        #expect(SplitProfileView.summary(name: "Anvay", fps: "91234567") == "Anvay · FPS")
        #expect(SplitProfileView.summary(name: " ", fps: "") == nil)
        #expect(SplitProfileView.summary(name: "", fps: "1") == "FPS")
    }
}

@Suite("Cards to record")
@MainActor
struct CardsToRecordTests {
    @Test("A card's month: total, and categories largest first without Needs details")
    func month() {
        let month = CardMonth(payments: [(4_500, "Food"), (12_000, "Shopping"), (800, "Food"), (3_000, "Needs details")])
        #expect(month.totalCents == 20_300)
        #expect(month.byCategory.map(\.category) == ["Shopping", "Food"])
        #expect(month.byCategory.map(\.cents) == [12_000, 5_300])
    }

    @Test("New cards get the least used colour; Credit and Debit labels")
    func colours() {
        let a = PaymentSourceSettings(notificationLabel: "A", paymentType: "Credit card")
        a.colorName = "black"
        let b = PaymentSourceSettings(notificationLabel: "B", paymentType: "Debit card")
        b.colorName = "slate"
        #expect(CardColor.leastUsed(by: []) == .black)
        #expect(CardColor.leastUsed(by: [a]) == .slate)
        #expect(CardColor.leastUsed(by: [a, b]) == .silver)
        #expect(CardColor.allCases == [.black, .charcoal, .slate, .grey, .silver, .white])
        #expect(cardTypeLabel("Credit card") == "Credit")
        #expect(cardTypeLabel("Other") == nil)
    }

    @Test("Colours saved before greyscale map to the nearest grey")
    func oldColours() {
        #expect(CardColor(saved: "graphite") == .black)
        #expect(CardColor(saved: "slate") == .slate)
        #expect(CardColor(saved: "silver") == .silver)
        #expect(CardColor(saved: "navy") == .charcoal)
        #expect(CardColor(saved: "forest") == .charcoal)
        #expect(CardColor(saved: "plum") == .charcoal)
        #expect(CardColor(saved: "something else") == .black)
        #expect(CardColor(saved: "") == nil)
        let old = PaymentSourceSettings(notificationLabel: "Old", paymentType: "Credit card")
        old.colorName = "graphite"
        #expect(CardColor.leastUsed(by: [old]) == .slate)
    }
}

@Suite("Split home")
@MainActor
struct SplitHomeTests {
    @Test("Avatars: two initials, and the same colour for the same person")
    func avatars() {
        #expect(MemberAvatar.initials(of: "Greg Kwok") == "GK")
        #expect(MemberAvatar.initials(of: "mei") == "M")
        #expect(MemberAvatar.initials(of: "  ") == "?")
        let id = UUID()
        #expect(MemberAvatar.color(for: id) == MemberAvatar.color(for: id))
    }
}

@Suite("Group page")
@MainActor
struct GroupPageTests {
    @Test("Net, share, lent / borrowed / not involved, and pairs with you")
    func summary() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SplitStore(folder: folder)
        let group = store.createGroup(name: "Hotpot", myName: "Me", guests: ["Greg", "Mei"])
        let me = try #require(store.me(in: group))
        let members = try #require(store.groups[group]?.members.values)
        let greg = try #require(members.first { $0.displayName == "Greg" }).id
        let mei = try #require(members.first { $0.displayName == "Mei" }).id

        let dinner = SplitExpense(title: "Dinner", amountCents: 90_000, paidBy: me, splitType: .equal,
                                  shares: [me, greg, mei].map { SplitShare(memberID: $0, value: 1) })
        let taxi = SplitExpense(title: "Taxi", amountCents: 10_000, paidBy: greg, splitType: .equal,
                                shares: [me, greg].map { SplitShare(memberID: $0, value: 1) })
        let tea = SplitExpense(title: "Tea", amountCents: 4_000, paidBy: mei, splitType: .equal,
                               shares: [greg, mei].map { SplitShare(memberID: $0, value: 1) })
        [dinner, taxi, tea].forEach { store.save($0, in: group) }

        let summary = GroupSummary(me: me, ledger: try #require(store.groups[group]))
        #expect(summary.myNet == 55_000)
        #expect(summary.spentTogether == 104_000)
        #expect(summary.myShare == 35_000)
        #expect(summary.involvement(in: dinner) == .lent(60_000))
        #expect(summary.involvement(in: taxi) == .borrowed(5_000))
        #expect(summary.involvement(in: tea) == .notInvolved)
        #expect(summary.pair(with: greg) + summary.pair(with: mei) == 55_000)
    }

    @Test("You can only leave when settled; renaming keeps the group")
    func leaveAndRename() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SplitStore(folder: folder)
        let group = store.createGroup(name: "Lunch", myName: "Me", guests: ["Sam"])
        let me = try #require(store.me(in: group))
        let sam = try #require(store.groups[group]?.members.values.first { $0.displayName == "Sam" }).id
        store.save(SplitExpense(title: "Noodles", amountCents: 10_000, paidBy: sam, splitType: .equal,
                                shares: [me, sam].map { SplitShare(memberID: $0, value: 1) }), in: group)

        store.rename(group, to: "  Tutorial lunch ")
        #expect(store.groups[group]?.group?.name == "Tutorial lunch")

        store.leave(group)
        #expect(store.sortedGroups.count == 1)
        store.recordPayment(from: me, to: sam, amountCents: 5_000, in: group)
        store.leave(group)
        #expect(store.sortedGroups.isEmpty)
    }
}

@Suite("Add people")
@MainActor
struct AddPeopleTests {
    @Test("Friends come from your other groups, once each, never you")
    func friends() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SplitStore(folder: folder)
        let lunch = store.createGroup(name: "Lunch", myName: "Me", guests: ["Sam"])
        _ = store.createGroup(name: "Hall", myName: "Me", guests: ["Jason", "sam "])
        let trip = store.createGroup(name: "Trip", myName: "Me", guests: [])

        let friends = store.friends(except: trip)
        let names = Set(friends.map { $0.name.trimmingCharacters(in: .whitespaces).lowercased() })
        #expect(names == ["jason", "sam"])
        #expect(friends.count == 2)
        #expect(!friends.contains { $0.name == "Me" })
        #expect(store.friends(except: lunch).allSatisfy { $0.fromGroup != "Lunch" })
    }
}

@Suite("Budget ring")
struct BudgetRingTests {
    @Test("Green fills to the budget; the overspend fills a second lap, capped at full")
    func ringState() {
        #expect(BudgetRingState(progress: 0.55) == BudgetRingState(progress: 0.55))
        let under = BudgetRingState(progress: 0.545)
        #expect(under.greenFill == 0.545 && under.overFill == 0 && !under.isOver)
        let over = BudgetRingState(progress: 1.27)
        #expect(over.greenFill == 1 && abs(over.overFill - 0.27) < 0.0001 && over.isOver)
        #expect(BudgetRingState(progress: 3).overFill == 1)
        #expect(BudgetRingState(progress: -1).greenFill == 0)
        #expect(BudgetRingState(progress: .nan).greenFill == 0)
    }

    @Test("Whole dollars round to the nearest dollar")
    func wholeDollars() {
        #expect(hkdWhole(507_860) == "HK$5,079")
        #expect(hkdWhole(82_000) == "HK$820")
        #expect(hkdWhole(149) == "HK$1")
        #expect(hkdWhole(150) == "HK$2")
    }
}

@Suite("Holding the budget ring")
@MainActor
struct HoldDetailsTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Hong_Kong")!
        return calendar
    }()

    private func date(_ day: Int, month: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
    }

    @Test("Under budget: a daily amount until the month ends; over budget or past month: nothing")
    func allowance() {
        let under = BudgetPace(spentCents: 218_000, budgetCents: 300_000, month: date(1), now: date(19), calendar: calendar)
        let text = ContentView.dailyAllowanceText(pace: under, month: date(1), calendar: calendar)
        #expect(text?.hasPrefix("about HK$63 a day until 31") == true)

        let over = BudgetPace(spentCents: 312_000, budgetCents: 300_000, month: date(1), now: date(19), calendar: calendar)
        #expect(ContentView.dailyAllowanceText(pace: over, month: date(1), calendar: calendar) == nil)

        let past = BudgetPace(spentCents: 100_000, budgetCents: 300_000, month: date(1, month: 11), now: date(19), calendar: calendar)
        #expect(ContentView.dailyAllowanceText(pace: past, month: date(1, month: 11), calendar: calendar) == nil)
        #expect(ContentView.dailyAllowanceText(pace: nil, month: date(1), calendar: calendar) == nil)
    }
}

@Suite("Breakdown places and budget")
@MainActor
struct BreakdownPlacesTests {
    @Test("Place names: the shop, else the campus place, else somewhere else")
    func names() {
        let cafe = ExpensePlaceAnnotation.applying(group: .mc, service: "Café", preserving: "Social Corner")
        let canteen = ExpensePlaceAnnotation.applying(group: .mc, service: "Canteen", preserving: "Octopus purchase")
        #expect(PlaceRanking.name(for: cafe) == "Social Corner")
        #expect(PlaceRanking.name(for: canteen) == "MC Canteen")
        #expect(PlaceRanking.name(for: "MTR") == "MTR")
        #expect(PlaceRanking.name(for: "Octopus purchase") == "Somewhere else")
    }

    @Test("Ranked biggest first; at most eight bubbles with Other last")
    func ranking() {
        let payments = (0..<10).map { ("Shop \($0)", ($0 + 1) * 1_000) } + [("MTR", 500), ("MTR", 700)]
        let ranked = PlaceRanking.rank(payments.map { (merchant: $0.0, cents: $0.1) })
        #expect(ranked.first?.name == "Shop 9")
        #expect(ranked.count == 11)
        #expect(ranked.first { $0.name == "MTR" }?.detail == "2 trips")
        let bubbles = PlaceRanking.bubbles(from: ranked)
        #expect(bubbles.count == 8)
        #expect(bubbles.last?.name == "Other")
        #expect(bubbles.reduce(0) { $0 + $1.cents } == ranked.reduce(0) { $0 + $1.cents })
    }

    @Test("Bubbles never overlap, before or after fitting")
    func packing() {
        let packed = BubblePacker.pack([520, 300, 270, 260, 240, 210, 180, 150])
        #expect(!BubblePacker.overlaps(packed))
        let fitted = BubblePacker.fit(packed, width: 350, height: 322)
        #expect(!BubblePacker.overlaps(fitted))
        #expect(fitted.allSatisfy { $0.x - $0.r >= -0.5 && $0.x + $0.r <= 350.5 && $0.y - $0.r >= -0.5 && $0.y + $0.r <= 322.5 })
        #expect(fitted[0].r > fitted[7].r)
    }

    @Test("A month can have its own budget; otherwise the usual one")
    func monthlyBudget() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Hong_Kong")!
        let december = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5))!
        let january = calendar.date(from: DateComponents(year: 2027, month: 1, day: 5))!
        let overrides = MonthlyBudget.encode(["2026-12": 400_000])
        #expect(MonthlyBudget.cents(for: december, usual: 300_000, overrides: overrides, calendar: calendar) == 400_000)
        #expect(MonthlyBudget.cents(for: january, usual: 300_000, overrides: overrides, calendar: calendar) == 300_000)
        #expect(MonthlyBudget.decode("bad;2026-11=0;2026-10=5") == ["2026-10": 5])

        let payments: [(cents: Int, date: Date)] = [
            (300_000, calendar.date(from: DateComponents(year: 2026, month: 11, day: 3))!),
            (340_000, calendar.date(from: DateComponents(year: 2026, month: 10, day: 3))!),
            (999_999, december)
        ]
        #expect(MonthlyBudget.recentAverage(of: payments, before: december, calendar: calendar) == 320_000)
    }
}

private extension BubblePacker {
    // True if any two bubbles overlap by more than `tolerance` points.
    static func overlaps(_ bubbles: [Bubble], tolerance: Double = 0.5) -> Bool {
        for i in bubbles.indices {
            for j in bubbles.indices where j > i {
                let a = bubbles[i], b = bubbles[j]
                if hypot(a.x - b.x, a.y - b.y) < a.r + b.r - tolerance { return true }
            }
        }
        return false
    }
}
