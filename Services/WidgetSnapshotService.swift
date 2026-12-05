import Foundation
import SwiftData
import SwiftUI
import WidgetKit

/// Builds the widget's digest (`WidgetSnapshot`), draws the rat pictures it
/// names, writes both to the App Group and asks WidgetKit to redraw.
///
/// **When:** `ContentView` calls `publish` whenever the app leaves the
/// screen, which is the moment the Home Screen and its widget come back into
/// view, with whatever the user just did already counted.
/// `DailyReminderService` also calls it after marking a quiet day from the
/// notification, since the app never comes forward for that. Nothing is
/// written or reloaded unless the digest changed: WidgetKit rations
/// reloads, and drawing the rat isn't free.
///
/// **What:** see `WidgetSnapshot`. No amounts, balances, merchants or
/// notes, ever. The widget is on the Lock Screen.
@MainActor
enum WidgetSnapshotService {
    /// Diameter of the drawn rat portrait, in points. The largest place the
    /// widget shows him is about 84pt across, so 3× this stays sharp there
    /// and is still a small file.
    private static let portraitDiameter: CGFloat = 120

    static func publish(in context: ModelContext, now: Date = .now) {
        guard WidgetSnapshotStore.directory != nil else { return }
        let snapshot = makeSnapshot(in: context, now: now)
        let previous = WidgetSnapshotStore.load()
        let imagesMissing = moodsToDraw(for: snapshot).contains { mood in
            guard let url = WidgetSnapshotStore.ratImageURL(mood: mood) else { return false }
            return !FileManager.default.fileExists(atPath: url.path())
        }
        guard snapshot != previous || imagesMissing else { return }

        renderRats(for: snapshot, in: context)
        do {
            try WidgetSnapshotStore.save(snapshot)
        } catch {
            // The widget keeps showing the previous digest: stale, but true
            // as of its own time, and better than an empty face.
            return
        }
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.widgetKind)
    }

    // MARK: - Building the digest

    static func makeSnapshot(in context: ModelContext, now: Date) -> WidgetSnapshot {
        let profile = (try? context.fetch(FetchDescriptor<UserProfile>(sortBy: [SortDescriptor(\.createdAt)])))?.first
        guard let profile else { return .notSetUp }

        var transactionsQuery = FetchDescriptor<Transaction>(
            predicate: #Predicate { $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        transactionsQuery.relationshipKeyPathsForPrefetching = [\.category]
        let transactions = (try? context.fetch(transactionsQuery)) ?? []
        let budgetItems = (try? context.fetch(FetchDescriptor<BudgetItem>())) ?? []
        let progress = (try? context.fetch(FetchDescriptor<UserProgress>(sortBy: [SortDescriptor(\.createdAt)])))?.first
        let fx = (try? context.fetch(FetchDescriptor<FXRateSnapshot>(sortBy: [SortDescriptor(\.fetchedAt, order: .reverse)])))?.first

        let inputs = MascotMoodService.Inputs(
            transactions: transactions,
            budgetItems: budgetItems,
            progress: progress,
            fxSnapshot: fx,
            preferredCurrency: profile.preferredCurrencyCode
        )
        let logged = BudgetReminderService.loggedOccurrences(from: transactions.filter { $0.budgetOccurrenceDate != nil })
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        let validUntil = calendar.date(byAdding: .day, value: 2, to: today) ?? now

        func moment(start: Date, readAt: Date, isFreshDay: Bool) -> WidgetMoment {
            let reading = moodReading(at: readAt, inputs, asFreshDay: isFreshDay)
            let day = calendar.startOfDay(for: readAt)
            let due = BudgetReminderService.dueItems(
                on: day,
                in: budgetItems,
                logged: logged,
                shiftIncomeToBusinessDay: profile.shiftsIncomeToBusinessDay
            )
            return WidgetMoment(
                start: start,
                mood: reading.mood.rawValue,
                moodLine: reading.reason.line,
                budget: budget(at: readAt, budgetItems: budgetItems, transactions: transactions,
                               preferredCurrency: profile.preferredCurrencyCode, fx: fx),
                reminders: due.map(reminderTitle(for:)),
                loggedToday: !isFreshDay && (progress.map { ProgressService.hasActivity(on: readAt, progress: $0) } ?? false),
                isWorkingDay: DailyReminder.isReminderDay(readAt)
            )
        }

        // The first moment opens at midnight rather than `now`, so two
        // publishes a minute apart with nothing changed build equal digests
        // and the second one is skipped. It is still read at `now`.
        var moments = [moment(start: today, readAt: now, isFreshDay: false)]
        for (day, isFreshDay) in [(today, false), (tomorrow, true)] {
            for start in thresholds(on: day, calendar: calendar) where start > now {
                moments.append(moment(start: start, readAt: start, isFreshDay: isFreshDay))
            }
        }
        if !moments.contains(where: { $0.start == tomorrow }) {
            moments.append(moment(start: tomorrow, readAt: tomorrow, isFreshDay: true))
            moments.sort { $0.start < $1.start }
        }

        let level = progress?.level ?? 1
        let look = look(in: context, level: level)
        return WidgetSnapshot(
            hasProfile: true,
            streak: progress?.currentStreak ?? 0,
            level: level,
            moments: moments,
            validUntil: validUntil,
            outfitKey: look.key,
            levelFraction: progress?.levelProgress.fraction ?? 0,
            achievements: achievements(unlockedIDs: progress?.unlockedAchievements ?? [])
        )
    }

    /// The shelf in brief. The ledger is kept in earning order, so the
    /// latest is its last id this build's catalogue knows, as on
    /// `LevelProgressCard`.
    static func achievements(unlockedIDs: [String]) -> WidgetAchievements {
        let unlocked = Set(unlockedIDs)
        let reachable = Achievement.catalogue.filter(\.isReachable)
        func digest(_ achievement: Achievement) -> WidgetAchievement {
            WidgetAchievement(
                title: achievement.title,
                symbolName: achievement.symbolName,
                tier: achievement.tier.rawValue,
                hint: achievement.hint
            )
        }
        return WidgetAchievements(
            unlocked: reachable.filter { unlocked.contains($0.id) }.count,
            total: reachable.count,
            latest: unlockedIDs.reversed().lazy.compactMap { Achievement.withID($0) }.first.map { digest($0) },
            next: reachable.first { !unlocked.contains($0.id) }.map { digest($0) }
        )
    }

    /// The times of day the mood can change on its own (17:00, 19:00).
    private static func thresholds(on day: Date, calendar: Calendar) -> [Date] {
        Set(MascotMood.clockThresholds + [DailyReminder.hour]).sorted().compactMap {
            calendar.date(bySettingHour: $0, minute: 0, second: 0, of: day)
        }
    }

    private static func moodReading(
        at date: Date,
        _ inputs: MascotMoodService.Inputs,
        asFreshDay: Bool
    ) -> (mood: MascotMood, reason: MascotMoodReason) {
        #if DEBUG
        // The admin panel's forced mood reaches the widget too, so every face
        // can be checked on the Home Screen.
        let stored = UserDefaults.standard.string(forKey: MascotMoodScenario.storageKey) ?? ""
        let forced = MascotMoodScenario(rawValue: stored)
            ?? LaunchArguments.value(after: "-demoMood").flatMap { MascotMoodScenario(mood: $0) }
        if let forced { return forced.reading }
        #endif
        return MascotMood.reading(for: MascotMoodService.facts(at: date, inputs, asFreshDay: asFreshDay))
    }

    /// The month's plan as proportions. It's counted by
    /// `CategoryBudgetBreakdown`, the same rules as the analytics budget
    /// station, so its overruns and the widget's can't disagree.
    private static func budget(
        at date: Date,
        budgetItems: [BudgetItem],
        transactions: [Transaction],
        preferredCurrency: String,
        fx: FXRateSnapshot?
    ) -> WidgetBudget {
        let calendar = CategoryBudgetStatus.calendar
        guard let month = calendar.dateInterval(of: .month, for: date) else { return .none }
        let breakdown = CategoryBudgetBreakdown(
            budgetItems: budgetItems,
            transactions: transactions.filter { !$0.isManualBalanceEdit && !$0.isTransfer },
            interval: month,
            preferredCurrency: preferredCurrency,
            fxSnapshot: fx,
            calendar: calendar,
            now: date
        )
        // How far into the month, measured at noon of the day. That's close
        // enough for a mark on a bar, and it keeps two publishes on the same
        // day equal, so the second one is skipped rather than costing a
        // reload.
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
        let elapsed = noon.timeIntervalSince(month.start) / month.duration
        return WidgetBudget(
            usedFraction: breakdown.plannedExpense > 0 ? breakdown.expenseFraction : nil,
            elapsedFraction: min(max(elapsed, 0), 1),
            overCategories: breakdown.overruns
                .sorted { $0.overAmount > $1.overAmount }
                .map(\.name),
            categories: breakdown.rows.prefix(WidgetCategoryBudget.limit).map {
                WidgetCategoryBudget(
                    name: $0.name,
                    symbolName: $0.symbolName,
                    colorHex: $0.colorHex,
                    // Rounded to whole percent, so a few shekels' change
                    // in the evening doesn't count as a new digest.
                    usedFraction: ($0.fraction * 100).rounded() / 100
                )
            }
        )
    }

    /// The category a due line belongs to. That's the whole label: a line's
    /// own name can be an employer or a person, which isn't for the Lock Screen.
    private static func reminderTitle(for item: BudgetItem) -> String {
        if let name = item.category?.name, !name.isEmpty { return name }
        return item.kind == .income ? String(localized: "הכנסה") : String(localized: "הוצאה")
    }

    // MARK: - Drawing the rat

    /// Every mood the digest's moments use, plus calm, always: a stale digest
    /// and the not-set-up invitation both show the calm rat
    /// (`RatWidgetEntry.mood`), and it must be there in today's outfit, not
    /// missing or left over from an older look.
    private static func moodsToDraw(for snapshot: WidgetSnapshot) -> Set<String> {
        Set(snapshot.moments.map(\.mood)).union([MascotMood.calm.rawValue])
    }

    /// What the rat wears, read without creating anything:
    /// `WardrobeService.config` inserts a row when there's none, which isn't
    /// for a pass that runs as the app goes to the background.
    private static func look(in context: ModelContext, level: Int) -> AvatarLook {
        var descriptor = FetchDescriptor<MascotConfig>(sortBy: [SortDescriptor(\.createdAt, order: .forward)])
        descriptor.fetchLimit = 1
        return UserAvatar.visibleLook(config: (try? context.fetch(descriptor))?.first, level: level)
    }

    /// One transparent PNG per mood the digest uses, in today's look, on the
    /// bust's head framing (the headroom framing when a hat is on, as on the profile
    /// picture). No background: the widget has its own. `ImageRenderer`
    /// can't run a `@Query`, so the look is read here and passed in.
    private static func renderRats(for snapshot: WidgetSnapshot, in context: ModelContext) {
        let level = snapshot.level
        let look = look(in: context, level: level)
        let framing: AvatarFraming = look.items[.hat] == nil ? .head : .headroom
        for mood in moodsToDraw(for: snapshot).compactMap({ MascotMood(rawValue: $0) }) {
            let renderer = ImageRenderer(content:
                AvatarPortrait(diameter: portraitDiameter, framing: framing) {
                    AvatarLayers(crop: .bust, rig: mood.rig, look: look, mood: mood)
                }
            )
            renderer.scale = 3
            renderer.isOpaque = false
            if let png = renderer.uiImage?.pngData() {
                try? WidgetSnapshotStore.saveRatImage(png, mood: mood.rawValue)
            }
        }
    }
}
