import SwiftUI
import WidgetKit

// The pieces the large sizes add on top of the small ones: the month's
// categories, the achievements and today's state, each as a block that the
// layouts in `LargeRatWidgetView` arrange.

/// A thin progress bar. Grows from the leading edge (visual right under RTL),
/// a `Rectangle` clipped to a capsule like `BudgetMeter`, so it doesn't read
/// as a toggle.
struct ThinBar: View {
    let fraction: Double
    let color: Color
    var height: CGFloat = 5

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(.fill.tertiary)
                Rectangle()
                    .fill(color)
                    .frame(width: geometry.size.width * CGFloat(min(max(fraction, 0), 1)))
                    .widgetAccentable()
            }
            .clipShape(.capsule)
        }
        .frame(height: height)
    }
}

/// One row per budgeted category: its glyph in its own colour, the name, a
/// bar of how much of *its* plan is used, and the percentage. Overruns come
/// first (the digest's order), so the ones that matter are never cut off.
struct CategoryBudgetList: View {
    let budget: WidgetBudget
    let limit: Int
    var rowSpacing: CGFloat = 5

    var body: some View {
        let shown = Array(budget.categories.prefix(limit))
        VStack(alignment: .leading, spacing: rowSpacing) {
            ForEach(Array(shown.enumerated()), id: \.offset) { _, category in
                row(category)
            }
            if hiddenOverruns(shown: shown.count) > 0 {
                Text(String(localized: "ועוד \(hiddenOverruns(shown: shown.count)) בחריגה"))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(WidgetPalette.expense)
            }
        }
    }

    private func row(_ category: WidgetCategoryBudget) -> some View {
        HStack(spacing: 7) {
            Image(systemName: category.symbolName)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(WidgetPalette.category(category.colorHex))
                .frame(width: 20, height: 20)
                .background(WidgetPalette.category(category.colorHex).opacity(0.16), in: .circle)
            Text(category.name)
                .font(.caption)
                .lineLimit(1)
                .frame(width: 74, alignment: .leading)
            ThinBar(fraction: category.usedFraction, color: WidgetPalette.color(for: category.status))
            Text("\(category.percent)%")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(category.status == .onTrack ? AnyShapeStyle(.secondary) : AnyShapeStyle(WidgetPalette.color(for: category.status)))
                .frame(width: 36, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(category.name))
        .accessibilityValue(Text(category.usedFraction > 1
            ? String(localized: "חריגה, \(category.percent)% מהתכנון")
            : String(localized: "\(category.percent)% מהתכנון")))
    }

    /// Overruns the digest knows of that didn't make the list: past the
    /// row limit, or past the digest's own cap.
    private func hiddenOverruns(shown: Int) -> Int {
        let overShown = budget.categories.prefix(shown).filter { $0.usedFraction > 1 }.count
        return max(budget.overCategories.count - overShown, 0)
    }
}

/// The month's budget: headline, the whole-month bar with its pace mark, and
/// the categories under it.
struct BudgetPanel: View {
    let budget: WidgetBudget
    let categoryLimit: Int
    var rowSpacing: CGFloat = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text("התקציב החודש")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(WidgetCopy.budgetTitle(budget))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(titleColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            if budget.usedFraction != nil {
                BudgetMeter(budget: budget, height: 8)
            }
            if !budget.categories.isEmpty {
                CategoryBudgetList(budget: budget, limit: categoryLimit, rowSpacing: rowSpacing)
                    .padding(.top, 2)
            } else {
                Text(WidgetCopy.budgetDetail(budget))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.quaternary, in: .rect(cornerRadius: 14))
    }

    private var titleColor: Color {
        switch budget.status {
        case .onTrack, .noPlan: return .primary
        default: return WidgetPalette.color(for: budget.status)
        }
    }
}

/// The achievements in brief: the latest patch struck in its metal, how
/// many of the shelf are earned, and what's next. Before the first one, the
/// next patch stands in, ghosted, as on the profile shelf.
struct AchievementTile: View {
    let achievements: WidgetAchievements
    /// The roomy sizes also say how the next one is earned.
    var showsNextHint = false

