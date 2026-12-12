import Foundation
import SwiftData

/// One planned line in the user's budget: how much they intend to
/// earn or spend, and how often. Two flavours, distinguished by `kind`:
///
/// * **Income** — `kind = .income`, `name` holds the source label
///   ("משכורת", "עבודה צדדית"), `category` is usually nil.
/// * **Expense** — `kind = .expense`, `category` is required, `name` is
///   an optional free-text note (e.g. "ספר" for a barber under "טיפוח").
///
/// Most budget lines are monthly. `everyXWeeks` covers things like a
/// barber visit every 3 weeks; the dashboard uses `monthlyEquivalent`
/// to roll that into a single monthly total.
@Model
final class BudgetItem {
    /// Free-text label. For income, this is the source name; for
    /// expense, an optional clarifying note about this specific line.
    var name: String = ""

    /// Amount per occurrence. For monthly lines this is also the
    /// monthly total; for `everyXWeeks` lines it's the per-visit amount.
    /// Computed monthly equivalents go through `monthlyEquivalent`.
    var plannedAmount: Decimal = 0

    var kind: TransactionKind = TransactionKind.expense
    var currencyCode: String = "ILS"

    // MARK: - Recurrence (modern cadence model)

    /// Raw value of the recurrence unit ("every N <unit>"). **Optional on
    /// purpose:** `nil` marks a pre-`RecurrenceUnit` row, and `recurrenceUnit`
    /// then reconstructs the cadence from the legacy `frequencyKind`/
    /// `scheduleKind` fields. New rows always set it. (Optional + the count's
    /// default keep us CloudKit-safe and need no custom migration.)
    var recurrenceUnitRaw: String?

    /// The "N" in "every N <unit>" (e.g. 3 in "every 3 weeks"). Defaults to 1
    /// and is ignored on legacy rows (where `recurrenceUnitRaw` is `nil`).
    var recurrenceCount: Int = 1

    // MARK: - Legacy cadence (kept for migration only)

    /// Legacy frequency kind. Superseded by `recurrenceUnit`; read only as a
    /// fallback for rows persisted before the unit model existed.
    var frequencyKindRaw: String = BudgetFrequencyKind.monthly.rawValue

    /// Legacy weekly interval. Superseded by `recurrenceCount`; read only as a
    /// fallback for old `.everyXWeeks` rows.
    var frequencyWeeks: Int = 1

    // MARK: - Scheduling

    /// Raw value of the schedule kind. Defaults to recurring-monthly so
    /// every pre-existing budget row behaves exactly as before (it counts
    /// toward every month). See `BudgetScheduleKind`.
    var scheduleKindRaw: String = BudgetScheduleKind.recurringMonthly.rawValue

    /// Optional day-of-month (1...31) the line is pinned to — e.g. salary
    /// on the 10th, rent on the 2nd. `nil` means "no specific day", which
    /// is the historical behaviour for plain monthly budgets. Clamped to
    /// the month's real length when resolved to a date.
    var scheduleDay: Int?

    /// Month-of-year (1...12) for `.recurringYearly` and `.oneTime` lines.
    /// `nil` for plain monthly lines.
    var scheduleMonth: Int?

    /// Calendar year for `.oneTime` lines only. `nil` otherwise.
    var scheduleYear: Int?

    /// Optional start bound for recurring lines — the first month (inclusive)
    /// the line applies, for a plan that begins later ("a raise from March",
    /// "a lease from next year"). `nil` = no start, which is how every line
    /// from before the field behaves: it applies to every month back. Stored
    /// as month + year like the end bound. Ignored for `.oneTime`.
    var scheduleStartMonth: Int?
    var scheduleStartYear: Int?

    /// Optional end bound for recurring lines — the last month (inclusive)
    /// the line still applies. Stored as month + year because the limit is
    /// month-granular ("until January 2028"). `nil` = runs indefinitely.
    /// Ignored for `.oneTime`.
    var scheduleEndMonth: Int?
    var scheduleEndYear: Int?

    /// Links the pieces of a line that was changed "from this month on"
    /// (`BudgetLineSplitter`): the old row ends the month before, a copy
    /// carries on from that month, and both share this id. `nil` for a line
    /// that was never split. Not in `editableFields`: the user never edits it.
    var seriesID: String?

    var category: Category?

    /// When this line was last created or changed. The budget achievements
    /// require a month's budget to have been settled *before* the month
    /// began — otherwise "stay under budget" is won by raising the budget on
    /// the 28th (ACHIEVEMENTS.md §0.2).
    ///
    /// `nil` marks a line that predates the field, which reads as "untouched
    /// since long ago". Stamped by `init` and by `stampEdit(ifChangedFrom:)`;
    /// deleting a line can't stamp a row that no longer exists, so that goes
    /// through `UserProgress.budgetLastTouchedAt` instead.
    var lastEditedAt: Date?

    // MARK: - Logging & reminders

    /// Transactions logged from this line's occurrences (the reminder toast
    /// or the calendar's wallet swipe). Nullify: deleting the line keeps the
    /// money history. Which occurrence each one logs is on
    /// `Transaction.budgetOccurrenceDate`.
    @Relationship(deleteRule: .nullify, inverse: \Transaction.budgetItem)
    var loggedTransactions: [Transaction]? = []

