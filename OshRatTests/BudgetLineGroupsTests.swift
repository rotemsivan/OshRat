import Testing
import Foundation
import SwiftData
@testable import OshRat

/// The budget editor's nesting: needs / wants / other → category → line.
@MainActor
struct BudgetLineGroupsTests {

    private static func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: UserProfile.self, Account.self, Holding.self, Category.self,
                Transaction.self, TransactionAttachment.self, BudgetItem.self,
                BudgetOccurrenceOverride.self, Goal.self, FXRateSnapshot.self, UserProgress.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    private static func groups(_ items: [BudgetItem], fx: FXRateSnapshot? = nil, now: Date? = nil) -> BudgetLineGroups {
        BudgetLineGroups(items: items, preferredCurrency: "ILS", fxSnapshot: fx, now: now ?? .now)
    }

    private static func date(_ year: Int, _ month: Int) -> Date {
        CategoryBudgetStatus.calendar.date(from: DateComponents(year: year, month: month, day: 15))!
    }

    @Test func bucketsComeInOrderAndEmptyOnesAreDropped() throws {
        let context = try Self.makeContext()
        let dining = Category(name: "מסעדות", kind: .expense, nature: .want)
        let housing = Category(name: "דיור", kind: .expense, nature: .need)
        [dining, housing].forEach(context.insert)
        let items = [
            BudgetItem(plannedAmount: 300, kind: .expense, category: dining),
            BudgetItem(plannedAmount: 4000, kind: .expense, category: housing),
            // Income never appears among the expenses.
            BudgetItem(name: "משכורת", plannedAmount: 12000, kind: .income),
        ]
        items.forEach(context.insert)

        let result = Self.groups(items)
        #expect(result.sections.map(\.bucket) == [.needs, .wants])
        #expect(result.sections[0].monthlyTotal == 4000)
        #expect(result.sections[1].groups.first?.name == "מסעדות")
    }

    @Test func linesWithoutACategoryLandInOther() throws {
        let context = try Self.makeContext()
        let neutral = Category(name: "קניית ני״ע", kind: .expense, nature: .neutral)
        context.insert(neutral)
        let items = [
            BudgetItem(plannedAmount: 100, kind: .expense),
            BudgetItem(plannedAmount: 500, kind: .expense, category: neutral),
        ]
        items.forEach(context.insert)

        let other = try #require(Self.groups(items).sections.only)
        #expect(other.bucket == .other)
        #expect(other.groups.map(\.name) == ["קניית ני״ע", nil])
        #expect(other.groups.last?.id == "")
    }

    /// Totals are what the month on screen plans: a one-off and a yearly bill
    /// count in full in their month, and aren't listed or counted in others.
    @Test func totalsAreTheMonthsOwnPlan() throws {
        let context = try Self.makeContext()
        let groceries = Category(name: "סופר", kind: .expense, nature: .need)
        let housing = Category(name: "דיור", kind: .expense, nature: .need)
        [groceries, housing].forEach(context.insert)
        let items = [
            BudgetItem(plannedAmount: 1200, kind: .expense, category: groceries),
            BudgetItem(plannedAmount: 4000, kind: .expense, category: housing),
            BudgetItem(name: "שיפוץ", plannedAmount: 9000, kind: .expense, scheduleKind: .oneTime,
                       scheduleDay: 1, scheduleMonth: 3, scheduleYear: 2027, category: housing),
            BudgetItem(name: "ארנונה", plannedAmount: 2400, kind: .expense, recurrenceUnit: .year,
                       scheduleKind: .recurringYearly, scheduleMonth: 3, category: housing),
        ]
        items.forEach(context.insert)

        let march = try #require(Self.groups(items, now: Self.date(2027, 3)).sections.only)
        #expect(march.groups.map(\.name) == ["דיור", "סופר"])
        #expect(march.groups[0].monthlyTotal == 15400)
        #expect(march.groups[0].lines.count == 3)
        #expect(march.monthlyTotal == 16600)

        // April: the one-off is gone; the yearly bill is listed, at nothing.
        let april = try #require(Self.groups(items, now: Self.date(2027, 4)).sections.only)
        #expect(april.groups[0].lines.count == 2)
        #expect(april.monthlyTotal == 5200)
    }

