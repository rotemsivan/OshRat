import Testing
import Foundation
import SwiftData
@testable import OshRat

/// Budget lines that start later ("a raise from March") and the bounds that
/// every month-aware reader goes through.
@MainActor
struct BudgetScheduleBoundsTests {

    private static func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: UserProfile.self, Account.self, Holding.self, Category.self,
                Transaction.self, TransactionAttachment.self, BudgetItem.self,
                Goal.self, FXRateSnapshot.self, UserProgress.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    private static func date(_ year: Int, _ month: Int, _ day: Int = 1) -> Date {
        CategoryBudgetStatus.calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    // MARK: The start bound

    /// A monthly line from March 2027 doesn't touch February, and runs from
    /// March on, start month included.
    @Test func aMonthlyLineAppliesFromItsStartMonth() {
        let rent = BudgetItem(plannedAmount: 4300, scheduleStartMonth: 3, scheduleStartYear: 2027)
        #expect(!rent.appliesTo(month: 2, year: 2027))
        #expect(!rent.appliesTo(month: 12, year: 2026))
        #expect(rent.appliesTo(month: 3, year: 2027))
        #expect(rent.appliesTo(month: 1, year: 2028))
        #expect(rent.plannedAmount(inMonth: 2, year: 2027) == 0)
        #expect(rent.plannedAmount(inMonth: 3, year: 2027) == 4300)
    }

    /// Start and end together: both inclusive, nothing outside.
    @Test func startAndEndBoundTheLineInclusively() {
        let lease = BudgetItem(
            plannedAmount: 1000,
            scheduleStartMonth: 3, scheduleStartYear: 2027,
            scheduleEndMonth: 5, scheduleEndYear: 2027
        )
        let months = (1...7).filter { lease.appliesTo(month: $0, year: 2027) }
        #expect(months == [3, 4, 5])
    }

    /// The start bound only filters; the cadence keeps its own phase. Every
    /// 3 months anchored on January 2027, from May: July and October, not May.
    @Test func everyNMonthsKeepsItsPhaseAfterTheStart() {
        let line = BudgetItem(
            plannedAmount: 300, recurrenceUnit: .month, recurrenceCount: 3,
            scheduleMonth: 1, scheduleYear: 2027,
            scheduleStartMonth: 5, scheduleStartYear: 2027
        )
        let months = (1...12).filter { line.appliesTo(month: $0, year: 2027) }
        #expect(months == [7, 10])
    }

    /// A yearly line from 2028 skips its month in 2027.
    @Test func aYearlyLineWaitsForItsStartYear() {
        let insurance = BudgetItem(
            plannedAmount: 2400, recurrenceUnit: .year, scheduleKind: .recurringYearly,
            scheduleMonth: 4, scheduleStartMonth: 1, scheduleStartYear: 2028
        )
        #expect(!insurance.appliesTo(month: 4, year: 2027))
        #expect(insurance.appliesTo(month: 4, year: 2028))
    }

    /// One-time lines have no bounds: a stray start left on one is ignored.
    @Test func oneTimeLinesIgnoreTheStartBound() {
        let trip = BudgetItem(
            plannedAmount: 5000, scheduleKind: .oneTime,
            scheduleDay: 10, scheduleMonth: 2, scheduleYear: 2027,
            scheduleStartMonth: 6, scheduleStartYear: 2027
        )
        #expect(trip.appliesTo(month: 2, year: 2027))
    }

    /// Lines from before the field have no start, and apply as they always did.
    @Test func aLineWithoutAStartAppliesToEarlierMonths() {
        let old = BudgetItem(plannedAmount: 200)
        #expect(old.appliesTo(month: 1, year: 2020))
    }

    /// The occurrence date follows the bound too, so reminders and the
    /// calendar don't show a line before it begins.
    @Test func noOccurrenceDateBeforeTheStart() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let gym = BudgetItem(
            plannedAmount: 250, kind: .expense, scheduleDay: 5,
            scheduleStartMonth: 3, scheduleStartYear: 2027
        )
        #expect(gym.occurrenceDate(inMonth: 2, year: 2027, calendar: calendar) == nil)
        #expect(gym.occurrenceDate(inMonth: 3, year: 2027, calendar: calendar) != nil)
    }

    /// One occurrence's amount is the month's: zero before the start.
    @Test func occurrenceAmountIsZeroOutsideTheBounds() {
        let rent = BudgetItem(plannedAmount: 4300, scheduleDay: 2, scheduleStartMonth: 3, scheduleStartYear: 2027)
        #expect(rent.occurrenceAmount(on: Self.date(2027, 2, 2)) == 0)
        #expect(rent.occurrenceAmount(on: Self.date(2027, 3, 2)) == 4300)
    }

    // MARK: The editor's schedule

