import Testing
import Foundation
@testable import OshRat

/// The widget digest's own rules: how a month's budget reads, and which
/// moment applies at a given time.
struct WidgetSnapshotTests {

    // MARK: Budget status

    @Test func noPlanWhenNothingIsPlanned() {
        #expect(WidgetBudget.none.status == .noPlan)
        #expect(WidgetBudget.none.percent == nil)
    }

    @Test func statusFollowsTheDashboardThresholds() {
        func status(_ used: Double, over: [String] = []) -> WidgetBudget.Status {
            WidgetBudget(usedFraction: used, elapsedFraction: 0.5, overCategories: over).status
        }
        #expect(status(0.5) == .onTrack)
        #expect(status(0.89) == .onTrack)
        #expect(status(0.9) == .nearLimit)
        #expect(status(1.0) == .nearLimit)
        #expect(status(1.01) == .over)
    }

    @Test func categoryOverrunsShowWhileTheTotalIsInside() {
        let budget = WidgetBudget(usedFraction: 0.6, elapsedFraction: 0.5, overCategories: ["מסעדות", "בילויים"])
        #expect(budget.status == .categoriesOver(2))
    }

    @Test func aWholeMonthOverOutranksCategoryOverruns() {
        let budget = WidgetBudget(usedFraction: 1.2, elapsedFraction: 0.5, overCategories: ["מסעדות"])
        #expect(budget.status == .over)
        #expect(budget.percent == 120)
    }

    @Test func percentRoundsToWholeNumbers() {
        #expect(WidgetBudget(usedFraction: 0.394, elapsedFraction: 0.5, overCategories: []).percent == 39)
        #expect(WidgetBudget(usedFraction: 0.396, elapsedFraction: 0.5, overCategories: []).percent == 40)
    }

    // MARK: Moments

    private static let start = Date(timeIntervalSince1970: 1_800_000_000)

    private static func moment(_ offset: TimeInterval, mood: String) -> WidgetMoment {
        WidgetMoment(
            start: start.addingTimeInterval(offset),
            mood: mood,
            moodLine: nil,
            budget: .none,
            reminders: [],
            loggedToday: false,
            isWorkingDay: true
        )
    }

    private static let snapshot = WidgetSnapshot(
        hasProfile: true,
        streak: 3,
        level: 2,
        moments: [moment(0, mood: "calm"), moment(3_600, mood: "worried"), moment(7_200, mood: "sad")],
        validUntil: start.addingTimeInterval(10_000)
    )

    @Test func theLatestStartedMomentApplies() {
        #expect(Self.snapshot.moment(at: Self.start)?.mood == "calm")
        #expect(Self.snapshot.moment(at: Self.start.addingTimeInterval(3_599))?.mood == "calm")
        #expect(Self.snapshot.moment(at: Self.start.addingTimeInterval(3_600))?.mood == "worried")
        #expect(Self.snapshot.moment(at: Self.start.addingTimeInterval(9_000))?.mood == "sad")
    }

    @Test func anEarlyReadGetsTheFirstMoment() {
        #expect(Self.snapshot.moment(at: Self.start.addingTimeInterval(-60))?.mood == "calm")
    }

    @Test func refreshDatesAreTheLaterStartsAndTheStaleMoment() {
        let dates = Self.snapshot.refreshDates(after: Self.start.addingTimeInterval(100))
        #expect(dates == [
            Self.start.addingTimeInterval(3_600),
            Self.start.addingTimeInterval(7_200),
            Self.start.addingTimeInterval(10_000),
        ])
    }

    @Test func goesStaleAtValidUntil() {
        #expect(!Self.snapshot.isStale(at: Self.start.addingTimeInterval(9_999)))
        #expect(Self.snapshot.isStale(at: Self.start.addingTimeInterval(10_000)))
    }

    @Test func notSetUpHasNothingToShow() {
        #expect(!WidgetSnapshot.notSetUp.hasProfile)
        #expect(WidgetSnapshot.notSetUp.moment(at: .now) == nil)
    }

    // MARK: Categories and achievements

    @Test func aCategoryFollowsTheDashboardThresholdsOnItsOwnPlan() {
        func status(_ used: Double) -> WidgetBudget.Status {
            WidgetCategoryBudget(name: "מזון", symbolName: "cart", colorHex: "#000000", usedFraction: used).status
        }
        #expect(status(0.4) == .onTrack)
        #expect(status(0.9) == .nearLimit)
        #expect(status(1.0) == .nearLimit)
        #expect(status(1.3) == .over)
    }

    @Test func achievementShareIsCappedAndSafeWithoutACatalogue() {
        #expect(WidgetAchievements.none.fraction == 0)
        #expect(WidgetAchievements(unlocked: 5, total: 20, latest: nil, next: nil).fraction == 0.25)
        #expect(WidgetAchievements(unlocked: 25, total: 20, latest: nil, next: nil).fraction == 1)
    }
}
