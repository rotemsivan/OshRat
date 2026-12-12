import Testing
import Foundation
import SwiftData
@testable import OshRat

/// One month of a recurring line that differs from the rest: its own amount,
/// a skip, a different day — and nothing else moving.
@MainActor
struct BudgetOverrideTests {

    private static func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: UserProfile.self, Account.self, Holding.self, Category.self,
                Transaction.self, TransactionAttachment.self, BudgetItem.self,
                BudgetOccurrenceOverride.self, Goal.self, FXRateSnapshot.self, UserProgress.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    private static let calendar = CategoryBudgetStatus.calendar

    private static func date(_ year: Int, _ month: Int, _ day: Int = 1) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private static func rent(in context: ModelContext) -> BudgetItem {
        let rent = BudgetItem(plannedAmount: 4000, scheduleDay: 2)
        rent.recurrenceUnit = .month
        context.insert(rent)
        return rent
    }

    // MARK: Amount

    /// "Rent is ₪4,300 in March": March reads 4,300, February and April the
    /// usual 4,000.
    @Test func anAmountOverrideChangesOnlyItsMonth() throws {
        let context = try Self.makeContext()
        let rent = Self.rent(in: context)
        rent.setAmountOverride(4300, month: 3, year: 2027, in: context)

        #expect(rent.plannedAmount(inMonth: 3, year: 2027) == 4300)
        #expect(rent.occurrenceAmount(inMonth: 3, year: 2027) == 4300)
        #expect(rent.occurrenceAmount(on: Self.date(2027, 3, 2)) == 4300)
        #expect(rent.plannedAmount(inMonth: 2, year: 2027) == 4000)
        #expect(rent.plannedAmount(inMonth: 4, year: 2027) == 4000)
        #expect(rent.plannedAmount(inMonth: 3, year: 2028) == 4000)
        #expect(rent.plannedAmount == 4000)
        #expect(rent.hasAmountOverride(month: 3, year: 2027))
    }

    /// Setting the usual amount again — or clearing — leaves no override behind.
    @Test func theUsualAmountClearsTheOverride() throws {
        let context = try Self.makeContext()
        let rent = Self.rent(in: context)
        rent.setAmountOverride(4300, month: 3, year: 2027, in: context)
        rent.setAmountOverride(4000, month: 3, year: 2027, in: context)
        #expect((rent.overrides ?? []).isEmpty)

        rent.setAmountOverride(4300, month: 3, year: 2027, in: context)
        rent.setAmountOverride(nil, month: 3, year: 2027, in: context)
        #expect((rent.overrides ?? []).isEmpty)
        #expect(!rent.hasAmountOverride(month: 3, year: 2027))
    }

    /// An every-3-weeks line has no single occurrence: its override is the
    /// month's total, and one visit still costs the usual amount.
    @Test func anAveragedLinesOverrideIsTheMonthsTotal() throws {
        let context = try Self.makeContext()
        let barber = BudgetItem(plannedAmount: 90, recurrenceUnit: .week, recurrenceCount: 3)
        context.insert(barber)
        barber.setAmountOverride(300, month: 5, year: 2027, in: context)

        #expect(barber.plannedAmount(inMonth: 5, year: 2027) == 300)
        #expect(barber.plannedAmount(inMonth: 6, year: 2027) == barber.monthlyEquivalent)
        #expect(barber.occurrenceAmount(inMonth: 5, year: 2027) == 90)
    }

    // MARK: Skip

    /// A skipped month plans nothing, has no date (so no dot that counts and
    /// no reminder), but the calendar can still find it to undo the skip.
    @Test func aSkippedMonthPlansNothing() throws {
        let context = try Self.makeContext()
        let gym = Self.rent(in: context)
        gym.setSkipped(true, month: 8, year: 2027, in: context)

        #expect(!gym.appliesTo(month: 8, year: 2027))
        #expect(gym.appliesToSchedule(month: 8, year: 2027))
        #expect(gym.plannedAmount(inMonth: 8, year: 2027) == 0)
        #expect(gym.occurrenceAmount(inMonth: 8, year: 2027) == 0)
        #expect(gym.occurrenceDate(inMonth: 8, year: 2027, calendar: Self.calendar) == nil)
        #expect(gym.occurrenceDate(inMonth: 8, year: 2027, calendar: Self.calendar, includingSkipped: true) == Self.date(2027, 8, 2))
        #expect(gym.appliesTo(month: 9, year: 2027))
        #expect(gym.plannedAmount(inMonth: 7, year: 2027) == 4000)
    }