    /// Months where this line differs from its usual amount, day or isn't
    /// happening at all (see `BudgetOccurrenceOverride`). Cascade: a month's
    /// change means nothing without its line.
    @Relationship(deleteRule: .cascade, inverse: \BudgetOccurrenceOverride.item)
    var overrides: [BudgetOccurrenceOverride]? = []

    /// Start of the day whose reminder toast has already played for this
    /// line, so it plays once per occurrence rather than on every launch.
    ///
    /// Stored on the line rather than in `UserDefaults` (where the overrun
    /// latch lives) because it's per line: it has to follow the line and go
    /// away with it, and a `UserDefaults` key would need a stable string for a
    /// `PersistentIdentifier`. Both reminder fields are deliberately *not* in
    /// `editableFields` — seeing a reminder isn't editing the budget.
    var reminderAnnouncedFor: Date?

    /// Start of the day the user last saw this line's occurrence in the
    /// calendar tab. Clears the calendar tab's reminder badge for that day.
    var reminderAcknowledgedFor: Date?

    init(
        name: String = "",
        plannedAmount: Decimal = 0,
        kind: TransactionKind = .expense,
        currencyCode: String = "ILS",
        recurrenceUnit: RecurrenceUnit? = nil,
        recurrenceCount: Int = 1,
        frequencyKind: BudgetFrequencyKind = .monthly,
        frequencyWeeks: Int = 1,
        scheduleKind: BudgetScheduleKind = .recurringMonthly,
        scheduleDay: Int? = nil,
        scheduleMonth: Int? = nil,
        scheduleYear: Int? = nil,
        scheduleStartMonth: Int? = nil,
        scheduleStartYear: Int? = nil,
        scheduleEndMonth: Int? = nil,
        scheduleEndYear: Int? = nil,
        category: Category? = nil
    ) {
        self.name = name
        self.plannedAmount = plannedAmount
        self.kind = kind
        self.currencyCode = currencyCode
        self.recurrenceUnitRaw = recurrenceUnit?.rawValue
        self.recurrenceCount = recurrenceCount
        self.frequencyKindRaw = frequencyKind.rawValue
        self.frequencyWeeks = frequencyWeeks
        self.scheduleKindRaw = scheduleKind.rawValue
        self.scheduleDay = scheduleDay
        self.scheduleMonth = scheduleMonth
        self.scheduleYear = scheduleYear
        self.scheduleStartMonth = scheduleStartMonth
        self.scheduleStartYear = scheduleStartYear
        self.scheduleEndMonth = scheduleEndMonth
        self.scheduleEndYear = scheduleEndYear
        self.category = category
        self.lastEditedAt = .now
    }

    // MARK: - Edit tracking

    /// Every stored field the editors can change, captured as a value so a
    /// save can tell a real edit from "opened the line and tapped save".
    /// Stamping unconditionally would cost an honest user the month's budget
    /// achievements for merely looking.
    struct EditableFields: Equatable {
        let name: String
        let plannedAmount: Decimal
        let kind: TransactionKind
        let currencyCode: String
        let recurrenceUnitRaw: String?
        let recurrenceCount: Int
        let scheduleKindRaw: String
        let scheduleDay: Int?
        let scheduleMonth: Int?
        let scheduleYear: Int?
        let scheduleStartMonth: Int?
        let scheduleStartYear: Int?
        let scheduleEndMonth: Int?
        let scheduleEndYear: Int?
        let categoryID: PersistentIdentifier?
    }

    var editableFields: EditableFields {
        EditableFields(
            name: name,
            plannedAmount: plannedAmount,
            kind: kind,
            currencyCode: currencyCode,
            recurrenceUnitRaw: recurrenceUnitRaw,
            recurrenceCount: recurrenceCount,
            scheduleKindRaw: scheduleKindRaw,
            scheduleDay: scheduleDay,
            scheduleMonth: scheduleMonth,
            scheduleYear: scheduleYear,
            scheduleStartMonth: scheduleStartMonth,
            scheduleStartYear: scheduleStartYear,
            scheduleEndMonth: scheduleEndMonth,
            scheduleEndYear: scheduleEndYear,
            categoryID: category?.persistentModelID
        )
    }

    /// Move `lastEditedAt` to `now` if anything differs from `before`.
    func stampEdit(ifChangedFrom before: EditableFields, now: Date = .now) {
        guard editableFields != before else { return }
        lastEditedAt = now
    }

    // MARK: - Computed

    /// Typed view of the stored raw frequency kind. **Legacy** — kept for the
    /// recurrence fallback below. Fallback to monthly keeps old rows working.
    var frequencyKind: BudgetFrequencyKind {
        get { BudgetFrequencyKind(rawValue: frequencyKindRaw) ?? .monthly }
        set { frequencyKindRaw = newValue.rawValue }
    }

