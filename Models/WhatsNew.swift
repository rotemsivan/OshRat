import Foundation

/// One line of a release's "מה חדש" sheet: an SF Symbol, a short title and a
/// sentence. The strings are `LocalizedStringResource`s so Xcode extracts
/// them into the String Catalog like any `Text("…")`.
nonisolated struct WhatsNewItem: Identifiable, Sendable {
    let symbol: String
    let title: LocalizedStringResource
    let detail: LocalizedStringResource

    var id: String { symbol }
}

/// What one App Store version brought, as the user would describe it — not a
/// changelog. A version with nothing worth a sheet (a fix-only release like
/// 1.1.1) simply has no entry, and the sheet stays away.
nonisolated struct WhatsNewRelease: Identifiable, Sendable {
    /// The marketing version, as `CFBundleShortVersionString` spells it.
    let version: String
    let items: [WhatsNewItem]

    var id: String { version }
}

/// The release notes the app shows itself, once, after an update.
///
/// **Why in code, not fetched:** the app makes no network calls beyond the
/// FX rates (see CLAUDE.md), and the notes ship with the build they describe
/// anyway. Adding a release is one entry at the top of `releases`.
///
/// **Who sees it** is decided by `releaseToShow`, from the last version this
/// device acknowledged (`lastSeenKey`, in `UserDefaults` — it's about this
/// device's screen, not the user's data, so it doesn't sync):
/// - a fresh install never sees it — onboarding stamps the current version
///   (`markSeen`), because "what's new" means nothing on day one;
/// - an update shows the *current* version's notes, once;
/// - a device with no stamp at all is someone updating from a build that
///   predates the sheet (or a second device that skipped onboarding because
///   iCloud already had a profile) — they get the current notes too, which
///   is right for both.
///
/// Only the current version's notes are ever shown, never a backlog: someone
/// skipping from 1.2 to 1.5 doesn't want three sheets, and what 1.3 added is
/// already in front of them.
nonisolated enum WhatsNew {
    static let lastSeenKey = "whatsNewLastSeenVersion"

    /// Newest first. Keep each item to one idea and one sentence.
    static let releases: [WhatsNewRelease] = [
        WhatsNewRelease(version: "1.4", items: [
            WhatsNewItem(
                symbol: "calendar.badge.clock",
                title: "שינוי בתקציב רק לחודש אחד",
                detail: "עורכים פריט קבוע ובוחרים: רק החודש, מהחודש והלאה או בכל החודשים. אפשר גם לדלג על חודש."
            ),
            WhatsNewItem(
                symbol: "calendar.badge.plus",
                title: "מתכננים קדימה",
                detail: "הוצאה או הכנסה קבועה יכולה להתחיל בחודש עתידי, והתקציב של החודש לא ישתנה."
            ),
            WhatsNewItem(
                symbol: "wand.and.stars",
                title: "רישום שמשלים את עצמו",
                detail: "מקלידים שם שכבר רשמתם, והקטגוריה והחשבון מתמלאים לבד."
            ),
            WhatsNewItem(
                symbol: "creditcard",
                title: "תשלום ריק כבר לא קופץ",
                detail: "תשלום מ-Apple Pay שהגיע בלי פרטים מחכה לכם בראש רשימת התנועות."
            ),
        ]),
        WhatsNewRelease(version: "1.3.1", items: [
            WhatsNewItem(
                symbol: "switch.2",
                title: "כפתור רישום מהיר",
                detail: "הוסיפו אותו למרכז הבקרה או למסך הנעילה, ורשמו הוצאה בהקשה אחת."
            ),
        ]),
        WhatsNewRelease(version: "1.3", items: [
            WhatsNewItem(
                symbol: "widget.small",
                title: "ווידג׳ט עם העכבר שלכם",
                detail: "מצב הרוח שלו, התקציב של החודש ומה מתוכנן להיום, במסך הבית ובמסך הנעילה. בלי אף סכום."
            ),
            WhatsNewItem(
                symbol: "tshirt",
                title: "ארון בגדים חדש",
                detail: "עשרות פריטים חדשים, כל אחד בצבעים שאתם בוחרים, ועכשיו גם פריטים לצוואר."
            ),
            WhatsNewItem(
                symbol: "creditcard",
                title: "רישום מ-Apple Pay בלי כפילויות",
                detail: "תשלום כבר לא נעלם כשהאוטומציה רצה פעמיים, ותשלום ריק כפול לא קופץ יותר."
            ),
        ]),
        WhatsNewRelease(version: "1.2.1", items: [
            WhatsNewItem(
                symbol: "tablecells",
                title: "ייצוא ל-Excel ול-CSV",
                detail: "כל התנועות, סיכום חודשי ותקציב מול ביצוע בקובץ אחד. בהגדרות, תחת ניהול."
            ),
            WhatsNewItem(
                symbol: "creditcard",
                title: "רישום מ-Apple Pay אמין יותר",
                detail: "תשלום שמגיע בלי סכום כבר לא מפיל את האוטומציה. בניתם אותה בעבר? עברו על שלב 6 במדריך."
            ),
            WhatsNewItem(
                symbol: "play.rectangle",
                title: "מדריך חדש ל-iOS 27",
                detail: "סרטון שמראה צעד אחר צעד איך בונים את האוטומציה באפליקציית קיצורים."
            ),
            WhatsNewItem(
                symbol: "square.and.arrow.up",
                title: "שתפו את העכבר שלכם",
                detail: "בפרופיל, כפתור השיתוף הופך את העכבר והרמה שלכם לתמונה, בלי אף סכום."
            ),
        ]),
    ]

    /// This build's marketing version.
    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// The notes for `current`, if they haven't been seen on this device yet.
    /// `lastSeen == nil` counts as unseen (see the type's comment).
    static func releaseToShow(lastSeen: String?, current: String,
                              in releases: [WhatsNewRelease] = WhatsNew.releases) -> WhatsNewRelease? {
        if let lastSeen, compare(lastSeen, current) != .orderedAscending { return nil }
        return releases.first { compare($0.version, current) == .orderedSame }
    }

    /// The notes for this build, whether or not they've been seen — for the
    /// "מה חדש" row in Settings.
    static func release(for version: String,
                        in releases: [WhatsNewRelease] = WhatsNew.releases) -> WhatsNewRelease? {
        releases.first { compare($0.version, version) == .orderedSame }
    }

    static func markSeen(_ version: String = currentVersion, in defaults: UserDefaults = .standard) {
        defaults.set(version, forKey: lastSeenKey)
    }

    /// Compares dotted versions numerically, so "1.10" is after "1.9" and
    /// "1.2" equals "1.2.0" — a plain string comparison gets both wrong.
    static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let a = lhs.split(separator: ".").map { Int($0) ?? 0 }
        let b = rhs.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x < y ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }
}
