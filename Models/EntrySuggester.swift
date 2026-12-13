import Foundation
import SwiftData

// Smart logging: what the "תנועה חדשה" sheet can offer from the user's own
// history, so most entries need a confirm rather than typing. Apple Pay
// payments have their own matcher (`PaymentPrefill.resolve`, keyed on the
// merchant and card); this one is for entries typed by hand, keyed on the
// title.
//
// Everything here is pure: the sheet fetches the recent rows once, turns them
// into `EntryPrecedent` values, and asks. Categories and accounts travel as
// `PersistentIdentifier`s and are resolved against the sheet's live queries,
// so a suggestion can never hand back a deleted account or a category of the
// wrong kind.

/// One past row, reduced to what a suggestion needs.
struct EntryPrecedent {
    /// The title as the user typed it, shown back to them.
    let title: String
    /// `HebrewSearch.fold(title)`: what rows are matched and grouped on.
    let key: String
    let kind: TransactionKind
    let categoryID: PersistentIdentifier?
    let accountID: PersistentIdentifier?
    let amount: Decimal
    let currencyCode: String
    let date: Date
    /// Whether `date`'s time of day is real (`Transaction.hasTimeOfDay`).
    /// Only rows with one count toward "likely now".
    let hasTimeOfDay: Bool

    /// `nil` for rows that would make poor examples: transfers, balance
    /// corrections, deposit interest, rows in Recently Deleted, and rows
    /// logged from a budget line (the budget reminders already offer those).
    /// `budgetOccurrenceDate` is read rather than the `budgetItem`
    /// relationship, so mapping a thousand rows faults nothing in.
    init?(_ tx: Transaction) {
        guard tx.deletedAt == nil,
              !tx.isTransfer,
              !tx.isManualBalanceEdit,
              tx.budgetOccurrenceDate == nil,
              tx.title != Transaction.depositInterestTitle,
              tx.amount > 0
        else { return nil }
        let key = HebrewSearch.fold(tx.title)
        guard !key.isEmpty else { return nil }
        self.title = tx.title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.key = key
        self.kind = tx.kind
        self.categoryID = tx.category?.persistentModelID
        self.accountID = tx.account?.persistentModelID
        self.amount = tx.amount
        self.currencyCode = tx.currencyCode
        self.date = tx.date
        self.hasTimeOfDay = tx.hasTimeOfDay
    }
}

/// What the sheet can fill in for one title the user has logged before.
struct EntrySuggestion: Identifiable, Equatable {
    var id: String { "\(kind.rawValue)|\(key)" }
    let key: String
    /// The newest row's spelling of the title.
    let title: String
    let kind: TransactionKind
    /// From the newest row that had one.
    let categoryID: PersistentIdentifier?
    let accountID: PersistentIdentifier?
    /// The amount this title usually comes to (see `EntrySuggester.usualAmount`).
    let usualAmount: Decimal
    let currencyCode: String
    /// How many earlier rows carry this title.
    let count: Int
    let lastDate: Date
}

enum EntrySuggester {
    /// Every threshold in one place, so tuning is an edit here only.
    enum Rules {
        /// How many of the newest rows the usual amount is read from.
        static let usualAmountWindow = 5
        /// Folded letters typed before titles are offered.
        static let minimumPrefixLength = 2
        /// How far back "likely now" looks.
        static let likelyNowWeeks = 8
        /// How far from the current time of day a row still counts.
        static let likelyNowMinutes = 90
        /// Separate days a title must have been logged around this time.
        static let likelyNowMinimumDays = 3
        /// Recency weighting for completions: a row this many days old
        /// counts half as much as one from today.
        static let completionHalfLifeDays = 60.0
    }