    /// The recurrence unit. Prefers the modern `recurrenceUnitRaw`; for rows
    /// that predate it, reconstructs the unit from the legacy schedule +
    /// frequency fields so historical budgets keep their original cadence.
    var recurrenceUnit: RecurrenceUnit {
        get {
            if let raw = recurrenceUnitRaw, let unit = RecurrenceUnit(rawValue: raw) {
                return unit
            }
            // Legacy fallback.
            switch scheduleKind {
            case .recurringYearly:
                return .year
            case .recurringMonthly:
                return frequencyKind == .everyXWeeks ? .week : .month
            case .oneTime:
                return .month // unused for one-time lines
            }
        }
        set { recurrenceUnitRaw = newValue.rawValue }
    }

    /// The "N" in "every N <unit>", never below 1. Falls back to the legacy
    /// `frequencyWeeks` for old weekly rows, otherwise 1.
    var recurrenceCountValue: Int {
        get {
            if recurrenceUnitRaw != nil { return max(recurrenceCount, 1) }
            // Legacy: only weekly rows carried a count, in `frequencyWeeks`.
            if scheduleKind == .recurringMonthly, frequencyKind == .everyXWeeks {
                return max(frequencyWeeks, 1)
            }
            return 1
        }
        set { recurrenceCount = max(newValue, 1) }
    }

    /// A one-time line is a single dated event rather than a recurring one.
    var isOneTime: Bool { scheduleKind == .oneTime }

    /// True when the line contributes to *every* month — either an averaged
    /// sub-monthly cadence or a plain "every month" line. Lines that land on
    /// select months only (yearly, every-N-months, one-time) return `false`.
    var landsEveryMonth: Bool {
        guard !isOneTime else { return false }
        if recurrenceUnit.isAveraged { return true }
        return recurrenceUnit == .month && recurrenceCountValue == 1
    }

    /// Whether the cadence is worth surfacing in a compact row — anything
    /// other than a plain "every month, no specific day" line.
    var hasNoteworthySchedule: Bool {
        isOneTime
            || recurrenceUnit != .month
            || recurrenceCountValue != 1
            || scheduleDay != nil
    }

    /// Per-month equivalent of this line. For **averaged** cadences (days/
    /// weeks) this is the smooth monthly figure the dashboard rolls up — we
    /// approximate "30 days in a month" since the question is "roughly per
    /// month", e.g. every-3-weeks at ₪100 ≈ ₪143/month. For **landing**
    /// cadences (months/years) it's the long-run average for reference only;
    /// the budget itself uses `plannedAmount(inMonth:year:)`, which drops the
    /// whole amount into the months the line actually occurs.
    var monthlyEquivalent: Decimal {
        let n = Decimal(recurrenceCountValue)
        switch recurrenceUnit {
        case .day:
            return plannedAmount * (Decimal(30) / n)
        case .week:
            // 30 days/month divided by (weeks × 7) gives occurrences/month.
            return plannedAmount * (Decimal(30) / (n * 7))
        case .month:
            return plannedAmount / n
        case .year:
            return plannedAmount / (n * 12)
        }
    }

    // MARK: - Schedule

    /// Typed view of the stored schedule kind. Fallback to recurring
    /// monthly keeps migrated rows (which have no value yet) working.
    var scheduleKind: BudgetScheduleKind {
        get { BudgetScheduleKind(rawValue: scheduleKindRaw) ?? .recurringMonthly }
        set { scheduleKindRaw = newValue.rawValue }
    }

    /// Whether this line counts toward the budget of the given month.
    ///
    /// * Averaged cadences (days/weeks) and plain "every month" lines count
    ///   in every month.
    /// * "Every N months" lands on months whose distance from the anchor
    ///   month is a multiple of N; "every N years" lands in the anchor month
    ///   of every Nth year. `scheduleMonth`/`scheduleYear` hold that anchor.
    /// * One-time lines count only in their exact month and year.
    /// * A month the user skipped (`BudgetOccurrenceOverride.isSkipped`)
    ///   doesn't count, so nothing is planned, drawn or reminded for it.
    func appliesTo(month: Int, year: Int) -> Bool {
        appliesToSchedule(month: month, year: year) && !isSkipped(month: month, year: year)
    }

    /// Whether the cadence and bounds land the line in the month, ignoring a
    /// skip. The calendar uses it to keep a skipped occurrence on screen, so
    /// the skip can be undone where it was made.
    func appliesToSchedule(month: Int, year: Int) -> Bool {
        if isOneTime {
            return scheduleMonth == month && scheduleYear == year
        }
        guard isWithinScheduleBounds(month: month, year: year) else { return false }
        let n = recurrenceCountValue
        switch recurrenceUnit {
        case .day, .week:
            return true
        case .month:
            guard n > 1 else { return true } // plain every-month line
            // Phase against the anchor (its absolute month index). Floored
            // modulo so months *before* the anchor stay in phase too.
            let anchorMonth = scheduleMonth ?? month
            let anchorYear = scheduleYear ?? year
            let delta = (year * 12 + month) - (anchorYear * 12 + anchorMonth)
            return Self.flooredMod(delta, n) == 0
        case .year:
            guard let anchorMonth = scheduleMonth, month == anchorMonth else { return false }
            guard n > 1 else { return true } // every year, in its month
            let anchorYear = scheduleYear ?? year
            return Self.flooredMod(year - anchorYear, n) == 0
        }
    }