    /// A line that hasn't started, or has ended, isn't in the month's groups;
    /// one that starts later is upcoming, soonest first.
    @Test func linesOutsideTheMonthAreLeftOutAndLaterOnesAreUpcoming() throws {
        let context = try Self.makeContext()
        let housing = Category(name: "דיור", kind: .expense, nature: .need)
        context.insert(housing)
        let old = BudgetItem(plannedAmount: 4000, kind: .expense, scheduleEndMonth: 2, scheduleEndYear: 2027, category: housing)
        let raised = BudgetItem(plannedAmount: 4300, kind: .expense, scheduleStartMonth: 3, scheduleStartYear: 2027, category: housing)
        let salary = BudgetItem(name: "משכורת", plannedAmount: 15000, kind: .income,
                                scheduleStartMonth: 6, scheduleStartYear: 2027)
        [old, raised, salary].forEach(context.insert)
        let items = [old, raised, salary]

        let february = try #require(Self.groups(items, now: Self.date(2027, 2)).sections.only)
        #expect(february.monthlyTotal == 4000)
        let upcomingInFebruary = BudgetLineGroups.upcoming(items: items, after: Self.date(2027, 2))
        #expect(upcomingInFebruary.map(\.amount) == [4300, 15000])
        #expect(upcomingInFebruary.first?.startMonth == 3)

        let march = try #require(Self.groups(items, now: Self.date(2027, 3)).sections.only)
        #expect(march.monthlyTotal == 4300)
        #expect(march.groups.only?.lines.only?.id == raised.persistentModelID)
        #expect(BudgetLineGroups.upcoming(items: items, after: Self.date(2027, 3)).map(\.kind) == [.income])
    }

    /// A month's own amount and a skip show on the line and in the totals.
    @Test func monthChangesShowOnTheLineAndInTheTotal() throws {
        let context = try Self.makeContext()
        let housing = Category(name: "דיור", kind: .expense, nature: .need)
        let gym = Category(name: "כושר", kind: .expense, nature: .want)
        [housing, gym].forEach(context.insert)
        let rent = BudgetItem(plannedAmount: 4000, kind: .expense, scheduleDay: 2, category: housing)
        let membership = BudgetItem(plannedAmount: 200, kind: .expense, category: gym)
        [rent, membership].forEach(context.insert)
        rent.setAmountOverride(4300, month: 3, year: 2027, in: context)
        membership.setSkipped(true, month: 3, year: 2027, in: context)

        let result = Self.groups([rent, membership], now: Self.date(2027, 3))
        let needs = try #require(result.sections.first { $0.bucket == .needs })
        let rentLine = try #require(needs.groups.only?.lines.only)
        #expect(rentLine.amount == 4300 && rentLine.usualAmount == 4000 && !rentLine.isSkipped)
        #expect(needs.monthlyTotal == 4300)

        let wants = try #require(result.sections.first { $0.bucket == .wants })
        let gymLine = try #require(wants.groups.only?.lines.only)
        #expect(gymLine.isSkipped && gymLine.amount == 200 && gymLine.usualAmount == nil)
        #expect(wants.monthlyTotal == 0)
    }

    @Test func foreignLinesConvertAndAMissingRateIsFlagged() throws {
        let context = try Self.makeContext()
        let subscriptions = Category(name: "מינויים", kind: .expense, nature: .want)
        context.insert(subscriptions)
        let items = [
            BudgetItem(plannedAmount: 10, kind: .expense, currencyCode: "USD", category: subscriptions),
            BudgetItem(plannedAmount: 20, kind: .expense, currencyCode: "GBP", category: subscriptions),
        ]
        items.forEach(context.insert)
        let fx = FXRateSnapshot(base: "USD", rates: ["ILS": 3.5])

        let result = Self.groups(items, fx: fx)
        #expect(result.sections.first?.monthlyTotal == 35)
        #expect(result.fxUnavailable)
        #expect(Self.groups([items[0]], fx: fx).fxUnavailable == false)
    }

    @Test func aLineWithoutANoteIsTitledByItsSchedule() throws {
        let context = try Self.makeContext()
        let gym = Category(name: "כושר", kind: .expense, nature: .want)
        context.insert(gym)
        let plain = BudgetItem(plannedAmount: 200, kind: .expense, scheduleDay: 10, category: gym)
        let named = BudgetItem(name: "חדר כושר", plannedAmount: 250, kind: .expense, category: gym)
        [plain, named].forEach(context.insert)

        let lines = try #require(Self.groups([plain, named]).sections.only?.groups.only?.lines)
        let titled = try #require(lines.first { $0.id == named.persistentModelID })
        #expect(titled.title == "חדר כושר")
        #expect(titled.subtitle == named.scheduleDescription)
        let untitled = try #require(lines.first { $0.id == plain.persistentModelID })
        #expect(untitled.title == plain.scheduleDescription)
        #expect(untitled.subtitle == nil)
    }
}

private extension Collection {
    /// The single element, or `nil` when there are none or several.
    var only: Element? { count == 1 ? first : nil }
}
