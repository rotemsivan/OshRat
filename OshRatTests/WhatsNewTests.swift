import Testing
import Foundation
@testable import OshRat

/// Who sees the "מה חדש" sheet, and when the app may ask for a rating.
struct WhatsNewTests {

    private static let releases = [
        WhatsNewRelease(version: "1.3", items: [WhatsNewItem(symbol: "star", title: "א", detail: "ב")]),
        WhatsNewRelease(version: "1.2", items: [WhatsNewItem(symbol: "tablecells", title: "א", detail: "ב")]),
    ]

    // MARK: Version comparison

    @Test func versionsCompareNumerically() {
        #expect(WhatsNew.compare("1.10", "1.9") == .orderedDescending)
        #expect(WhatsNew.compare("1.2", "1.2.0") == .orderedSame)
        #expect(WhatsNew.compare("1.1.1", "1.2") == .orderedAscending)
        #expect(WhatsNew.compare("2.0", "1.99") == .orderedDescending)
    }

    // MARK: Which notes to show

    @Test func updateShowsCurrentNotes() {
        let release = WhatsNew.releaseToShow(lastSeen: "1.2", current: "1.3", in: Self.releases)
        #expect(release?.version == "1.3")
    }

    @Test func seenVersionShowsNothing() {
        #expect(WhatsNew.releaseToShow(lastSeen: "1.3", current: "1.3", in: Self.releases) == nil)
    }

    /// A build that predates the sheet left no stamp: that's an update.
    @Test func missingStampShowsCurrentNotes() {
        #expect(WhatsNew.releaseToShow(lastSeen: nil, current: "1.2", in: Self.releases)?.version == "1.2")
    }

    /// Skipping versions shows only the current one's notes, never a backlog.
    @Test func skippedVersionsShowOnlyCurrent() {
        #expect(WhatsNew.releaseToShow(lastSeen: "1.1", current: "1.3", in: Self.releases)?.version == "1.3")
    }

    /// A fix-only release has no entry, so nothing comes up.
    @Test func versionWithoutNotesShowsNothing() {
        #expect(WhatsNew.releaseToShow(lastSeen: "1.2", current: "1.2.1", in: Self.releases) == nil)
    }

    /// A downgrade (a TestFlight build over a newer one) shows nothing.
    @Test func olderBuildShowsNothing() {
        #expect(WhatsNew.releaseToShow(lastSeen: "1.3", current: "1.2", in: Self.releases) == nil)
    }

    @Test func shippedReleasesAreWellFormed() {
        let versions = WhatsNew.releases.map(\.version)
        #expect(Set(versions).count == versions.count)
        // Newest first, as the comment on `releases` promises.
        for (newer, older) in zip(versions, versions.dropFirst()) {
            #expect(WhatsNew.compare(newer, older) == .orderedDescending)
        }
        for release in WhatsNew.releases {
            #expect(!release.items.isEmpty)
            #expect(Set(release.items.map(\.id)).count == release.items.count)
        }
    }

    // MARK: Rating prompt

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func asksAtTheMinimumLevel() {
        #expect(ReviewPromptPolicy.shouldAsk(level: ReviewPromptPolicy.minimumLevel, currentVersion: "1.2",
                                             lastAskedVersion: nil, lastAskedAt: nil, now: Self.now))
    }

    @Test func doesNotAskBelowTheMinimumLevel() {
        #expect(!ReviewPromptPolicy.shouldAsk(level: ReviewPromptPolicy.minimumLevel - 1, currentVersion: "1.2",
                                              lastAskedVersion: nil, lastAskedAt: nil, now: Self.now))
    }

    @Test func asksOncePerVersion() {
        let longAgo = Self.now.addingTimeInterval(-400 * 86_400)
        #expect(!ReviewPromptPolicy.shouldAsk(level: 10, currentVersion: "1.2",
                                              lastAskedVersion: "1.2", lastAskedAt: longAgo, now: Self.now))
        #expect(ReviewPromptPolicy.shouldAsk(level: 10, currentVersion: "1.3",
                                             lastAskedVersion: "1.2", lastAskedAt: longAgo, now: Self.now))
    }

    @Test func waitsBetweenAsks() {
        let recent = Self.now.addingTimeInterval(-30 * 86_400)
        let old = Self.now.addingTimeInterval(-Double(ReviewPromptPolicy.minimumDaysBetweenAsks + 1) * 86_400)
        #expect(!ReviewPromptPolicy.shouldAsk(level: 10, currentVersion: "1.3",
                                              lastAskedVersion: "1.2", lastAskedAt: recent, now: Self.now))
        #expect(ReviewPromptPolicy.shouldAsk(level: 10, currentVersion: "1.3",
                                             lastAskedVersion: "1.2", lastAskedAt: old, now: Self.now))
    }
}