    /// Whether the month falls inside a recurring line's optional start and
    /// end bounds, both inclusive: "from March 2027 until January 2028"
    /// includes March and January. Says nothing about the cadence; one-time
    /// lines have no bounds and always pass.
    func isWithinScheduleBounds(month: Int, year: Int) -> Bool {
        guard !isOneTime else { return true }
        if let startMonth = scheduleStartMonth, let startYear = scheduleStartYear,
           (year, month) < (startYear, startMonth) {
            return false
        }
        if let endMonth = scheduleEndMonth, let endYear = scheduleEndYear,
           (year, month) > (endYear, endMonth) {
            return false
        }
        return true
    }

    /// The amount one occurrence of this line plans in the given month: what
    /// a reminder, a calendar row or a pre-filled transaction shows. Zero when
    /// the line doesn't occur that month.
    ///
    /// Today that's the line's `plannedAmount` whenever it applies. It's a
    /// function of the month anyway, so every place that shows a single
    /// occurrence already asks the right question when a month can carry an
    /// amount of its own.
    func occurrenceAmount(inMonth month: Int, year: Int) -> Decimal {
        guard appliesTo(month: month, year: year) else { return 0 }
        // An averaged line's override is the month's total, not one visit.
        guard !recurrenceUnit.isAveraged else { return plannedAmount }
        return override(month: month, year: year)?.amount ?? plannedAmount
    }

    /// `occurrenceAmount(inMonth:year:)` for the month containing `day`, read
    /// in a Gregorian calendar since the line's month numbers are Gregorian.
    func occurrenceAmount(on day: Date, calendar: Calendar = CategoryBudgetStatus.calendar) -> Decimal {
        let comps = calendar.dateComponents([.month, .year], from: day)
        guard let month = comps.month, let year = comps.year else { return 0 }
        return occurrenceAmount(inMonth: month, year: year)
    }

    /// The amount this line contributes to a *specific* month's budget.
    /// Averaged cadences contribute their monthly equivalent every month;
    /// landing cadences (every N months/years) and one-time lines drop their
    /// whole planned amount into the months they occur in, and nothing else.
    func plannedAmount(inMonth month: Int, year: Int) -> Decimal {
        guard appliesTo(month: month, year: year) else { return 0 }
        if isOneTime { return plannedAmount }
        if let amount = override(month: month, year: year)?.amount { return amount }
        return recurrenceUnit.isAveraged ? monthlyEquivalent : plannedAmount
    }

    // MARK: - Per-month overrides

    /// The month's override, if the line has one. One-time lines have none.
    /// Should two exist (two devices, before `SyncDeduplicator` ran), the
    /// newest is the one that counts.
    func override(month: Int, year: Int) -> BudgetOccurrenceOverride? {
        guard !isOneTime, let overrides, !overrides.isEmpty else { return nil }
        return overrides
            .filter { $0.month == month && $0.year == year }
            .max { $0.updatedAt < $1.updatedAt }
    }

    /// Whether the user skipped this month of a recurring line.
    func isSkipped(month: Int, year: Int) -> Bool {
        override(month: month, year: year)?.isSkipped == true
    }

    /// Whether this month's amount differs from the line's usual one.
    func hasAmountOverride(month: Int, year: Int) -> Bool {
        override(month: month, year: year)?.amount != nil
    }

    /// What a month of this line normally costs, in the terms a month's
    /// override amount is written in: one occurrence for a landing cadence,
    /// the month's total for an averaged one (every N days or weeks).
    var usualMonthAmount: Decimal {
        recurrenceUnit.isAveraged ? monthlyEquivalent : plannedAmount
    }

    /// Whether the budget editor lists the line under the given month: a
    /// one-time line in its own month, a recurring one inside its bounds.
    func isListed(inMonth month: Int, year: Int) -> Bool {
        if isOneTime { return scheduleMonth == month && scheduleYear == year }
        return isWithinScheduleBounds(month: month, year: year)
    }

    /// Whether the line only begins after the given month: a recurring line
    /// whose start bound is later, or a one-time line dated later. The budget
    /// editor shows these as "שינויים מתוכננים".
    func beginsAfter(month: Int, year: Int) -> Bool {
        if isOneTime {
            guard let lineMonth = scheduleMonth, let lineYear = scheduleYear else { return false }
            return (lineYear, lineMonth) > (year, month)
        }
        guard let startMonth = scheduleStartMonth, let startYear = scheduleStartYear else { return false }
        return (startYear, startMonth) > (year, month)
    }

    /// Floored modulo (result has the divisor's sign), so phase maths work
    /// for months/years on either side of the anchor. `n` is assumed ≥ 1.
    static func flooredMod(_ a: Int, _ n: Int) -> Int {
        let r = a % n
        return r >= 0 ? r : r + n
    }

