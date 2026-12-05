import Foundation

/// What the widget shows: a digest the app writes into the App Group
/// (`WidgetSnapshotStore`) and the widget extension reads. The extension has
/// no store of its own and never opens SwiftData, so this digest is all it knows.
///
/// **No money in here, by construction.** A widget sits on the Home Screen and
/// the Lock Screen, where anyone holding the phone can read it, so the digest
/// carries no field that could hold an amount, a balance, a merchant or a note.
/// It holds only these:
/// - how much of the month's expense plan is used, as a fraction;
/// - the names of the categories that went over;
/// - the category of each budget line due today;
/// - each budgeted category's use of its own plan, as a fraction, with the
///   category's glyph and colour;
/// - the streak, the level and how far into it;
/// - how many achievements are earned, the latest one and the next one
///   (catalogue titles, not the user's words);
/// - the rat's mood and its one-line reason.
/// Keep it that way, as `ShareCardContent` does.
///
/// **Moments, not a single state.** The widget runs while the app is closed,
/// and the rat's mood changes with the clock: worried from 17:00 on a day
/// with nothing logged, and different again tomorrow. So the app works the
/// mood out ahead of time for each hour it can change, through the end of
/// tomorrow (`moments`). The widget's timeline switches between them on time.
/// After `validUntil` the widget only knows it's out of date.
///
/// Compiled into the app, the widget extension and the test targets.
nonisolated struct WidgetSnapshot: Codable, Equatable, Sendable {
    /// False until onboarding is done: the widget then invites the user in.
    var hasProfile: Bool
    var streak: Int
    var level: Int
    /// Time-ordered. Each applies from its `start` until the next one starts.
    var moments: [WidgetMoment]
    /// When the moments run out. After it, the reminders and the mood line
    /// describe a day that has passed.
    var validUntil: Date
    /// The equipped wardrobe ids, sorted and joined. Only here so that a
    /// change of outfit counts as a change of snapshot and the rat images are
    /// redrawn (`WidgetSnapshotService`).
    var outfitKey: String = ""
    /// How far through the current level, 0…1 (`LevelProgress.fraction`).
    var levelFraction: Double = 0
    var achievements: WidgetAchievements = .none

    /// What the widget shows before the app has written anything, and for a
    /// user who hasn't finished onboarding.
    static let notSetUp = WidgetSnapshot(hasProfile: false, streak: 0, level: 1, moments: [], validUntil: .distantPast)

    /// The moment in force at `date`: the last one that has started, or the
    /// first if none has (a timeline entry built a hair early).
    func moment(at date: Date) -> WidgetMoment? {
        moments.last { $0.start <= date } ?? moments.first
    }

    func isStale(at date: Date) -> Bool {
        date >= validUntil
    }

    /// Every date the widget should redraw by itself: each moment's start,
    /// and the moment the snapshot goes stale.
    func refreshDates(after date: Date) -> [Date] {
        (moments.map(\.start) + [validUntil]).filter { $0 > date }.sorted()
    }
}

/// The state of things from `start` on.
nonisolated struct WidgetMoment: Codable, Equatable, Sendable {
    var start: Date
    /// `MascotMood.rawValue`, kept as a string because the widget doesn't
    /// compile the app's models. It also names the rat image
    /// (`WidgetSnapshotStore.ratImageURL`).
    var mood: String
    /// What the rat says (`MascotMoodReason.line`); `nil` when he's calm.
    var moodLine: String?
    var budget: WidgetBudget
    /// The category of each budget line scheduled for this moment's day that
    /// nothing logs yet, one entry per line.
    var reminders: [String]
    /// Something counted for the streak on this moment's day.
    var loggedToday: Bool
    /// Sun–Thu and not a chag or its eve (`DailyReminder.isReminderDay`). On
    /// other days an empty log isn't news.
    var isWorkingDay: Bool
}

/// The month's expense plan against what was spent, as proportions only.
nonisolated struct WidgetBudget: Codable, Equatable, Sendable {
    /// Spent ÷ planned for the month's expenses; `nil` when nothing is planned.
    /// Can exceed 1.
    var usedFraction: Double?
    /// How much of the month has gone by, for the pace mark on the bar.
    var elapsedFraction: Double
    /// The categories over their own plan, largest overrun first.
    var overCategories: [String]
    /// The budgeted expense categories, in `CategoryBudgetBreakdown`'s order
    /// (overruns first, then the most used), capped at
    /// `WidgetCategoryBudget.limit`. Only the large sizes list them.
    var categories: [WidgetCategoryBudget] = []

    static let none = WidgetBudget(usedFraction: nil, elapsedFraction: 0, overCategories: [])

    enum Status: Equatable {
        case noPlan
        /// Inside the plan, and every category inside its own.
        case onTrack
        /// From 90% of the plan: the dashboard bar's orange.
        case nearLimit
        /// The total is inside the plan, but some categories aren't.
        case categoriesOver(Int)
        /// The whole month is over its plan.
        case over
    }

    /// The same thresholds as the dashboard's `BudgetProgressBar`: orange
    /// from 90%, red once over.
    static let nearLimitFraction = 0.9

    var status: Status {
        guard let usedFraction else { return .noPlan }
        if usedFraction > 1 { return .over }
        if !overCategories.isEmpty { return .categoriesOver(overCategories.count) }
        if usedFraction >= Self.nearLimitFraction { return .nearLimit }
        return .onTrack
    }

    /// Whole percent, for display. `nil` without a plan.
    var percent: Int? {
        usedFraction.map { Int(($0 * 100).rounded()) }
    }
}

/// One expense category's month: how much of its own plan is used. A name,
/// a glyph and a colour, never an amount.
nonisolated struct WidgetCategoryBudget: Codable, Equatable, Sendable {
    /// The most a digest carries: the extra-large sizes show this many.
    static let limit = 6

    var name: String
    var symbolName: String
    /// `#RRGGBB`, the category's own colour (`Category.colorHex`).
    var colorHex: String
    /// Spent ÷ planned. Can exceed 1.
    var usedFraction: Double

    /// The dashboard bar's rule, per category: blue with room left, orange
    /// from 90%, red once over.
    var status: WidgetBudget.Status {
        if usedFraction > 1 { return .over }
        if usedFraction >= WidgetBudget.nearLimitFraction { return .nearLimit }
        return .onTrack
    }

    var percent: Int { Int((usedFraction * 100).rounded()) }
}

/// The achievements shelf in brief: how many are earned, the latest and the
/// one to aim for next. Titles come from the code catalogue
/// (`Achievement.catalogue`), so nothing here is the user's own writing.
nonisolated struct WidgetAchievements: Codable, Equatable, Sendable {
    var unlocked: Int
    /// The ones that can be earned in this build (`Achievement.isReachable`).
    var total: Int
    var latest: WidgetAchievement?
    /// The first reachable one in catalogue order not yet earned: the
    /// shelf's own order, so it doesn't jump about.
    var next: WidgetAchievement?

    static let none = WidgetAchievements(unlocked: 0, total: 0, latest: nil, next: nil)

    var fraction: Double { total > 0 ? min(Double(unlocked) / Double(total), 1) : 0 }
}

nonisolated struct WidgetAchievement: Codable, Equatable, Sendable {
    var title: String
    var symbolName: String
    /// `AchievementTier.rawValue`: bronze, silver or gold.
    var tier: String
    /// How it's earned (`Achievement.hint`), for the next one.
    var hint: String
}
