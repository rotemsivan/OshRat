import Foundation

/// Every sentence the widget says, worked out from an entry. Kept apart
/// from the layouts so the six sizes can't phrase the same state six ways.
///
/// Hebrew counts are spelled out for one because the singular is a
/// different word ("קטגוריה אחת", not "1 קטגוריות").
enum WidgetCopy {
    /// The budget's headline.
    static func budgetTitle(_ budget: WidgetBudget) -> String {
        switch budget.status {
        case .noPlan:
            return String(localized: "אין עדיין תקציב החודש")
        case .onTrack, .nearLimit:
            return String(localized: "\(budget.percent ?? 0)% מהתקציב")
        case .categoriesOver(let count):
            return count == 1
                ? String(localized: "חריגה בקטגוריה אחת")
                : String(localized: "חריגה ב־\(count) קטגוריות")
        case .over:
            return String(localized: "חריגה מהתקציב")
        }
    }

    /// The big figure on the small sizes: the percentage alone, which fits
    /// in any state where a sentence wouldn't.
    static func percentHeadline(_ budget: WidgetBudget) -> String {
        guard let percent = budget.percent else { return String(localized: "אין תקציב") }
        return "\(percent)%"
    }

    /// The state in a few words, under `percentHeadline`.
    static func statusPhrase(_ budget: WidgetBudget) -> String {
        switch budget.status {
        case .noPlan:
            return String(localized: "אפשר להוסיף פריט")
        case .onTrack:
            return String(localized: "מהתקציב החודשי")
        case .nearLimit:
            return String(localized: "מהתקציב, קרוב לגבול")
        case .categoriesOver(let count):
            return count == 1
                ? String(localized: "חריגה בקטגוריה אחת")
                : String(localized: "חריגה ב־\(count) קטגוריות")
        case .over:
            return String(localized: "חריגה מהתקציב")
        }
    }

    /// The line under the headline.
    static func budgetDetail(_ budget: WidgetBudget) -> String {
        switch budget.status {
        case .noPlan:
            return String(localized: "אפשר להוסיף פריט תקציב")
        case .onTrack:
            // No "ahead of pace" verdict: rent paid on the 1st puts every
            // month ahead early on. The bar's mark shows the pace; the
            // reader judges it, as on the analytics budget station.
            return String(localized: "בתוך התקציב")
        case .nearLimit:
            return String(localized: "קרוב לגבול")
        case .categoriesOver, .over:
            return String(localized: "\(budget.percent ?? 0)% מהתקציב הכולל")
        }
    }

    /// What's due today, if anything.
    static func reminders(_ reminders: [String]) -> String? {
        switch reminders.count {
        case 0: return nil
        case 1: return String(localized: "להיום: \(reminders[0])")
        default: return String(localized: "\(reminders.count) פריטים מתוכננים להיום")
        }
    }

    /// The day's logging, in one line.
    static func logging(_ entry: RatWidgetEntry) -> String? {
        if entry.showsNotLoggedYet { return String(localized: "עוד לא נרשם כלום היום") }
        if entry.loggedToday, entry.streak > 1 { return String(localized: "\(entry.streak) ימים ברצף") }
        if entry.loggedToday { return String(localized: "נרשם היום") }
        return nil
    }

    static func streak(_ days: Int) -> String {
        days > 1 ? String(localized: "\(days) ימים ברצף") : String(localized: "מתחילים רצף")
    }

    static let notSetUp = String(localized: "פתחו את עכבר עו״ש כדי להתחיל")
    static let stale = String(localized: "פתחו את האפליקציה לעדכון")

    /// The rat's mood, for VoiceOver: the picture can't say it.
    static func moodDescription(_ mood: String) -> String {
        switch mood {
        case "happy": return String(localized: "העכבר שלך שמח")
        case "worried": return String(localized: "העכבר שלך מודאג")
        case "sad": return String(localized: "העכבר שלך עצוב")
        case "angry": return String(localized: "העכבר שלך כועס")
        default: return String(localized: "העכבר שלך רגוע")
        }
    }
}
