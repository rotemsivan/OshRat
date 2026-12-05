import SwiftUI
import WidgetKit

/// The wide card. The rat and what he's saying are on the right (leading,
/// under RTL), as on the dashboard's greeting. The month's budget and today
/// are on the left, with the three buttons labelled underneath.
struct MediumRatWidgetView: View {
    let entry: RatWidgetEntry

    var body: some View {
        if entry.hasProfile {
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 6) {
                    RatFace(mood: entry.mood, diameter: 64)
                    Text(speech)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .minimumScaleFactor(0.8)
                }
                .frame(width: 96)

                VStack(alignment: .leading, spacing: 5) {
                    Text(WidgetCopy.budgetTitle(entry.budget))
                        .font(.headline)
                        .foregroundStyle(titleColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if entry.budget.usedFraction != nil {
                        BudgetMeter(budget: entry.budget, height: 7)
                    }
                    Text(WidgetCopy.budgetDetail(entry.budget))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    todayLine
                    Spacer(minLength: 4)
                    WidgetActionRow(style: .labeled, height: 30)
                }
            }
        } else {
            WidgetNotSetUpView(entry: entry, ratDiameter: 64)
        }
    }

    /// What the rat says. When he's calm and has nothing to say, the streak
    /// fills the space.
    private var speech: String {
        if entry.isStale { return WidgetCopy.stale }
        return entry.moodLine ?? WidgetCopy.streak(entry.streak)
    }

    /// Today's reminders, which open the calendar where they're marked. With
    /// none, how the day's logging stands.
    @ViewBuilder
    private var todayLine: some View {
        if let reminders = WidgetCopy.reminders(entry.reminders), let url = DeepLink.url(for: .calendar) {
            Link(destination: url) {
                Label(reminders, systemImage: "bell.fill")
                    .font(.caption.weight(.medium))
                    // `Color.primary`, not `.primary`: inside a `Link` the
                    // hierarchical style resolves to the link's tint.
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .accessibilityHint(Text("פתיחת יומן התקציב"))
        } else if let logging = WidgetCopy.logging(entry) {
            Label(logging, systemImage: entry.showsNotLoggedYet ? "pencil.line" : "checkmark.circle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(entry.showsNotLoggedYet ? AnyShapeStyle(.primary) : AnyShapeStyle(WidgetPalette.income))
                .lineLimit(1)
        }
    }

    private var titleColor: Color {
        switch entry.budget.status {
        case .onTrack, .noPlan: return .primary
        default: return WidgetPalette.color(for: entry.budget.status)
        }
    }
}

#Preview("Medium", as: .systemMedium) {
    RatWidget()
} timeline: {
    RatWidgetEntry.sample
    RatWidgetEntry.nearLimit
    RatWidgetEntry.over
    RatWidgetEntry.noPlan
    RatWidgetEntry.notSetUp
}
