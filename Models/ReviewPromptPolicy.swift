import Foundation

/// When the app may ask for an App Store rating.
///
/// The ask is tied to a **level-up**: the moment the user has just been
/// rewarded for using the app is the moment they're likeliest to feel good
/// about it — Apple's own guidance is to ask after a success, never at launch
/// or in the middle of a task. `HomeView` checks this once the level-up toast
/// has finished and nothing else is on screen.
///
/// iOS has the final say: `RequestReviewAction` shows the prompt at most three
/// times a year per app and never in TestFlight, and the app can't tell
/// whether it appeared. So these rules only keep the app from *asking* too
/// early or too often; the stamp is written whenever it asks.
nonisolated enum ReviewPromptPolicy {
    /// Level 4 is ~330 XP — about a week of daily logging, enough to have
    /// formed an opinion. Onboarding alone reaches level 2.
    static let minimumLevel = 4
    /// Months between asks, so a user who dismissed the prompt in spring isn't
    /// asked again by summer just because they levelled up again.
    static let minimumDaysBetweenAsks = 120

    static let lastAskedVersionKey = "reviewPromptLastVersion"
    static let lastAskedAtKey = "reviewPromptLastDate"

    /// - Parameters:
    ///   - level: the level just reached.
    ///   - lastAskedVersion / lastAskedAt: from the previous ask, if any.
    static func shouldAsk(level: Int, currentVersion: String,
                          lastAskedVersion: String?, lastAskedAt: Date?, now: Date) -> Bool {
        guard level >= minimumLevel else { return false }
        // Once per version: a rating is about *this* build.
        if let lastAskedVersion, WhatsNew.compare(lastAskedVersion, currentVersion) == .orderedSame {
            return false
        }
        if let lastAskedAt,
           now.timeIntervalSince(lastAskedAt) < Double(minimumDaysBetweenAsks) * 86_400 {
            return false
        }
        return true
    }

    static func shouldAsk(level: Int, defaults: UserDefaults = .standard, now: Date = .now) -> Bool {
        shouldAsk(
            level: level,
            currentVersion: WhatsNew.currentVersion,
            lastAskedVersion: defaults.string(forKey: lastAskedVersionKey),
            lastAskedAt: defaults.object(forKey: lastAskedAtKey) as? Date,
            now: now
        )
    }

    static func recordAsk(defaults: UserDefaults = .standard, now: Date = .now) {
        defaults.set(WhatsNew.currentVersion, forKey: lastAskedVersionKey)
        defaults.set(now, forKey: lastAskedAtKey)
    }
}
