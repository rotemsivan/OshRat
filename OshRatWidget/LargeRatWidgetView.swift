import SwiftUI
import WidgetKit

/// The large card and the two extra-large ones. All three hold the same
/// blocks (`WidgetInsightViews.swift`):
/// - the rat with what he's saying, the streak, and the level with its bar;
/// - the month's budget: the whole-month bar, then each category against
///   its own plan, overruns first;
/// - the achievements: how many, the latest, the next;
/// - today: the budget lines due, or how the day's logging stands;
/// - the three buttons, labelled.
///
/// Only proportions, names and counts, as everywhere on the widget
/// (`WidgetSnapshot`).
struct LargeRatWidgetView: View {
    enum Layout {
        /// `systemLarge`: one column, three categories.
        case large
        /// iOS 27's `systemExtraLargePortrait`: one tall column, a bigger
        /// rat, every category the digest carries.
        case tall
        /// `systemExtraLarge` (iPad, landscape-shaped): the rat and the tiles
        /// on one side, the budget on the other. One column there would
        /// run out of height long before it used the width.
        case wide
    }

    let entry: RatWidgetEntry
    let layout: Layout

    var body: some View {
        if entry.hasProfile {
            switch layout {
            case .large: largeBody
            case .tall: tallBody
            case .wide: wideBody
            }
        } else {
            WidgetNotSetUpView(entry: entry, ratDiameter: layout == .large ? 88 : 120)
        }
    }

    // MARK: - Layouts

    private var largeBody: some View {
        // The space left over is shared out between the sections rather
        // than pooled above the buttons, where it read as a missing row.
        VStack(alignment: .leading, spacing: 0) {
            header(ratDiameter: 58)
            Spacer(minLength: 8)
            BudgetPanel(budget: entry.budget, categoryLimit: 3)
            Spacer(minLength: 8)
            tiles(showsNextHint: false)
            Spacer(minLength: 8)
            WidgetActionRow(style: .labeled, height: 36, spacing: 8)
        }
    }

    private var tallBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            header(ratDiameter: 88)
            Spacer(minLength: 12)
            BudgetPanel(budget: entry.budget, categoryLimit: WidgetCategoryBudget.limit, rowSpacing: 8)
            Spacer(minLength: 12)
            tiles(showsNextHint: true)
            Spacer(minLength: 12)
            WidgetActionRow(style: .labeled, height: 44, spacing: 8)
        }
    }

    private var wideBody: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                header(ratDiameter: 76)
                Spacer(minLength: 10)
                VStack(spacing: 8) {
                    AchievementTile(achievements: entry.achievements, showsNextHint: true)
                    TodayTile(entry: entry, reminderLimit: 4)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 10)
                WidgetActionRow(style: .labeled, height: 40, spacing: 8)
            }
            BudgetPanel(budget: entry.budget, categoryLimit: WidgetCategoryBudget.limit, rowSpacing: 8)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    // MARK: - Blocks

    private func header(ratDiameter: CGFloat) -> some View {
        HStack(spacing: 12) {
            RatFace(mood: entry.mood, diameter: ratDiameter)
            VStack(alignment: .leading, spacing: 5) {
                Text(speech)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                StreakLevelLine(entry: entry)
            }
        }
    }

    /// The achievements and today, side by side and the same height.
    private func tiles(showsNextHint: Bool) -> some View {
        HStack(spacing: 8) {
            AchievementTile(achievements: entry.achievements, showsNextHint: showsNextHint)
            TodayTile(entry: entry, reminderLimit: showsNextHint ? 4 : 2)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var speech: String {
        if entry.isStale { return WidgetCopy.stale }
        return entry.moodLine ?? String(localized: "הכול רגוע כאן")
    }
}

#Preview("Large", as: .systemLarge) {
    RatWidget()
} timeline: {
    RatWidgetEntry.sample
    RatWidgetEntry.nearLimit
    RatWidgetEntry.over
    RatWidgetEntry.noPlan
    RatWidgetEntry.notSetUp
}

#Preview("Extra large", as: .systemExtraLarge) {
    RatWidget()
} timeline: {
    RatWidgetEntry.sample
    RatWidgetEntry.over
    RatWidgetEntry.noPlan
}
