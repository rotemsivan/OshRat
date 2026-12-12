import Foundation
import SwiftData

/// The budget editor's expense lines, nested the way a budget is read:
/// צרכים / מותרות / אחר → category → line. Pure and testable — the editor
/// (`BudgetEditorSheet`) only draws it.
///
/// Every row is a **value snapshot**, never the `BudgetItem` itself: deleting a
/// budget line is a hard delete, and a row still animating out that reads a
/// model's properties traps (the hard-delete trap in CLAUDE.md). The editor
/// turns a line's `id` back into the model only when it acts on it.
struct BudgetLineGroups {
    /// Needs, wants, other — in that order, empty ones left out.
    let sections: [Section]
    /// Some line couldn't be converted to the preferred currency, so a total
    /// leaves it out.
    let fxUnavailable: Bool

    enum Bucket: String, CaseIterable {
        case needs, wants, other
    }

    struct Section: Identifiable {
        let bucket: Bucket
        /// What the month plans, in the preferred currency (see `init`).
        let monthlyTotal: Decimal
        let groups: [CategoryGroup]
        var id: Bucket { bucket }
    }

    struct CategoryGroup: Identifiable {
        /// Name + nature, so two not-yet-merged copies of one category (two
        /// devices seeding before they sync) share a group. "" for lines with
        /// no category.
        let id: String
        /// `nil` for lines with no category ("ללא קטגוריה").
        let name: String?
        let symbolName: String
        let colorHex: String
        let monthlyTotal: Decimal
        let lines: [Line]
    }

    struct Line: Identifiable {
        let id: PersistentIdentifier
        /// The line's note, or its schedule when it has none — the category
        /// is already the row above it.
        let title: String
        /// The schedule, when it isn't already the title.
        let subtitle: String?
        /// One occurrence in this month: the month's own amount when it has
        /// one, the usual amount otherwise (a skipped month included, which
        /// the row strikes through).
        let amount: Decimal
        let currencyCode: String
        /// "~₪X חודשי" for a line that repeats more often than monthly: the
        /// month's total, its own when it has one.
        let averagedMonthly: Decimal?
        /// The month is skipped (`BudgetOccurrenceOverride.isSkipped`).
        let isSkipped: Bool
        /// The usual amount, when this month's differs from it.
        let usualAmount: Decimal?
    }

    /// A line that only begins after the month — a recurring line with a later
    /// start ("from March"), or a one-time line dated later. Income and
    /// expense alike; the editor lists them under "שינויים מתוכננים".
    struct UpcomingLine: Identifiable {
        let id: PersistentIdentifier
        let kind: TransactionKind
        let title: String
        /// The first month it applies.
        let startMonth: Int
        let startYear: Int
        let amount: Decimal
        let currencyCode: String
    }