    /// The concrete calendar date this line lands on within the given
    /// month, or `nil` when it has no specific day (or doesn't apply that
    /// month). The day is clamped to the month's real length so "the 31st"
    /// resolves to Feb 28/29 rather than rolling into March.
    func occurrenceDate(
        inMonth month: Int,
        year: Int,
        calendar: Calendar = .current,
        shiftIncomeToBusinessDay: Bool = true,
        includingSkipped: Bool = false
    ) -> Date? {
        let lands = includingSkipped
            ? appliesToSchedule(month: month, year: year)
            : appliesTo(month: month, year: year)
        let monthOverride = isOneTime ? nil : override(month: month, year: year)
        guard lands, let day = monthOverride?.day ?? scheduleDay else { return nil }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        guard let firstOfMonth = calendar.date(from: comps),
              let range = calendar.range(of: .day, in: .month, for: firstOfMonth)
        else { return nil }
        comps.day = min(day, range.count)
        guard let base = calendar.date(from: comps) else { return nil }
        // Salaries reach the bank on a working day, so by default we nudge
        // *income* off Shabbat and Israeli holidays onto the next business
        // day (e.g. a 1st that lands on Saturday, or on Yom Kippur, shows on
        // the next open day). Expenses are left untouched, and the shift can
        // be turned off globally (see Settings).
        if kind == .income && shiftIncomeToBusinessDay {
            return Self.businessDay(onOrAfter: base, calendar: calendar)
        }
        return base
    }

    /// Returns `date` unchanged unless it falls on a non-business day, in
    /// which case it advances to the next business day. Israel's work week
    /// is Sunday–Friday, so Saturday (weekday 7) is skipped, as are the
    /// Israeli rest-day holidays (see `IsraeliHolidays`). Walks forward up
    /// to two weeks to clear back-to-back closures (e.g. a holiday abutting
    /// Shabbat).
    static func businessDay(onOrAfter date: Date, calendar: Calendar = .current) -> Date {
        var result = date
        var safety = 0
        while isNonBusinessDay(result, calendar: calendar), safety < 14 {
            guard let next = calendar.date(byAdding: .day, value: 1, to: result) else { break }
            result = next
            safety += 1
        }
        return result
    }

    private static func isNonBusinessDay(_ date: Date, calendar: Calendar) -> Bool {
        calendar.component(.weekday, from: date) == 7 || IsraeliHolidays.isBankHoliday(date)
    }

    /// How the line reads as a one-line title: the source name for income;
    /// the category (plus the optional note) for an expense. Shared by the
    /// calendar rows and the reminder toast so a line has one name.
    var displayTitle: String {
        switch kind {
        case .income:
            return name.isEmpty ? "הכנסה" : name
        case .expense:
            let categoryName = category?.name ?? "ללא קטגוריה"
            let note = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return note.isEmpty ? categoryName : "\(categoryName) — \(note)"
        }
    }

    /// Short Hebrew description of the cadence, for budget rows and the
    /// calendar (e.g. "כל שבועיים", "כל חודש ב-10", "מדי שנה בפברואר",
    /// "22 באוגוסט 2026"). Delegates to `BudgetSchedule` so the model and the
    /// editor drafts never describe the same schedule two different ways.
    var scheduleDescription: String {
        BudgetSchedule(from: self).hebrewDescription()
    }

    /// The exact date of a one-time line, reconstructed from its stored
    /// day/month/year components. `nil` for recurring lines.
    var oneTimeDate: Date? {
        guard scheduleKind == .oneTime,
              let year = scheduleYear, let month = scheduleMonth, let day = scheduleDay
        else { return nil }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        return Calendar.current.date(from: comps)
    }

    /// First day of the start-bound month, reconstructed from the stored
    /// month + year. `nil` when the line has no start bound.
    var scheduleStartDate: Date? {
        guard let month = scheduleStartMonth, let year = scheduleStartYear else { return nil }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        return Calendar.current.date(from: comps)
    }

    /// First day of the end-bound month, reconstructed from the stored
    /// month + year. `nil` when the line has no end bound.
    var scheduleEndDate: Date? {
        guard let month = scheduleEndMonth, let year = scheduleEndYear else { return nil }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        return Calendar.current.date(from: comps)
    }
}

// MARK: - BudgetSchedule (UI-side value type)

/// A plain, `Hashable` representation of a budget line's schedule, used by
/// the onboarding/editor drafts and the schedule editor UI. Bridges to and
/// from the flat fields persisted on `BudgetItem`.
///
/// Keeping the UI in value-type land (rather than binding straight to a
/// SwiftData `@Model`) matches the rest of the budget flow, where drafts
/// stay in memory until the user confirms a save.
/// `Codable` so the onboarding wizard can save a half-finished budget line
/// (`OnboardingProgress`) and restore it on the next launch.
struct BudgetSchedule: Hashable, Codable {
    /// A one-time line is a single dated event; everything else recurs on
    /// `unit` + `count`.
    var isOneTime: Bool = false
    /// Recurrence interval: "every `count` `unit`s". Defaults to every month.
    var count: Int = 1
    var unit: RecurrenceUnit = .month
    /// Day-of-month a landing cadence is pinned to (1...31), when `usesSpecificDay`.
    var dayOfMonth: Int = 1
    /// Whether a landing line is pinned to `dayOfMonth`. When false the line
    /// still counts toward the month, just without a calendar day. Averaged
    /// cadences (days/weeks) never pin a day.
    var usesSpecificDay: Bool = false
    /// Month-of-year (1...12) a landing cadence occurs / anchors in (every N
    /// months with N>1, or any yearly cadence).
    var month: Int = Calendar.current.component(.month, from: .now)
    /// Year used as the phase anchor for landing cadences whose period
    /// doesn't divide evenly into a year (every 5 months, every 2 years…).
    var anchorYear: Int = Calendar.current.component(.year, from: .now)
    /// Exact date for the one-time cadence.
    var oneTimeDate: Date = .now
    /// Whether a recurring line only begins at `startDate` (month-granular).
    /// Never applies to one-time lines.
    var hasStartDate: Bool = false
    /// First month the recurring line runs (its month + year are used).
    var startDate: Date = BudgetSchedule.defaultStartDate
    /// Whether a recurring line stops at `endDate` (month-granular). Never
    /// applies to one-time lines.
    var hasEndDate: Bool = false
    /// Last month the recurring line runs (its month + year are used).
    var endDate: Date = BudgetSchedule.defaultEndDate

