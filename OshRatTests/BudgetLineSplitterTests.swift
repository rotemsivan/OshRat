import Testing
import Foundation
import SwiftData
@testable import OshRat

/// "From this month on": the line ends the month before and an edited copy
/// carries on, so the months already planned keep what they planned.
@MainActor
struct BudgetLineSplitterTests {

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
        let rent = BudgetItem(name: "שכירות", plannedAmount: 4000, scheduleDay: 2)
        rent.recurrenceUnit = .month
        context.insert(rent)
        return rent
    }

    private static func lines(in context: ModelContext) throws -> [BudgetItem] {
        try context.fetch(FetchDescriptor<BudgetItem>())
    }

    // MARK: Splitting

    /// A raise from March: January and February keep ₪4,000, March on reads
    /// ₪4,300, and the two pieces share a series.
    @Test func aRaiseFromAMonthLeavesTheEarlierMonthsAlone() throws {
        let context = try Self.makeContext()
        let rent = Self.rent(in: context)
        let edited = Date.now.addingTimeInterval(60)

        let piece = BudgetLineSplitter.edit(rent, scope: .fromThisMonth, month: 3, year: 2027, in: context, now: edited) {
            $0.plannedAmount = 4300
        }

        #expect(piece !== rent)
        #expect(try Self.lines(in: context).count == 2)
        #expect(rent.plannedAmount == 4000)
        #expect(rent.scheduleEndMonth == 2 && rent.scheduleEndYear == 2027)
        #expect(piece.plannedAmount == 4300)
        #expect(piece.scheduleStartMonth == 3 && piece.scheduleStartYear == 2027)
        #expect(piece.scheduleDay == 2 && piece.name == "שכירות")
        #expect(rent.seriesID != nil && rent.seriesID == piece.seriesID)
        #expect(rent.lastEditedAt == edited && piece.lastEditedAt == edited)

        // What each month plans, summed over both rows.
        func planned(_ month: Int, _ year: Int) throws -> Decimal {
            try Self.lines(in: context).reduce(0) { $0 + $1.plannedAmount(inMonth: month, year: year) }
        }
        #expect(try planned(1, 2027) == 4000)
        #expect(try planned(2, 2027) == 4000)
        #expect(try planned(3, 2027) == 4300)
        #expect(try planned(12, 2028) == 4300)
    }

    /// January's split ends the old row in December of the year before.
    @Test func aSplitInJanuaryEndsTheOldRowInDecember() throws {
        let context = try Self.makeContext()
        let rent = Self.rent(in: context)
        BudgetLineSplitter.edit(rent, scope: .fromThisMonth, month: 1, year: 2028, in: context) { $0.plannedAmount = 4500 }
        #expect(rent.scheduleEndMonth == 12 && rent.scheduleEndYear == 2027)
    }

    /// Months from the split on follow the new piece: their overrides move
    /// across, earlier ones stay.
    @Test func overridesFromTheSplitOnMoveToTheNewPiece() throws {
        let context = try Self.makeContext()
        let rent = Self.rent(in: context)
        rent.setSkipped(true, month: 2, year: 2027, in: context)
        rent.setAmountOverride(4100, month: 3, year: 2027, in: context)
        rent.setAmountOverride(4200, month: 6, year: 2027, in: context)

        let piece = BudgetLineSplitter.edit(rent, scope: .fromThisMonth, month: 3, year: 2027, in: context) {
            $0.plannedAmount = 4300
        }

        #expect(rent.isSkipped(month: 2, year: 2027))
        #expect((rent.overrides ?? []).count == 1)
        #expect(piece.plannedAmount(inMonth: 3, year: 2027) == 4100)
        #expect(piece.plannedAmount(inMonth: 6, year: 2027) == 4200)
        #expect(piece.plannedAmount(inMonth: 4, year: 2027) == 4300)
        #expect((piece.overrides ?? []).count == 2)
    }

    /// A transaction that logs an occurrence before the split stays on the old
    /// row; one logging a month from the split on (logged early) follows it,
    /// so that occurrence stays logged.
    @Test func loggedOccurrencesFollowTheirMonth() throws {
        let context = try Self.makeContext()
        let rent = Self.rent(in: context)
        let february = Transaction(amount: 4000, date: Self.date(2027, 2, 2))
        let march = Transaction(amount: 4000, date: Self.date(2027, 2, 27))
        [february, march].forEach(context.insert)
        february.budgetItem = rent
        february.budgetOccurrenceDate = Self.date(2027, 2, 2)
        march.budgetItem = rent
        march.budgetOccurrenceDate = Self.date(2027, 3, 2)

        let piece = BudgetLineSplitter.edit(rent, scope: .fromThisMonth, month: 3, year: 2027, in: context) {
            $0.plannedAmount = 4300
        }

        #expect(february.budgetItem === rent)
        #expect(march.budgetItem === piece)
    }

    /// Every-N phase is kept: a quarterly bill anchored on January still lands
    /// in April and July after a split in March.
    @Test func aSplitKeepsAnEveryNMonthsPhase() throws {
        let context = try Self.makeContext()
        let bill = BudgetItem(plannedAmount: 900, recurrenceUnit: .month, recurrenceCount: 3,
                              scheduleMonth: 1, scheduleYear: 2027)
        context.insert(bill)

        let piece = BudgetLineSplitter.edit(bill, scope: .fromThisMonth, month: 3, year: 2027, in: context) {
            $0.plannedAmount = 1000
        }

        #expect(bill.plannedAmount(inMonth: 1, year: 2027) == 900)
        #expect(piece.plannedAmount(inMonth: 3, year: 2027) == 0)
        #expect(piece.plannedAmount(inMonth: 4, year: 2027) == 1000)
        #expect(piece.plannedAmount(inMonth: 7, year: 2027) == 1000)
    }

    // MARK: When there's nothing to split

    /// Saved without a change: no second row, no stamp.
    @Test func anUnchangedSaveDoesntSplit() throws {
        let context = try Self.makeContext()
        let rent = Self.rent(in: context)
        let stamp = rent.lastEditedAt

        let result = BudgetLineSplitter.edit(rent, scope: .fromThisMonth, month: 3, year: 2027, in: context) { _ in }

        #expect(result === rent)
        #expect(try Self.lines(in: context).count == 1)
        #expect(rent.scheduleEndMonth == nil && rent.seriesID == nil)
        #expect(rent.lastEditedAt == stamp)
    }

    /// A line that only starts in the month (or later) has no earlier month to
    /// keep, so "from this month on" edits it in place.
    @Test func aLineStartingThatMonthIsEditedInPlace() throws {
        let context = try Self.makeContext()
        let rent = Self.rent(in: context)
        rent.scheduleStartMonth = 3
        rent.scheduleStartYear = 2027
        #expect(BudgetLineSplitter.canSplit(rent, month: 3, year: 2027) == false)
        #expect(BudgetLineSplitter.canSplit(rent, month: 4, year: 2027))

        let result = BudgetLineSplitter.edit(rent, scope: .fromThisMonth, month: 3, year: 2027, in: context) {
            $0.plannedAmount = 4300
        }
        #expect(result === rent)
        #expect(rent.plannedAmount == 4300)
        #expect(try Self.lines(in: context).count == 1)
    }

    /// A one-time line, or one that ended before the month, never splits.
    @Test func oneTimeAndEndedLinesDontSplit() throws {
        let context = try Self.makeContext()
        let gift = BudgetItem(plannedAmount: 500, scheduleKind: .oneTime, scheduleDay: 5, scheduleMonth: 3, scheduleYear: 2027)
        let ended = Self.rent(in: context)
        ended.scheduleEndMonth = 1
        ended.scheduleEndYear = 2027
        context.insert(gift)
        #expect(BudgetLineSplitter.canSplit(gift, month: 3, year: 2027) == false)
        #expect(BudgetLineSplitter.canSplit(ended, month: 3, year: 2027) == false)
    }

    /// "All months" edits the row itself, and its per-month changes stay.
    @Test func allMonthsEditsInPlaceAndKeepsOverrides() throws {
        let context = try Self.makeContext()
        let rent = Self.rent(in: context)
        rent.setSkipped(true, month: 8, year: 2027, in: context)

        let result = BudgetLineSplitter.edit(rent, scope: .allMonths, month: 3, year: 2027, in: context) {
            $0.plannedAmount = 4300
        }

        #expect(result === rent)
        #expect(rent.plannedAmount(inMonth: 1, year: 2027) == 4300)
        #expect(rent.isSkipped(month: 8, year: 2027))
        #expect(try Self.lines(in: context).count == 1)
    }

    // MARK: Only this month

    /// The month-only draft reads the month's override and writes back only
    /// what differs from the usual line: a new amount and day for March.
    @Test func theMonthOnlyDraftWritesTheMonthsOverride() throws {
        let context = try Self.makeContext()
        let rent = Self.rent(in: context)

        var draft = BudgetMonthOnlyDraft(item: rent, month: 3, year: 2027)
        #expect(draft.amount == 4000 && draft.day == 2 && draft.usualDay == 2 && !draft.isSkipped)
        draft.amount = 4300
        draft.day = 10
        draft.apply(to: rent, month: 3, year: 2027, in: context)

        #expect(rent.plannedAmount(inMonth: 3, year: 2027) == 4300)
        let march = rent.occurrenceDate(inMonth: 3, year: 2027, calendar: Self.calendar)
        #expect(march == Self.date(2027, 3, 10))
        #expect(rent.plannedAmount(inMonth: 4, year: 2027) == 4000)

        // Reopened, it starts from March's values; set back, nothing is left.
        var reopened = BudgetMonthOnlyDraft(item: rent, month: 3, year: 2027)
        #expect(reopened.amount == 4300 && reopened.day == 10)
        reopened.amount = 4000
        reopened.day = 2
        reopened.apply(to: rent, month: 3, year: 2027, in: context)
        #expect((rent.overrides ?? []).isEmpty)
    }

    /// An averaged line's month-only amount is the month's total, measured
    /// against its usual monthly figure.
    @Test func anAveragedLinesMonthOnlyAmountIsTheMonthsTotal() throws {
        let context = try Self.makeContext()
        let coffee = BudgetItem(plannedAmount: 20, recurrenceUnit: .week, recurrenceCount: 1)
        context.insert(coffee)

        let draft = BudgetMonthOnlyDraft(item: coffee, month: 3, year: 2027)
        #expect(draft.isMonthTotal && draft.usualDay == nil)
        #expect(draft.amount == coffee.monthlyEquivalent)

        // Saving the untouched draft leaves no override.
        draft.apply(to: coffee, month: 3, year: 2027, in: context)
        #expect((coffee.overrides ?? []).isEmpty)
    }
}