    /// - Parameter now: a day in the month the editor shows. Only lines listed
    ///   in that month are grouped (a one-time line in its month, a recurring
    ///   one inside its start and end bounds), and the totals are what that
    ///   month plans — `plannedAmount(inMonth:year:)`, the dashboard card's
    ///   figure: a yearly bill counts in full in its month and not in the
    ///   others, a skipped month counts nothing, a month's own amount counts
    ///   instead of the usual one.
    init(
        items: [BudgetItem],
        preferredCurrency: String,
        fxSnapshot: FXRateSnapshot?,
        now: Date = .now,
        calendar: Calendar = CategoryBudgetStatus.calendar
    ) {
        var fxMissing = false
        let comps = calendar.dateComponents([.month, .year], from: now)
        let month = comps.month ?? 1
        let year = comps.year ?? 0
        /// What the line plans this month, in the preferred currency.
        func planned(_ item: BudgetItem) -> Decimal {
            let amount = item.plannedAmount(inMonth: month, year: year)
            guard amount != 0 else { return 0 }
            if item.currencyCode == preferredCurrency { return amount }
            guard let fxSnapshot,
                  let converted = CurrencyConverter.convert(
                      amount, from: item.currencyCode, to: preferredCurrency, using: fxSnapshot
                  )
            else {
                fxMissing = true
                return 0
            }
            return converted
        }

        var byBucket: [Bucket: [String: [(item: BudgetItem, monthly: Decimal)]]] = [:]
        for item in items where item.kind == .expense && item.isListed(inMonth: month, year: year) {
            let bucket: Bucket
            switch item.category?.nature {
            case .need: bucket = .needs
            case .want: bucket = .wants
            case .neutral, nil: bucket = .other
            }
            let key = item.category.map { "\($0.name)|\($0.natureRaw)" } ?? ""
            byBucket[bucket, default: [:]][key, default: []].append((item, planned(item)))
        }

        sections = Bucket.allCases.compactMap { bucket in
            guard let byCategory = byBucket[bucket] else { return nil }
            let groups = byCategory.map { key, entries in
                let category = entries.first?.item.category
                let lines = entries
                    .sorted { $0.monthly > $1.monthly }
                    .map { Self.line(for: $0.item, month: month, year: year) }
                return CategoryGroup(
                    id: key,
                    name: category?.name,
                    symbolName: category?.symbolName ?? "questionmark.circle",
                    colorHex: category?.colorHex ?? "#9E9E9E",
                    monthlyTotal: entries.reduce(0) { $0 + $1.monthly },
                    lines: lines
                )
            }
            .sorted { a, b in
                if a.monthlyTotal != b.monthlyTotal { return a.monthlyTotal > b.monthlyTotal }
                return (a.name ?? "").localizedStandardCompare(b.name ?? "") == .orderedAscending
            }
            return Section(bucket: bucket, monthlyTotal: groups.reduce(0) { $0 + $1.monthlyTotal }, groups: groups)
        }
        fxUnavailable = fxMissing
    }

    /// The lines that begin after the month containing `now`, soonest first.
    static func upcoming(
        items: [BudgetItem],
        after now: Date,
        calendar: Calendar = CategoryBudgetStatus.calendar
    ) -> [UpcomingLine] {
        let comps = calendar.dateComponents([.month, .year], from: now)
        let month = comps.month ?? 1
        let year = comps.year ?? 0
        return items
            .filter { $0.beginsAfter(month: month, year: year) }
            .compactMap { item -> UpcomingLine? in
                let start = item.isOneTime
                    ? (item.scheduleMonth, item.scheduleYear)
                    : (item.scheduleStartMonth, item.scheduleStartYear)
                guard let startMonth = start.0, let startYear = start.1 else { return nil }
                return UpcomingLine(
                    id: item.persistentModelID,
                    kind: item.kind,
                    title: item.displayTitle,
                    startMonth: startMonth,
                    startYear: startYear,
                    amount: item.plannedAmount,
                    currencyCode: item.currencyCode
                )
            }
            .sorted { ($0.startYear, $0.startMonth) < ($1.startYear, $1.startMonth) }
    }

    /// The group a line sits in — so the editor can open it after a save.
    func groupID(containing lineID: PersistentIdentifier) -> String? {
        for section in sections {
            for group in section.groups where group.lines.contains(where: { $0.id == lineID }) {
                return group.id
            }
        }
        return nil
    }

    private static func line(for item: BudgetItem, month: Int, year: Int) -> Line {
        let note = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let schedule = item.scheduleDescription
        let isAveraged = !item.isOneTime && item.recurrenceUnit.isAveraged
        let isSkipped = item.isSkipped(month: month, year: year)
        let isRepriced = !isSkipped && item.hasAmountOverride(month: month, year: year)
        let amount: Decimal = isAveraged || isSkipped || !isRepriced
            ? item.plannedAmount
            : item.occurrenceAmount(inMonth: month, year: year)
        return Line(
            id: item.persistentModelID,
            title: note.isEmpty ? schedule : note,
            subtitle: note.isEmpty ? nil : schedule,
            amount: amount,
            currencyCode: item.currencyCode,
            averagedMonthly: isAveraged
                ? (isRepriced ? item.plannedAmount(inMonth: month, year: year) : item.monthlyEquivalent)
                : nil,
            isSkipped: isSkipped,
            usualAmount: isRepriced ? item.usualMonthAmount : nil
        )
    }
}