    /// Build the UI schedule from a persisted item.
    init(from item: BudgetItem) {
        isOneTime = item.isOneTime
        unit = item.recurrenceUnit
        count = item.recurrenceCountValue
        usesSpecificDay = item.scheduleDay != nil
        dayOfMonth = item.scheduleDay ?? 1
        month = item.scheduleMonth ?? Calendar.current.component(.month, from: .now)
        anchorYear = item.scheduleYear ?? Calendar.current.component(.year, from: .now)
        oneTimeDate = item.oneTimeDate ?? .now
        hasStartDate = item.scheduleStartMonth != nil
        startDate = item.scheduleStartDate ?? Self.defaultStartDate
        hasEndDate = item.scheduleEndMonth != nil
        endDate = item.scheduleEndDate ?? Self.defaultEndDate
    }

    init(
        isOneTime: Bool = false,
        count: Int = 1,
        unit: RecurrenceUnit = .month,
        dayOfMonth: Int = 1,
        usesSpecificDay: Bool = false,
        month: Int = Calendar.current.component(.month, from: .now),
        anchorYear: Int = Calendar.current.component(.year, from: .now),
        oneTimeDate: Date = .now,
        hasStartDate: Bool = false,
        startDate: Date = BudgetSchedule.defaultStartDate,
        hasEndDate: Bool = false,
        endDate: Date = BudgetSchedule.defaultEndDate
    ) {
        self.isOneTime = isOneTime
        self.count = count
        self.unit = unit
        self.dayOfMonth = dayOfMonth
        self.usesSpecificDay = usesSpecificDay
        self.month = month
        self.anchorYear = anchorYear
        self.oneTimeDate = oneTimeDate
        self.hasStartDate = hasStartDate
        self.startDate = startDate
        self.hasEndDate = hasEndDate
        self.endDate = endDate
    }

    /// Default start shown when the user first flips on "starts on": next
    /// month, the usual reason to set one.
    static var defaultStartDate: Date {
        Calendar.current.date(byAdding: .month, value: 1, to: .now) ?? .now
    }

    /// The start comes after the end, so the line would never apply. The
    /// editors refuse to save it (`BudgetScheduleSection` explains why).
    var hasInvalidRange: Bool {
        guard !isOneTime, hasStartDate, hasEndDate else { return false }
        let calendar = Calendar.current
        let start = calendar.dateComponents([.year, .month], from: startDate)
        let end = calendar.dateComponents([.year, .month], from: endDate)
        return (start.year ?? 0, start.month ?? 0) > (end.year ?? 0, end.month ?? 0)
    }

    /// Default end shown when the user first flips on "ends on" — a year
    /// out, so the picker opens somewhere sensible.
    static var defaultEndDate: Date {
        Calendar.current.date(byAdding: .year, value: 1, to: .now) ?? .now
    }

    /// True for anything other than a plain "every month, no specific day"
    /// line — i.e. worth surfacing in a compact row.
    var isNoteworthy: Bool {
        isOneTime || unit != .month || count != 1 || usesSpecificDay
    }

    /// Whether this cadence pins to a calendar month/day — i.e. lands its
    /// full amount on set months (every N>1 months, or yearly).
    private var landsOnAnchorMonth: Bool {
        !isOneTime && (unit == .year || (unit == .month && count > 1))
    }

