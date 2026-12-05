import SwiftUI
import WidgetKit

/// The small square: the rat beside the month's percentage on top, the bar
/// and today's reminder in the middle, and the three buttons as icons along
/// the bottom.
///
/// There's no room for the mood line. VoiceOver reads it from the rat
/// instead.
struct SmallRatWidgetView: View {
    let entry: RatWidgetEntry

    var body: some View {
        if entry.hasProfile {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    RatFace(mood: entry.mood, diameter: 46)
                        .accessibilityValue(Text(entry.moodLine ?? ""))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(WidgetCopy.percentHeadline(entry.budget))
                            .font(.title2.weight(.bold))
                            .foregroundStyle(titleColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text(WidgetCopy.statusPhrase(entry.budget))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                    }
                }
                Spacer(minLength: 4)
                if entry.budget.usedFraction != nil {
                    BudgetMeter(budget: entry.budget, height: 7)
                }
                if let line = todayLine {
                    Text(line)
                        .font(.caption2.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.top, 4)
                }
                Spacer(minLength: 4)
                WidgetActionRow(style: .icon, height: 32)
            }
        } else {
            WidgetNotSetUpView(entry: entry, ratDiameter: 56)
        }
    }

    /// Today's reminder, else a stale note. Nothing otherwise: the corner
    /// is small and the bar says the rest.
    private var todayLine: String? {
        if entry.isStale { return WidgetCopy.stale }
        return WidgetCopy.reminders(entry.reminders)
    }

    private var titleColor: Color {
        switch entry.budget.status {
        case .onTrack, .noPlan: return .primary
        default: return WidgetPalette.color(for: entry.budget.status)
        }
    }
}

#Preview("Small", as: .systemSmall) {
    RatWidget()
} timeline: {
    RatWidgetEntry.sample
    RatWidgetEntry.nearLimit
    RatWidgetEntry.over
    RatWidgetEntry.noPlan
    RatWidgetEntry.notSetUp
}