    /// Weekdays and days are read in the Gregorian calendar, like the rest of
    /// the app's dates, so a device set to the Hebrew calendar agrees.
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }()

    // MARK: - Matching a typed title

    /// The suggestion for a title the user has logged before as `kind`, or
    /// `nil` for a new one. `precedents` are newest first.
    static func match(title: String, kind: TransactionKind, in precedents: [EntryPrecedent]) -> EntrySuggestion? {
        let key = HebrewSearch.fold(title)
        guard !key.isEmpty else { return nil }
        let rows = precedents.filter { $0.kind == kind && $0.key == key }
        return suggestion(from: rows)
    }

    /// For a title with no history: the default category its name suggests
    /// ("שופרסל" → כלכלת בית), expenses only. A name, since the caller holds
    /// the categories.
    static func guessedCategoryName(forTitle title: String, kind: TransactionKind) -> String? {
        guard kind == .expense else { return nil }
        return MerchantCategoryHints.categoryName(forMerchant: title)
    }

    // MARK: - Autocomplete

    /// Up to `limit` earlier titles that begin with what's typed, or have a
    /// word that does. A title the user already typed in full isn't offered
    /// back. Frequent and recent titles come first.
    static func completions(
        prefix: String,
        kind: TransactionKind,
        in precedents: [EntryPrecedent],
        now: Date = .now,
        limit: Int = 3
    ) -> [EntrySuggestion] {
        let typed = HebrewSearch.fold(prefix)
        guard typed.count >= Rules.minimumPrefixLength else { return [] }
        let candidates = groups(precedents.filter { row in
            row.kind == kind && row.key != typed
                && (row.key.hasPrefix(typed) || " \(row.key)".contains(" \(typed)"))
        })
        let scored = candidates.map { rows in
            (rows, rows.reduce(0.0) { $0 + weight(of: $1.date, now: now) })
        }
        return scored
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0[0].date > $1.0[0].date }
            .prefix(limit)
            .compactMap { suggestion(from: $0.0) }
    }

    // MARK: - Likely now

    /// What the user tends to log around this time: titles logged on at
    /// least `Rules.likelyNowMinimumDays` separate days in the last
    /// `Rules.likelyNowWeeks` weeks, within `Rules.likelyNowMinutes` of the
    /// current time of day, on the same weekday — or on any working day
    /// (Sun–Thu) when today is one, since a weekday habit is rarely tied to
    /// one weekday. A title already logged today isn't offered again.
    static func likelyNow(
        at now: Date,
        in precedents: [EntryPrecedent],
        calendar: Calendar = EntrySuggester.calendar,
        limit: Int = 3
    ) -> [EntrySuggestion] {
        let startOfToday = calendar.startOfDay(for: now)
        guard let windowStart = calendar.date(byAdding: .weekOfYear, value: -Rules.likelyNowWeeks, to: startOfToday)
        else { return [] }
        let nowWeekday = calendar.component(.weekday, from: now)
        let nowMinute = minuteOfDay(now, calendar: calendar)

        var ranked: [(rows: [EntryPrecedent], days: Int)] = []
        for rows in groups(precedents) {
            if rows.contains(where: { $0.date >= startOfToday }) { continue }
            var days: Set<Date> = []
            for row in rows where row.hasTimeOfDay && row.date >= windowStart && row.date < startOfToday {
                let weekday = calendar.component(.weekday, from: row.date)
                let sameKindOfDay = weekday == nowWeekday
                    || (isWorkingDay(weekday) && isWorkingDay(nowWeekday))
                guard sameKindOfDay else { continue }
                let gap = abs(minuteOfDay(row.date, calendar: calendar) - nowMinute)
                guard min(gap, 1_440 - gap) <= Rules.likelyNowMinutes else { continue }
                days.insert(calendar.startOfDay(for: row.date))
            }
            if days.count >= Rules.likelyNowMinimumDays {
                ranked.append((rows, days.count))
            }
        }
        return ranked
            .sorted { $0.days != $1.days ? $0.days > $1.days : $0.rows[0].date > $1.rows[0].date }
            .prefix(limit)
            .compactMap { suggestion(from: $0.rows) }
    }

    // MARK: - Shared

    /// The amount a title usually comes to: the most common of its newest
    /// `Rules.usualAmountWindow` amounts when one repeats (ties go to the
    /// more recent), otherwise the newest. Amount and currency together, so
    /// "$5" and "₪5" are different amounts.
    static func usualAmount(of rows: [EntryPrecedent]) -> (amount: Decimal, currencyCode: String)? {
        guard let newest = rows.first else { return nil }
        let recent = rows.prefix(Rules.usualAmountWindow)
        var counts: [String: Int] = [:]
        for row in recent { counts["\(row.amount)|\(row.currencyCode)", default: 0] += 1 }
        // `recent` is newest first, so the first row reaching the top count
        // is the most recent of the tied amounts.
        let top = counts.values.max() ?? 0
        if top >= 2, let row = recent.first(where: { counts["\($0.amount)|\($0.currencyCode)"] == top }) {
            return (row.amount, row.currencyCode)
        }
        return (newest.amount, newest.currencyCode)
    }

    /// Rows grouped by kind and title, each group newest first, in the order
    /// their newest row appears.
    private static func groups(_ precedents: [EntryPrecedent]) -> [[EntryPrecedent]] {
        var order: [String] = []
        var byKey: [String: [EntryPrecedent]] = [:]
        for row in precedents {
            let key = "\(row.kind.rawValue)|\(row.key)"
            if byKey[key] == nil { order.append(key) }
            byKey[key, default: []].append(row)
        }
        return order.compactMap { byKey[$0] }
    }

    /// One suggestion from a group of rows sharing a title, newest first.
    private static func suggestion(from rows: [EntryPrecedent]) -> EntrySuggestion? {
        guard let newest = rows.first, let usual = usualAmount(of: rows) else { return nil }
        return EntrySuggestion(
            key: newest.key,
            title: newest.title,
            kind: newest.kind,
            categoryID: rows.lazy.compactMap { $0.categoryID }.first,
            accountID: rows.lazy.compactMap { $0.accountID }.first,
            usualAmount: usual.amount,
            currencyCode: usual.currencyCode,
            count: rows.count,
            lastDate: newest.date
        )
    }

    private static func weight(of date: Date, now: Date) -> Double {
        let ageDays = max(0, now.timeIntervalSince(date) / 86_400)
        return pow(0.5, ageDays / Rules.completionHalfLifeDays)
    }

    private static func minuteOfDay(_ date: Date, calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// Sunday (1) to Thursday (5), Israel's working week.
    private static func isWorkingDay(_ weekday: Int) -> Bool {
        (1...5).contains(weekday)
    }
}
