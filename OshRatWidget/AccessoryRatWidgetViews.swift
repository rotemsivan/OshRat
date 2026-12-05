import SwiftUI
import WidgetKit

// The three Lock Screen sizes. The Lock Screen is the most public place the
// widget appears: it shows a percentage and a count at most, never a
// category name. Each is a single tap target (`widgetURL`), and the tap
// starts an expense, the thing most often reached for in a hurry.

/// The round one: the rat inside a ring that fills with the month's budget.
struct CircularRatWidgetView: View {
    let entry: RatWidgetEntry

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            if entry.hasProfile, let used = entry.budget.usedFraction {
                Gauge(value: min(used, 1)) {
                    Text("תקציב")
                } currentValueLabel: {
                    RatFace(mood: entry.mood, diameter: 34, showsBackdrop: false)
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .accessibilityValue(Text(WidgetCopy.budgetTitle(entry.budget)))
            } else {
                RatFace(mood: entry.mood, diameter: 44, showsBackdrop: false)
            }
        }
        .widgetURL(DeepLink.url(for: .newTransaction(kind: .expense)))
    }
}

/// The wide one: the rat, the budget headline, and the bar or today's
/// reminder count.
struct RectangularRatWidgetView: View {
    let entry: RatWidgetEntry

    var body: some View {
        HStack(spacing: 8) {
            RatFace(mood: entry.mood, diameter: 42, showsBackdrop: false)
            VStack(alignment: .leading, spacing: 2) {
                if entry.hasProfile {
                    Text(headline)
                        .font(.headline)
                        .widgetAccentable()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(secondLine)
                        .font(.caption)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    // The app's own bar, not a linear `Gauge`: that one prints
                    // its label, and this one has the pace mark.
                    if entry.budget.usedFraction != nil {
                        BudgetMeter(budget: entry.budget, height: 5)
                    }
                } else {
                    Text(WidgetCopy.notSetUp)
                        .font(.caption)
                        .lineLimit(3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .widgetURL(entry.hasProfile ? DeepLink.url(for: .newTransaction(kind: .expense)) : nil)
    }

    /// "93% מהתקציב": the figure, which fits in any state, where the
    /// sentence headlines don't.
    private var headline: String {
        guard let percent = entry.budget.percent else { return WidgetCopy.budgetTitle(entry.budget) }
        return String(localized: "\(percent)% מהתקציב")
    }

    /// A count, never names: this is the Lock Screen. A problem with the
    /// budget comes before the day's logging.
    private var secondLine: String {
        if entry.isStale { return WidgetCopy.stale }
        switch entry.reminders.count {
        case 0:
            switch entry.budget.status {
            case .categoriesOver, .over, .nearLimit: return WidgetCopy.statusPhrase(entry.budget)
            default: return WidgetCopy.logging(entry) ?? WidgetCopy.budgetDetail(entry.budget)
            }
        case 1: return String(localized: "פריט אחד מתוכנן להיום")
        default: return String(localized: "\(entry.reminders.count) פריטים מתוכננים להיום")
        }
    }
}

/// The line above the clock: the one thing most worth knowing.
struct InlineRatWidgetView: View {
    let entry: RatWidgetEntry

    var body: some View {
        Label(text, systemImage: symbol)
            .widgetURL(entry.hasProfile ? DeepLink.url(for: .newTransaction(kind: .expense)) : nil)
    }

    /// Over budget first, then what's due, then the budget figure.
    private var text: String {
        guard entry.hasProfile else { return String(localized: "עכבר עו״ש") }
        switch entry.budget.status {
        case .over:
            return WidgetCopy.budgetTitle(entry.budget)
        default:
            if !entry.reminders.isEmpty {
                return entry.reminders.count == 1
                    ? String(localized: "פריט אחד להיום")
                    : String(localized: "\(entry.reminders.count) פריטים להיום")
            }
            return WidgetCopy.budgetTitle(entry.budget)
        }
    }

    private var symbol: String {
        if entry.budget.status == .over { return "exclamationmark.triangle.fill" }
        if !entry.reminders.isEmpty { return "bell.fill" }
        return "chart.bar.fill"
    }
}

#Preview("Circular", as: .accessoryCircular) {
    RatWidget()
} timeline: {
    RatWidgetEntry.sample
    RatWidgetEntry.over
    RatWidgetEntry.noPlan
}

#Preview("Rectangular", as: .accessoryRectangular) {
    RatWidget()
} timeline: {
    RatWidgetEntry.sample
    RatWidgetEntry.over
    RatWidgetEntry.notSetUp
}

#Preview("Inline", as: .accessoryInline) {
    RatWidget()
} timeline: {
    RatWidgetEntry.sample
    RatWidgetEntry.over
}
