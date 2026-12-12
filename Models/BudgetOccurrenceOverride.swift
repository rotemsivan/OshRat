import Foundation
import SwiftData

/// One month where a recurring budget line differs from its usual self:
/// "rent is ₪4,300 in March", "no gym in August", "the bill lands on the 15th
/// this month". The line itself keeps its usual amount and schedule; every
/// month-aware read (`BudgetItem.appliesTo`, `plannedAmount(inMonth:year:)`,
/// `occurrenceAmount`, `occurrenceDate`) consults the month's override first.
///
/// Why a separate row rather than fields on the line: a line can differ in
/// any number of months, and each difference has to follow the line (deleted
/// with it — cascade) without touching any other month.
///
/// Months are Gregorian, like the line's own month numbers. Ignored on
/// one-time lines, which are edited directly. For an averaged cadence (every
/// N days or weeks) `amount` is the month's total, since such a line has no
/// single occurrence to change.
///
/// CloudKit-compatible: every property defaulted or optional, the
/// relationship optional with an inverse, no unique constraint. Two devices
/// writing the same month offline leave two rows; `BudgetItem.override(month:year:)`
/// reads the newest, and `SyncDeduplicator` deletes the rest.
@Model
final class BudgetOccurrenceOverride {
    var year: Int = 0
    var month: Int = 0
    /// The month's amount in the line's currency; `nil` keeps the usual one
    /// (an override that only skips or moves the day).
    var amount: Decimal?
    /// The line doesn't happen this month: nothing planned, no reminder.
    var isSkipped: Bool = false
    /// Day of month (1...31) this month only; `nil` keeps the line's day.
    var day: Int?
    /// When this override was last written — which twin wins after sync.
    var updatedAt: Date = Date.now

    var item: BudgetItem?

    init(year: Int, month: Int, amount: Decimal? = nil, isSkipped: Bool = false, day: Int? = nil, updatedAt: Date = .now) {
        self.year = year
        self.month = month
        self.amount = amount
        self.isSkipped = isSkipped
        self.day = day
        self.updatedAt = updatedAt
    }

    /// Whether the override still changes anything. One that neither skips,
    /// re-prices nor moves the month is deleted rather than kept.
    var changesAnything: Bool {
        isSkipped || amount != nil || day != nil
    }
}

// MARK: - Writing

extension BudgetItem {
    /// Skips one month of a recurring line, or brings it back. Wrap the call
    /// in `BudgetCommitmentService.change`, like every budget edit: a skip in
    /// the current month then tightens that month's committed plan, and a skip
    /// in a future month is written down when that month begins.
    func setSkipped(_ skipped: Bool, month: Int, year: Int, in context: ModelContext, now: Date = .now) {
        updateOverride(month: month, year: year, in: context, now: now) { $0.isSkipped = skipped }
    }

    /// Sets one month's amount, or clears it with `nil`. An amount equal to
    /// the line's usual one clears it too, so "changed for this month" never
    /// shows on a month that isn't. Same commitment rule as `setSkipped`: a
    /// raise in the current month doesn't loosen it, a cut tightens it.
    func setAmountOverride(_ amount: Decimal?, month: Int, year: Int, in context: ModelContext, now: Date = .now) {
        let effective = amount == usualMonthAmount ? nil : amount
        updateOverride(month: month, year: year, in: context, now: now) { $0.amount = effective }
    }

    /// Moves one month's occurrence to another day of the month, or back with
    /// `nil`. The line's own day clears it too. Only meaningful for a line
    /// pinned to a day; an averaged line has none to move.
    func setDayOverride(_ day: Int?, month: Int, year: Int, in context: ModelContext, now: Date = .now) {
        let effective = day.map { min(max($0, 1), 31) }
        let stored = effective == scheduleDay ? nil : effective
        updateOverride(month: month, year: year, in: context, now: now) { $0.day = stored }
    }

    /// Finds or creates the month's override, applies `change`, and deletes
    /// the override again if it no longer changes anything. Stamps the line
    /// as edited: an override is a budget change, and the achievements'
    /// capture rule (`BudgetCommitmentService.captureMissing`) and the old rule
    /// for months without a commitment both key on `lastEditedAt`.
    private func updateOverride(
        month: Int,
        year: Int,
        in context: ModelContext,
        now: Date,
        _ change: (BudgetOccurrenceOverride) -> Void
    ) {
        guard !isOneTime else { return }
        let existing = override(month: month, year: year)
        let row = existing ?? BudgetOccurrenceOverride(year: year, month: month, updatedAt: now)
        let before = (row.isSkipped, row.amount, row.day)
        change(row)
        // Nothing changed (un-skipping a month that wasn't skipped): no row,
        // no stamp, so merely tapping can't cost the month's achievement.
        guard (row.isSkipped, row.amount, row.day) != before else { return }
        if existing == nil {
            context.insert(row)
            row.item = self
        }
        row.updatedAt = now
        lastEditedAt = now
        if !row.changesAnything {
            // A hard delete: callers draw rows from value snapshots, never
            // from the override itself (the hard-delete trap in CLAUDE.md).
            row.item = nil
            context.delete(row)
        }
    }
}