    /// The draft round-trips through the model: a start set in the editor is
    /// stored as month + year and read back on.
    @Test func theScheduleRoundTripsTheStart() {
        let item = BudgetItem(plannedAmount: 100)
        var schedule = BudgetSchedule()
        schedule.hasStartDate = true
        schedule.startDate = Self.date(2027, 3, 17)
        schedule.apply(to: item)
        #expect(item.scheduleStartMonth == 3)
        #expect(item.scheduleStartYear == 2027)

        let reread = BudgetSchedule(from: item)
        #expect(reread.hasStartDate)
        #expect(Calendar.current.component(.month, from: reread.startDate) == 3)

        // Switching it off clears both fields.
        schedule.hasStartDate = false
        schedule.apply(to: item)
        #expect(item.scheduleStartMonth == nil)
        #expect(item.scheduleStartYear == nil)
    }

    /// A one-time line never stores a start, whatever the toggle says.
    @Test func aOneTimeScheduleStoresNoStart() {
        let item = BudgetItem(plannedAmount: 100)
        var schedule = BudgetSchedule(isOneTime: true)
        schedule.hasStartDate = true
        schedule.apply(to: item)
        #expect(item.scheduleStartMonth == nil)
    }

    /// A start after the end can never apply; the editor refuses it.
    @Test func aStartAfterTheEndIsInvalid() {
        var schedule = BudgetSchedule()
        schedule.hasStartDate = true
        schedule.hasEndDate = true
        schedule.startDate = Self.date(2027, 6)
        schedule.endDate = Self.date(2027, 5)
        #expect(schedule.hasInvalidRange)
        schedule.endDate = Self.date(2027, 6, 20)  // the same month is fine
        #expect(!schedule.hasInvalidRange)
        schedule.hasEndDate = false
        schedule.endDate = Self.date(2020, 1)
        #expect(!schedule.hasInvalidRange)
    }

    /// The description names both bounds.
    @Test func theDescriptionNamesTheStart() {
        var schedule = BudgetSchedule()
        schedule.hasStartDate = true
        schedule.startDate = Self.date(2027, 3)
        #expect(schedule.hebrewDescription().contains("החל מ"))
        #expect(schedule.hebrewDescription().contains("2027"))
    }

    /// A half-finished onboarding budget saved by 1.3 has no start fields;
    /// it must still decode, or the whole saved setup would be thrown away.
    @Test func aScheduleSavedBeforeTheStartFieldStillDecodes() throws {
        let old = #"{"isOneTime":false,"count":2,"unit":"week","dayOfMonth":1,"usesSpecificDay":false,"month":3,"anchorYear":2026,"oneTimeDate":0,"hasEndDate":false,"endDate":0}"#
        let schedule = try JSONDecoder().decode(BudgetSchedule.self, from: Data(old.utf8))
        #expect(schedule.count == 2)
        #expect(schedule.unit == .week)
        #expect(!schedule.hasStartDate)
    }

    /// And a new one round-trips its start through JSON.
    @Test func aScheduleWithAStartRoundTripsThroughJSON() throws {
        var schedule = BudgetSchedule()
        schedule.hasStartDate = true
        schedule.startDate = Self.date(2027, 3)
        let decoded = try JSONDecoder().decode(BudgetSchedule.self, from: JSONEncoder().encode(schedule))
        #expect(decoded == schedule)
    }

    // MARK: Readers

    /// The editor's totals are the shown month's: a line from next year costs
    /// nothing yet, and an ended one costs nothing any more.
    @Test func editorTotalsLeaveOutLinesOutsideTheirBounds() throws {
        let context = try Self.makeContext()
        let housing = Category(name: "דיור", kind: .expense, nature: .need)
        context.insert(housing)
        let items = [
            BudgetItem(plannedAmount: 4000, kind: .expense, category: housing),
            BudgetItem(plannedAmount: 300, kind: .expense, scheduleStartMonth: 1, scheduleStartYear: 2028, category: housing),
            BudgetItem(plannedAmount: 500, kind: .expense, scheduleEndMonth: 6, scheduleEndYear: 2026, category: housing),
        ]
        items.forEach(context.insert)

        let groups = BudgetLineGroups(items: items, preferredCurrency: "ILS", fxSnapshot: nil, now: Self.date(2027, 3, 15))
        #expect(groups.sections.first?.monthlyTotal == 4000)
        // The editor shows one month: lines outside it aren't listed there
        // (a later one appears under "שינויים מתוכננים" instead).
        #expect(groups.sections.first?.groups.first?.lines.count == 1)
    }

    /// The month's plan, as the dashboard and the achievements read it,
    /// picks the new line up in its first month.
    @Test func aFutureLineJoinsTheCategoryBudgetInItsMonth() throws {
        let context = try Self.makeContext()
        let housing = Category(name: "דיור", kind: .expense, nature: .need)
        context.insert(housing)
        let raise = BudgetItem(plannedAmount: 300, kind: .expense, scheduleStartMonth: 3, scheduleStartYear: 2027, category: housing)
        context.insert(raise)

        let february = CategoryBudgetStatus.make(
            category: housing, containing: Self.date(2027, 2, 10), budgetItems: [raise],
            transactions: [], preferredCurrency: "ILS", fxSnapshot: nil
        )
        let march = CategoryBudgetStatus.make(
            category: housing, containing: Self.date(2027, 3, 10), budgetItems: [raise],
            transactions: [], preferredCurrency: "ILS", fxSnapshot: nil
        )
        #expect(february == nil)
        #expect(march?.planned == 300)
    }
}
