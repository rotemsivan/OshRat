import Foundation
import SwiftData

/// Gathers the facts the rat's mood is judged from (`MascotMoodFacts`) out
/// of the ledger, the budget and the progress row. The rules themselves are
/// `MascotMood.reading`'s.
///
/// It's here rather than in `HomeView` because two things need the same
/// reading: the dashboard (its greeting and the profile picture) and the
/// widget digest (`WidgetSnapshotService`). Built in two places, the widget's
/// rat and the app's would sooner or later disagree.
@MainActor
enum MascotMoodService {
    /// The data a reading needs, as the caller already holds it.
    struct Inputs {
        /// Live rows, **newest first**: the luxury walk stops at the first row
        /// before its window.
        var transactions: [Transaction]
        var budgetItems: [BudgetItem]
        var progress: UserProgress?
        var fxSnapshot: FXRateSnapshot?
        var preferredCurrency: String
    }

    /// The facts at `now`.
    ///
    /// `asFreshDay` reads `now`'s day as one with nothing happened yet:
    /// nothing logged, no quiet mark and no celebration. The widget uses it to
    /// work out tomorrow's moods tonight. A day that hasn't started can't have
    /// had any of those yet, though the stored progress row (which describes
    /// today) would say otherwise.
    static func facts(
        at now: Date,
        _ inputs: Inputs,
        asFreshDay: Bool = false,
        calendar: Calendar = .current
    ) -> MascotMoodFacts {
        let startOfToday = calendar.startOfDay(for: now)
        let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? now
        let lookback = (LuxuryTrend.Rules.baselineWeeks + 1) * 7
        let earliest = calendar.date(byAdding: .day, value: -lookback, to: startOfToday) ?? startOfToday
        let preferred = inputs.preferredCurrency

        // Luxury spending over the trend's window and the usual before it, in
        // the preferred currency (a row with no rate is left out). Newest
        // first: skip anything dated after today, stop at the first row
        // before the lookback.
        var luxurySpends: [(date: Date, amount: Decimal)] = []
        for transaction in inputs.transactions {
            if transaction.date >= startOfTomorrow { continue }
            if transaction.date < earliest { break }
            guard transaction.kind == .expense, !transaction.isTransfer, !transaction.isManualBalanceEdit,
                  transaction.category?.nature == .want else { continue }
            let amount = transaction.currencyCode == preferred
                ? transaction.amount
                : inputs.fxSnapshot.flatMap {
                    CurrencyConverter.convert(transaction.amount, from: transaction.currencyCode, to: preferred, using: $0)
                }
            if let amount { luxurySpends.append((transaction.date, amount)) }
        }

        let thisMonth = report(for: AnalyticsPeriod.current(now), inputs)
        let luxury = LuxuryTrend.make(
            spends: luxurySpends,
            historyStart: inputs.transactions.last?.date,
            plannedMonthlyWants: thisMonth.wants.planned,
            now: now,
            calendar: calendar
        )

        // How last month closed. It's only worth a second pass when there's a plan.
        var lastMonthKept: Bool?
        if thisMonth.hasAnyBudget {
            let lastMonth = report(for: AnalyticsPeriod.current(now).previous(calendar), inputs)
            if lastMonth.totalPlannedExpense > 0 { lastMonthKept = !lastMonth.hasOverrun }
        }

        let progress = inputs.progress
        return MascotMoodFacts(
            now: now,
            isReminderDay: DailyReminder.isReminderDay(now),
            hasActivityToday: !asFreshDay && (progress.map { ProgressService.hasActivity(on: now, progress: $0) } ?? false),
            isQuietToday: !asFreshDay && (progress.map { ProgressService.isQuietDay(now, progress: $0) } ?? false),
            missedWorkingDays: MascotMood.missedWorkingDays(
                before: now,
                lastActivity: progress?.lastActivityDate,
                quietDays: Set(progress?.quietDays ?? []),
                calendar: calendar
            ),
            luxury: luxury,
            isOverBudget: thisMonth.hasOverrun,
            lastMonthKeptBudget: lastMonthKept,
            celebratedToday: !asFreshDay
                && (progress?.lastCelebrationAt.map { calendar.isDate($0, inSameDayAs: now) } ?? false)
        )
    }

    private static func report(for period: AnalyticsPeriod, _ inputs: Inputs) -> BudgetVsActual {
        BudgetVsActual(
            budgetItems: inputs.budgetItems,
            transactions: inputs.transactions,
            preferredCurrency: inputs.preferredCurrency,
            fxSnapshot: inputs.fxSnapshot,
            scope: period.scope,
            now: period.anchor
        )
    }
}
