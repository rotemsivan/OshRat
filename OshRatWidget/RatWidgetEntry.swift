import Foundation
import WidgetKit

/// One point on the widget's timeline: the digest, read at `date`.
///
/// The views read the state through these computed properties, so they
/// never have to ask which moment is in force or whether it went stale.
nonisolated struct RatWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    /// The gallery's made-up widget: its rat is drawn from a symbol rather
    /// than looked for on disk.
    var isSample = false

    private var moment: WidgetMoment? { snapshot.moment(at: date) }

    var hasProfile: Bool { snapshot.hasProfile }

    /// The digest describes a day that's over. The budget is still shown, as
    /// of its time, but the day's reminders and the mood line aren't.
    var isStale: Bool { snapshot.hasProfile && snapshot.isStale(at: date) }

    /// `MascotMood.rawValue`. A stale or missing digest shows the calm rat,
    /// so no old worry lingers.
    var mood: String { isStale ? "calm" : (moment?.mood ?? "calm") }

    var moodLine: String? { isStale ? nil : moment?.moodLine }

    var budget: WidgetBudget { moment?.budget ?? .none }

    var reminders: [String] { isStale ? [] : (moment?.reminders ?? []) }

    /// Whether to say nothing's been logged today. Only on a working day
    /// still in progress: a weekend's empty log isn't news.
    var showsNotLoggedYet: Bool {
        guard let moment, !isStale else { return false }
        return moment.isWorkingDay && !moment.loggedToday
    }

    var loggedToday: Bool { !isStale && (moment?.loggedToday ?? false) }

    var streak: Int { snapshot.streak }
    var level: Int { snapshot.level }
    var levelFraction: Double { snapshot.levelFraction }
    var achievements: WidgetAchievements { snapshot.achievements }
}
