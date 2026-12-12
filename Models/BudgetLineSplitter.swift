import Foundation
import SwiftData

/// How far an edit to an existing recurring budget line reaches, picked in
/// the line's editor when it's opened for a particular month.
enum BudgetEditScope: Hashable, CaseIterable {
    /// Only that month: written as a `BudgetOccurrenceOverride`.
    case thisMonth
    /// That month and every later one: the line is split there
    /// (`BudgetLineSplitter`), so the months before keep what they planned.
    case fromThisMonth
    /// Every month, past ones included: the row is edited in place. Its
    /// per-month overrides stay.
    case allMonths
}

/// "From this month on" for a budget line: end the line the month before
/// and carry on with an edited copy, so a raise from March leaves January's
/// and February's plans (on the dashboard carousel, in analytics and the
/// export) as they were.
///
/// Pure model work, no UI, so the tests pin it down. Call it inside
/// `BudgetCommitmentService.change`, like every budget edit.
///
/// Why a second row rather than a history of revisions inside one line: every
/// reader (the card, the calendar, `BudgetLineGroups`, `CategoryBudgetStatus`)
/// already does its maths per row and per month, and a row that's bounded by
/// its start and end months stays correct with no reader having to change.
@MainActor
enum BudgetLineSplitter {

    /// Edits `item` as far as `scope` reaches, through `apply` — the editor's
    /// draft writing itself onto a line. Returns the row that ends up holding
    /// the edit: `item`, or the new piece when the line was split.
    ///
    /// `.thisMonth` isn't handled here (it writes an override, through
    /// `BudgetMonthOnlyDraft`), and returns `item` untouched.
    @discardableResult
    static func edit(
        _ item: BudgetItem,
        scope: BudgetEditScope,
        month: Int,
        year: Int,
        in context: ModelContext,
        now: Date = .now,
        apply: (BudgetItem) -> Void
    ) -> BudgetItem {
        switch scope {
        case .thisMonth:
            return item
        case .allMonths:
            apply(item)
            return item
        case .fromThisMonth:
            // Nothing before this month to protect: the edit is the whole line.
            guard canSplit(item, month: month, year: year) else {
                apply(item)
                return item
            }
            let original = Fields(of: item)
            let before = item.editableFields
            apply(item)
            // Opened and saved without a change: no split, no stamp.
            guard item.editableFields != before else { return item }
            return splitOff(item, from: month, year: year, restoring: original, in: context, now: now)
        }
    }

    /// Whether "from this month on" needs a split: the line is recurring, ran
    /// before the month (no start, or an earlier one), and still runs in it.
    /// Otherwise there's no earlier month to keep and editing in place says
    /// the same thing.
    static func canSplit(_ item: BudgetItem, month: Int, year: Int) -> Bool {
        guard !item.isOneTime else { return false }
        if let startMonth = item.scheduleStartMonth, let startYear = item.scheduleStartYear,
           (startYear, startMonth) >= (year, month) {
            return false
        }
        if let endMonth = item.scheduleEndMonth, let endYear = item.scheduleEndYear,
           (endYear, endMonth) < (year, month) {
            return false
        }
        return true
    }

    /// Moves the edits already applied to `item` onto a new row that starts in
    /// the given month, and puts `item` back to `original`, ending the month
    /// before. Returns the new row.
    ///
    /// - The months from the split on follow the new row: its overrides move
    ///   across, and so do transactions that log an occurrence in those months
    ///   (logged early), so an occurrence already logged stays grey.
    /// - Both rows share a `seriesID`, which is how `SyncDeduplicator` spots
    ///   two devices splitting the same line.
    /// - Both are stamped as edited (`lastEditedAt`).
    static func splitOff(
        _ item: BudgetItem,
        from month: Int,
        year: Int,
        restoring original: Fields,
        in context: ModelContext,
        now: Date = .now,
        calendar: Calendar? = nil
    ) -> BudgetItem {
        // Resolved here: a default argument can't read a main-actor static.
        let calendar = calendar ?? CategoryBudgetStatus.calendar
        let piece = BudgetItem(kind: item.kind)
        context.insert(piece)
        Fields(of: item).write(to: piece)
        original.write(to: item)

        let series = item.seriesID ?? UUID().uuidString
        item.seriesID = series
        piece.seriesID = series

        let previous = previousMonth(month: month, year: year)
        item.scheduleEndMonth = previous.month
        item.scheduleEndYear = previous.year
        // The new piece starts at the split, unless the edit itself moved its
        // start later still.
        if !piece.isOneTime {
            let keepsLaterStart: Bool = {
                guard let startMonth = piece.scheduleStartMonth, let startYear = piece.scheduleStartYear else { return false }
                return (startYear, startMonth) > (year, month)
            }()
            if !keepsLaterStart {
                piece.scheduleStartMonth = month
                piece.scheduleStartYear = year
            }
        }

        for row in Array(item.overrides ?? []) where (row.year, row.month) >= (year, month) {
            row.item = piece
        }
        for transaction in Array(item.loggedTransactions ?? []) {
            guard let day = transaction.budgetOccurrenceDate else { continue }
            let comps = calendar.dateComponents([.year, .month], from: day)
            guard let txYear = comps.year, let txMonth = comps.month,
                  (txYear, txMonth) >= (year, month)
            else { continue }
            transaction.budgetItem = piece
        }
        // Today's reminder, if already seen, was seen for whichever piece runs
        // today; carrying the stamps over keeps it from replaying.
        piece.reminderAnnouncedFor = item.reminderAnnouncedFor
        piece.reminderAcknowledgedFor = item.reminderAcknowledgedFor

        item.lastEditedAt = now
        piece.lastEditedAt = now
        return piece
    }

