import Foundation

/// Made-up states for the widget gallery, the placeholder and the previews.
/// Nothing here comes from any user's data.
nonisolated extension RatWidgetEntry {
    /// A good day: on track, two lines due, a streak going.
    static let sample = RatWidgetEntry(
        date: .now,
        snapshot: .sample(
            mood: "happy",
            line: "החודש שעבר נסגר בתוך התקציב, וממשיכים ככה",
            budget: WidgetBudget(usedFraction: 0.46, elapsedFraction: 0.52, overCategories: [], categories: [
                .sample("מזון", "cart.fill", "#4CAF50", 0.71),
                .sample("תחבורה", "car.fill", "#2196F3", 0.48),
                .sample("מסעדות", "fork.knife", "#FF9800", 0.35),
                .sample("בילויים", "theatermasks.fill", "#9C27B0", 0.22),
            ]),
            reminders: ["דיור", "תקשורת"],
            loggedToday: true
        ),
        isSample: true
    )

    static let nearLimit = RatWidgetEntry(
        date: .now,
        snapshot: .sample(
            mood: "worried",
            line: "היום עוד לא רשמנו כלום…",
            budget: WidgetBudget(usedFraction: 0.93, elapsedFraction: 0.7, overCategories: ["מסעדות"], categories: [
                .sample("מסעדות", "fork.knife", "#FF9800", 1.18),
                .sample("מזון", "cart.fill", "#4CAF50", 0.94),
                .sample("תחבורה", "car.fill", "#2196F3", 0.66),
            ]),
            reminders: ["חשמל"],
            loggedToday: false
        ),
        isSample: true
    )

    static let over = RatWidgetEntry(
        date: .now,
        snapshot: .sample(
            mood: "angry",
            line: "השבוע המותרות ממש בורחות לנו",
            budget: WidgetBudget(usedFraction: 1.12, elapsedFraction: 0.8, overCategories: ["מסעדות", "בילויים", "קניות", "ביגוד"], categories: [
                .sample("מסעדות", "fork.knife", "#FF9800", 1.64),
                .sample("בילויים", "theatermasks.fill", "#9C27B0", 1.31),
                .sample("קניות", "bag.fill", "#E91E63", 1.12),
                .sample("ביגוד", "tshirt.fill", "#795548", 1.05),
                .sample("מזון", "cart.fill", "#4CAF50", 0.88),
                .sample("תחבורה", "car.fill", "#2196F3", 0.61),
            ]),
            reminders: [],
            loggedToday: false
        ),
        isSample: true
    )

    static let noPlan = RatWidgetEntry(
        date: .now,
        snapshot: .sample(mood: "calm", line: nil, budget: .none, reminders: [], loggedToday: true),
        isSample: true
    )

    static let notSetUp = RatWidgetEntry(date: .now, snapshot: .notSetUp, isSample: true)
}

nonisolated private extension WidgetSnapshot {
    static func sample(
        mood: String,
        line: String?,
        budget: WidgetBudget,
        reminders: [String],
        loggedToday: Bool
    ) -> WidgetSnapshot {
        let start = Calendar.current.startOfDay(for: .now)
        return WidgetSnapshot(
            hasProfile: true,
            streak: 12,
            level: 7,
            moments: [WidgetMoment(
                start: start,
                mood: mood,
                moodLine: line,
                budget: budget,
                reminders: reminders,
                loggedToday: loggedToday,
                isWorkingDay: true
            )],
            validUntil: start.addingTimeInterval(2 * 86_400),
            levelFraction: 0.62,
            achievements: WidgetAchievements(
                unlocked: 9,
                total: 22,
                latest: WidgetAchievement(title: "שבוע מלא", symbolName: "flame.fill", tier: "silver", hint: ""),
                next: WidgetAchievement(title: "חודש בתקציב", symbolName: "checkmark.seal.fill", tier: "silver", hint: "חודש שלם בתוך התקציב")
            )
        )
    }
}

nonisolated private extension WidgetCategoryBudget {
    static func sample(_ name: String, _ symbol: String, _ hex: String, _ used: Double) -> WidgetCategoryBudget {
        WidgetCategoryBudget(name: name, symbolName: symbol, colorHex: hex, usedFraction: used)
    }
}