    /// Bringing a month back removes the override, and a skip keeps the
    /// month's own amount for when it's undone.
    @Test func undoingASkipRestoresTheMonth() throws {
        let context = try Self.makeContext()
        let rent = Self.rent(in: context)
        rent.setAmountOverride(4300, month: 3, year: 2027, in: context)
        rent.setSkipped(true, month: 3, year: 2027, in: context)
        #expect(rent.plannedAmount(inMonth: 3, year: 2027) == 0)

        rent.setSkipped(false, month: 3, year: 2027, in: context)
        #expect(rent.plannedAmount(inMonth: 3, year: 2027) == 4300)

        rent.setAmountOverride(nil, month: 3, year: 2027, in: context)
        #expect((rent.overrides ?? []).isEmpty)
    }

    /// Un-skipping a month that was never skipped is no edit at all: no row,
    /// and the line's edit stamp (which the achievements read) stays put.
    @Test func aNoOpChangeLeavesNoTrace() throws {
        let context = try Self.makeContext()
        let rent = Self.rent(in: context)
        let stamp = Self.date(2026, 1, 1)
        rent.lastEditedAt = stamp

        rent.setSkipped(false, month: 3, year: 2027, in: context)
        rent.setAmountOverride(nil, month: 3, year: 2027, in: context)

        #expect((rent.overrides ?? []).isEmpty)
        #expect(rent.lastEditedAt == stamp)
    }

    /// A real change is a budget edit: it stamps the line.
    @Test func anOverrideStampsTheLineAsEdited() throws {
        let context = try Self.makeContext()
        let rent = Self.rent(in: context)
        rent.lastEditedAt = Self.date(2026, 1, 1)
        let now = Self.date(2027, 2, 10)

        rent.setSkipped(true, month: 3, year: 2027, in: context, now: now)
        #expect(rent.lastEditedAt == now)
    }

    // MARK: Day

    /// A month can land on a different day without moving the others.
    @Test func aDayOverrideMovesOnlyItsMonth() throws {
        let context = try Self.makeContext()
        let rent = Self.rent(in: context)
        let override = BudgetOccurrenceOverride(year: 2027, month: 3, day: 15)
        context.insert(override)
        override.item = rent

        #expect(rent.occurrenceDate(inMonth: 3, year: 2027, calendar: Self.calendar) == Self.date(2027, 3, 15))
        #expect(rent.occurrenceDate(inMonth: 4, year: 2027, calendar: Self.calendar) == Self.date(2027, 4, 2))
        #expect(rent.plannedAmount(inMonth: 3, year: 2027) == 4000)
    }

    // MARK: Edges

    /// One-time lines are edited directly; an override can't attach to them.
    @Test func oneTimeLinesTakeNoOverride() throws {
        let context = try Self.makeContext()
        let gift = BudgetItem(plannedAmount: 500, scheduleKind: .oneTime, scheduleDay: 5, scheduleMonth: 6, scheduleYear: 2027)
        context.insert(gift)
        gift.setSkipped(true, month: 6, year: 2027, in: context)
        gift.setAmountOverride(800, month: 6, year: 2027, in: context)

        #expect((gift.overrides ?? []).isEmpty)
        #expect(gift.plannedAmount(inMonth: 6, year: 2027) == 500)
    }

    /// Two devices changed the same month before syncing: the newest counts.
    @Test func theNewestOfTwinOverridesCounts() throws {
        let context = try Self.makeContext()
        let rent = Self.rent(in: context)
        let older = BudgetOccurrenceOverride(year: 2027, month: 3, amount: 4100, updatedAt: Self.date(2027, 2, 1))
        let newer = BudgetOccurrenceOverride(year: 2027, month: 3, amount: 4300, updatedAt: Self.date(2027, 2, 5))
        for row in [older, newer] {
            context.insert(row)
            row.item = rent
        }
        #expect(rent.plannedAmount(inMonth: 3, year: 2027) == 4300)
    }

    /// Outside the line's bounds an override changes nothing.
    @Test func anOverrideOutsideTheBoundsIsIgnored() throws {
        let context = try Self.makeContext()
        let lease = BudgetItem(plannedAmount: 4000, scheduleStartMonth: 3, scheduleStartYear: 2027)
        context.insert(lease)
        lease.setAmountOverride(4500, month: 2, year: 2027, in: context)
        #expect(lease.plannedAmount(inMonth: 2, year: 2027) == 0)
    }

    /// The transaction card's category bar reads the month's own plan.
    @Test func aCategorysBudgetFollowsTheMonth() throws {
        let context = try Self.makeContext()
        let housing = Category(name: "דיור", kind: .expense)
        context.insert(housing)
        let rent = Self.rent(in: context)
        rent.category = housing
        rent.setAmountOverride(4300, month: 3, year: 2027, in: context)
        try context.save()

        let march = CategoryBudgetStatus.make(
            category: housing, containing: Self.date(2027, 3, 10),
            budgetItems: [rent], transactions: [],
            preferredCurrency: "ILS", fxSnapshot: nil
        )
        #expect(march?.planned == 4300)
    }
}