    var body: some View {
        HStack(spacing: 9) {
            patch
            VStack(alignment: .leading, spacing: 3) {
                Text(String(localized: "\(achievements.unlocked) מתוך \(achievements.total) הישגים"))
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                ThinBar(fraction: achievements.fraction, color: metal, height: 4)
                if let caption {
                    Text(caption)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(showsNextHint ? 2 : 1)
                }
            }
        }
        .tilePanel()
        .accessibilityElement(children: .combine)
    }

    private var featured: WidgetAchievement? { achievements.latest ?? achievements.next }

    private var metal: Color {
        WidgetPalette.tier(achievements.latest?.tier ?? "bronze")
    }

    @ViewBuilder
    private var patch: some View {
        let isEarned = achievements.latest != nil
        ZStack {
            if isEarned {
                Circle().fill(metal.opacity(0.15))
                Circle().strokeBorder(metal, lineWidth: 1.5)
            } else {
                Circle().strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
            }
            Image(systemName: featured?.symbolName ?? "medal")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isEarned ? AnyShapeStyle(metal) : AnyShapeStyle(.secondary))
                .widgetAccentable()
        }
        .frame(width: 34, height: 34)
        .accessibilityHidden(true)
    }

    private var caption: String? {
        if showsNextHint, let next = achievements.next {
            return String(localized: "הבא: \(next.title) · \(next.hint)")
        }
        if let latest = achievements.latest { return String(localized: "אחרון: \(latest.title)") }
        if let next = achievements.next { return String(localized: "הבא: \(next.title)") }
        return nil
    }
}

/// Today: the budget lines due (opening the calendar, where they're marked),
/// or how the day's logging stands.
struct TodayTile: View {
    let entry: RatWidgetEntry
    var reminderLimit = 2

    var body: some View {
        if !entry.reminders.isEmpty, let url = DeepLink.url(for: .calendar) {
            Link(destination: url) {
                HStack(spacing: 9) {
                    icon("bell.fill", color: WidgetPalette.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("להיום בתקציב")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(WidgetPalette.accent)
                        Text(reminderText)
                            .font(.caption2)
                            // `Color.primary`: inside a `Link`, `.primary`
                            // resolves to the link's tint.
                            .foregroundStyle(Color.primary)
                            .lineLimit(2)
                    }
                }
                .tilePanel()
            }
            .accessibilityHint(Text("פתיחת יומן התקציב"))
        } else {
            HStack(spacing: 9) {
                if entry.showsNotLoggedYet {
                    icon("pencil.line", color: WidgetPalette.warning)
                } else {
                    icon("checkmark", color: WidgetPalette.income)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("היום")
                        .font(.caption.weight(.semibold))
                    Text(WidgetCopy.logging(entry) ?? String(localized: "אין פריטים מתוכננים להיום"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .tilePanel()
            .accessibilityElement(children: .combine)
        }
    }

    private var reminderText: String {
        let shown = entry.reminders.prefix(reminderLimit).joined(separator: ", ")
        let rest = entry.reminders.count - reminderLimit
        return rest > 0 ? String(localized: "\(shown) ועוד \(rest)") : shown
    }

    private func icon(_ name: String, color: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(color)
            .frame(width: 34, height: 34)
            .background(color.opacity(0.15), in: .circle)
            .widgetAccentable()
            .accessibilityHidden(true)
    }
}

/// The streak and the level, with a thin bar of the way to the next level.
struct StreakLevelLine: View {
    let entry: RatWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Label(WidgetCopy.streak(entry.streak), systemImage: "flame.fill")
                Label(String(localized: "רמה \(entry.level)"), systemImage: "star.fill")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .labelStyle(.titleAndIcon)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            ThinBar(fraction: entry.levelFraction, color: WidgetPalette.accent, height: 4)
                .frame(maxWidth: 150)
                .accessibilityLabel(Text("התקדמות לרמה הבאה"))
                .accessibilityValue(Text("\(Int((entry.levelFraction * 100).rounded()))%"))
        }
    }
}

private extension View {
    /// The shared look of the small blocks under the budget.
    func tilePanel() -> some View {
        padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(.fill.quaternary, in: .rect(cornerRadius: 14))
    }
}