    static func previousMonth(month: Int, year: Int) -> (month: Int, year: Int) {
        month == 1 ? (12, year - 1) : (month - 1, year)
    }

    /// Every stored field of a line that describes the plan — what a split
    /// copies onto the new piece and puts back on the old one. Leaves out the
    /// bookkeeping (`lastEditedAt`, `seriesID`, reminder stamps) and the
    /// relationships to logged transactions and overrides, which the split
    /// moves by month.
    struct Fields {
        let name: String
        let plannedAmount: Decimal
        let kind: TransactionKind
        let currencyCode: String
        let recurrenceUnitRaw: String?
        let recurrenceCount: Int
        let frequencyKindRaw: String
        let frequencyWeeks: Int
        let scheduleKindRaw: String
        let scheduleDay: Int?
        let scheduleMonth: Int?
        let scheduleYear: Int?
        let scheduleStartMonth: Int?
        let scheduleStartYear: Int?
        let scheduleEndMonth: Int?
        let scheduleEndYear: Int?
        let category: Category?

        init(of item: BudgetItem) {
            name = item.name
            plannedAmount = item.plannedAmount
            kind = item.kind
            currencyCode = item.currencyCode
            recurrenceUnitRaw = item.recurrenceUnitRaw
            recurrenceCount = item.recurrenceCount
            frequencyKindRaw = item.frequencyKindRaw
            frequencyWeeks = item.frequencyWeeks
            scheduleKindRaw = item.scheduleKindRaw
            scheduleDay = item.scheduleDay
            scheduleMonth = item.scheduleMonth
            scheduleYear = item.scheduleYear
            scheduleStartMonth = item.scheduleStartMonth
            scheduleStartYear = item.scheduleStartYear
            scheduleEndMonth = item.scheduleEndMonth
            scheduleEndYear = item.scheduleEndYear
            category = item.category
        }

        func write(to item: BudgetItem) {
            item.name = name
            item.plannedAmount = plannedAmount
            item.kind = kind
            item.currencyCode = currencyCode
            item.recurrenceUnitRaw = recurrenceUnitRaw
            item.recurrenceCount = recurrenceCount
            item.frequencyKindRaw = frequencyKindRaw
            item.frequencyWeeks = frequencyWeeks
            item.scheduleKindRaw = scheduleKindRaw
            item.scheduleDay = scheduleDay
            item.scheduleMonth = scheduleMonth
            item.scheduleYear = scheduleYear
            item.scheduleStartMonth = scheduleStartMonth
            item.scheduleStartYear = scheduleStartYear
            item.scheduleEndMonth = scheduleEndMonth
            item.scheduleEndYear = scheduleEndYear
            item.category = category
        }
    }
}

/// "Only this month" in a line's editor: the month's amount, whether it's
/// skipped, and its day. Read from the line's override for the month (or its
/// usual values), written back through the override helpers, which drop
/// whatever matches the usual line.
struct BudgetMonthOnlyDraft: Hashable {
    var amount: Decimal
    var isSkipped: Bool
    /// The month's day, for a line pinned to one (`usualDay` non-nil);
    /// ignored otherwise.
    var day: Int
    /// The usual values, for the form's captions.
    let usualAmount: Decimal
    let usualDay: Int?
    /// Whether the amount is a month's total (an averaged cadence) rather than
    /// one occurrence.
    let isMonthTotal: Bool

    /// A placeholder for an editor opened without a month (onboarding, a new
    /// line), where "only this month" isn't offered.
    static let empty = BudgetMonthOnlyDraft(amount: 0, isSkipped: false, day: 1, usualAmount: 0, usualDay: nil, isMonthTotal: false)

    private init(amount: Decimal, isSkipped: Bool, day: Int, usualAmount: Decimal, usualDay: Int?, isMonthTotal: Bool) {
        self.amount = amount
        self.isSkipped = isSkipped
        self.day = day
        self.usualAmount = usualAmount
        self.usualDay = usualDay
        self.isMonthTotal = isMonthTotal
    }

    @MainActor
    init(item: BudgetItem, month: Int, year: Int) {
        let monthOverride = item.override(month: month, year: year)
        usualAmount = item.usualMonthAmount
        isMonthTotal = item.recurrenceUnit.isAveraged
        usualDay = isMonthTotal ? nil : item.scheduleDay
        amount = monthOverride?.amount ?? usualAmount
        isSkipped = monthOverride?.isSkipped ?? false
        day = monthOverride?.day ?? usualDay ?? 1
    }

    /// Writes the month's values onto `item`. Wrap in
    /// `BudgetCommitmentService.change`.
    @MainActor
    func apply(to item: BudgetItem, month: Int, year: Int, in context: ModelContext, now: Date = .now) {
        item.setSkipped(isSkipped, month: month, year: year, in: context, now: now)
        item.setAmountOverride(amount, month: month, year: year, in: context, now: now)
        if usualDay != nil {
            item.setDayOverride(day, month: month, year: year, in: context, now: now)
        }
    }
}