    /// Write this schedule back onto a persisted item, setting only the
    /// fields relevant to the chosen cadence and clearing the rest so a row
    /// can never carry stale components from a previous cadence.
    func apply(to item: BudgetItem) {
        if isOneTime {
            // `scheduleKind` still flags one-time vs. recurring for all rows.
            item.scheduleKind = .oneTime
            let comps = Calendar.current.dateComponents([.year, .month, .day], from: oneTimeDate)
            item.scheduleYear = comps.year
            item.scheduleMonth = comps.month
            item.scheduleDay = comps.day
        } else {
            // Keep the legacy kind sensible (yearly stays yearly) even though
            // the live cadence now reads from the recurrence fields.
            item.scheduleKind = unit == .year ? .recurringYearly : .recurringMonthly
            item.recurrenceUnit = unit
            item.recurrenceCountValue = count
            // Averaged cadences (days/weeks) are spread across the month, so
            // they never pin a calendar day — guard against a stale toggle
            // left on from a previous landing cadence.
            item.scheduleDay = (!unit.isAveraged && usesSpecificDay) ? clampedDay : nil
            // Only landing cadences need a month/year anchor; averaged and
            // plain-monthly lines clear it.
            item.scheduleMonth = landsOnAnchorMonth ? month : nil
            item.scheduleYear = landsOnAnchorMonth ? anchorYear : nil
        }
        // Start and end bounds are only meaningful for recurring lines.
        if !isOneTime, hasStartDate {
            let comps = Calendar.current.dateComponents([.month, .year], from: startDate)
            item.scheduleStartMonth = comps.month
            item.scheduleStartYear = comps.year
        } else {
            item.scheduleStartMonth = nil
            item.scheduleStartYear = nil
        }
        if !isOneTime, hasEndDate {
            let comps = Calendar.current.dateComponents([.month, .year], from: endDate)
            item.scheduleEndMonth = comps.month
            item.scheduleEndYear = comps.year
        } else {
            item.scheduleEndMonth = nil
            item.scheduleEndYear = nil
        }
    }

    private var clampedDay: Int { min(max(dayOfMonth, 1), 31) }

    /// "כל יום / כל שבועיים / כל 3 חודשים / כל שנה …" — the recurrence interval
    /// in Hebrew, handling the singular and dual forms. Shared by the cadence
    /// stepper and the full schedule description.
    static func everyPhrase(count: Int, unit: RecurrenceUnit) -> String {
        let n = max(count, 1)
        switch unit {
        case .day:   return n == 1 ? "כל יום"  : n == 2 ? "כל יומיים"  : "כל \(n) ימים"
        case .week:  return n == 1 ? "כל שבוע" : n == 2 ? "כל שבועיים" : "כל \(n) שבועות"
        case .month: return n == 1 ? "כל חודש" : n == 2 ? "כל חודשיים" : "כל \(n) חודשים"
        case .year:  return n == 1 ? "כל שנה"  : n == 2 ? "כל שנתיים"  : "כל \(n) שנים"
        }
    }

    /// Canonical short Hebrew description of the cadence, reused by the model
    /// (`BudgetItem.scheduleDescription`) and by the onboarding/editor draft
    /// rows, so a schedule is never described two different ways.
    func hebrewDescription() -> String {
        if isOneTime {
            // One-off lines are inherently bounded, so no "until" suffix.
            return oneTimeDate.formatted(
                .dateTime.locale(Locale(identifier: "he_IL")).day().month(.wide).year()
            )
        }

        let phrase = Self.everyPhrase(count: count, unit: unit)
        let base: String
        switch unit {
        case .day, .week:
            base = phrase
        case .month:
            if count == 1 {
                base = usesSpecificDay ? "כל חודש ב-\(clampedDay)" : "כל חודש"
            } else {
                base = usesSpecificDay ? "\(phrase), ב-\(clampedDay) בחודש" : phrase
            }
        case .year:
            let monthName = Self.hebrewMonthName(month)
            if count == 1 {
                base = usesSpecificDay ? "מדי שנה, ה-\(clampedDay) ב\(monthName)" : "מדי שנה ב\(monthName)"
            } else {
                base = usesSpecificDay ? "\(phrase), ה-\(clampedDay) ב\(monthName)" : "\(phrase) ב\(monthName)"
            }
        }

        var parts = [base]
        if hasStartDate {
            // "החל ממרץ 2027": the preposition מ attaches to the month name.
            parts.append("החל מ\(Self.monthAndYear(startDate))")
        }
        if hasEndDate {
            parts.append("עד \(Self.monthAndYear(endDate))")
        }
        return parts.joined(separator: " · ")
    }

    /// "מרץ 2027", for the bounds.
    private static func monthAndYear(_ date: Date) -> String {
        let comps = Calendar.current.dateComponents([.month, .year], from: date)
        return "\(hebrewMonthName(comps.month ?? 1)) \(String(comps.year ?? 0))"
    }

    static func hebrewMonthName(_ month: Int) -> String {
        var comps = DateComponents()
        comps.year = 2000
        comps.month = month
        comps.day = 1
        let date = Calendar.current.date(from: comps) ?? .now
        return date.formatted(.dateTime.locale(Locale(identifier: "he_IL")).month(.wide))
    }
}

// MARK: - BudgetSchedule decoding

/// Written by hand so a field added later decodes from a snapshot saved
/// before it. Synthesized decoding throws on any missing key, and the
/// onboarding wizard's saved draft (`OnboardingProgress`) holds schedules
/// from older builds: one missing `hasStartDate` would discard the whole
/// half-finished setup. Every field falls back to the default a new schedule
/// starts with.
extension BudgetSchedule {
    enum CodingKeys: String, CodingKey {
        case isOneTime, count, unit, dayOfMonth, usesSpecificDay, month, anchorYear
        case oneTimeDate, hasStartDate, startDate, hasEndDate, endDate
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = BudgetSchedule()
        self.init(
            isOneTime: try container.decodeIfPresent(Bool.self, forKey: .isOneTime) ?? defaults.isOneTime,
            count: try container.decodeIfPresent(Int.self, forKey: .count) ?? defaults.count,
            unit: try container.decodeIfPresent(RecurrenceUnit.self, forKey: .unit) ?? defaults.unit,
            dayOfMonth: try container.decodeIfPresent(Int.self, forKey: .dayOfMonth) ?? defaults.dayOfMonth,
            usesSpecificDay: try container.decodeIfPresent(Bool.self, forKey: .usesSpecificDay) ?? defaults.usesSpecificDay,
            month: try container.decodeIfPresent(Int.self, forKey: .month) ?? defaults.month,
            anchorYear: try container.decodeIfPresent(Int.self, forKey: .anchorYear) ?? defaults.anchorYear,
            oneTimeDate: try container.decodeIfPresent(Date.self, forKey: .oneTimeDate) ?? defaults.oneTimeDate,
            hasStartDate: try container.decodeIfPresent(Bool.self, forKey: .hasStartDate) ?? defaults.hasStartDate,
            startDate: try container.decodeIfPresent(Date.self, forKey: .startDate) ?? defaults.startDate,
            hasEndDate: try container.decodeIfPresent(Bool.self, forKey: .hasEndDate) ?? defaults.hasEndDate,
            endDate: try container.decodeIfPresent(Date.self, forKey: .endDate) ?? defaults.endDate
        )
    }
}

// MARK: - CategoryBudgetStatus (one category's month, planned vs actual)

/// How one category is doing against its budget in one month — "₪620 of the
/// ₪1,000 planned for כלכלת בית in September". A transaction's expanded card
/// shows it for that transaction's category and month.
///
/// Counted by the dashboard card's rules (`BudgetVsActual`), only for a single
/// category rather than a whole bucket: every budget line of the category adds
/// its `plannedAmount(inMonth:year:)`; every real transaction of the category
/// dated in the month adds its amount, transfers and manual balance edits left
/// out; both sides are converted into the preferred currency, and whatever has
/// no rate is skipped and flagged rather than counted at face value.
///
/// Lives beside `BudgetItem` so the test target, which compiles this file,
/// can pin the rules down.
struct CategoryBudgetStatus: Equatable {
    let kind: TransactionKind
    let planned: Decimal
    let actual: Decimal
    let currencyCode: String
    /// The first day of the month the figures cover.
    let month: Date
    /// Something in the month couldn't be converted, so the figures undercount.
    let fxUnavailable: Bool

    /// Actual as a share of planned — can pass 1.
    var fraction: Double {
        planned > 0 ? NSDecimalNumber(decimal: actual / planned).doubleValue : 0
    }

    /// Spending past the plan. Income beyond it is good news, not an overrun.
    var isOver: Bool { kind == .expense && actual > planned }

    var overAmount: Decimal { max(actual - planned, 0) }

    /// Months are Gregorian, as `BudgetItem`'s month/year numbers are — the
    /// same reason `BudgetReminderService` pins its calendar.
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }()

    /// The status for `category` in the month containing `date`, or `nil` when
    /// no budget line plans anything for that category that month — the card
    /// then says nothing rather than showing a bar against zero.
    ///
    /// - Parameter transactions: the ledger **newest first**, as the list's
    ///   query delivers it. The scan skips everything after the month and
    ///   stops at the first row before it, so opening a recent transaction
    ///   reads a month's worth of rows, not the whole history — this runs on
    ///   the frame the card starts opening.
    static func make(
        category: Category,
        containing date: Date,
        budgetItems: [BudgetItem],
        transactions: [Transaction],
        preferredCurrency: String,
        fxSnapshot: FXRateSnapshot?,
        calendar: Calendar = CategoryBudgetStatus.calendar
    ) -> CategoryBudgetStatus? {
        guard let window = calendar.dateInterval(of: .month, for: date) else { return nil }
        let components = calendar.dateComponents([.month, .year], from: date)
        guard let month = components.month, let year = components.year else { return nil }
        let kind = category.kind
        let categoryID = category.persistentModelID

        var fxMissing = false
        func convert(_ amount: Decimal, _ code: String) -> Decimal? {
            if code == preferredCurrency { return amount }
            guard let fxSnapshot,
                  let value = CurrencyConverter.convert(amount, from: code, to: preferredCurrency, using: fxSnapshot)
            else {
                fxMissing = true
                return nil
            }
            return value
        }

        var planned = Decimal(0)
        for item in budgetItems where item.kind == kind && item.category?.persistentModelID == categoryID {
            let amount = item.plannedAmount(inMonth: month, year: year)
            guard amount != 0, let converted = convert(amount, item.currencyCode) else { continue }
            planned += converted
        }
        guard planned > 0 else { return nil }

        var actual = Decimal(0)
        for tx in transactions {
            let day = tx.date
            if day >= window.end { continue }
            if day < window.start { break }
            guard tx.category?.persistentModelID == categoryID,
                  tx.kind == kind, !tx.isTransfer, !tx.isManualBalanceEdit,
                  let converted = convert(tx.amount, tx.currencyCode)
            else { continue }
            actual += converted
        }

        return CategoryBudgetStatus(
            kind: kind,
            planned: planned,
            actual: actual,
            currencyCode: preferredCurrency,
            month: window.start,
            fxUnavailable: fxMissing
        )
    }
}
