import SwiftUI

/// The month a line's editor was opened for, and what "only this month"
/// starts from. Given only for an existing recurring line opened from a
/// particular month (the budget editor's month, or a calendar row); without
/// it the editor edits the whole line, as onboarding does.
struct BudgetEditScopeContext: Hashable {
    let month: Int
    let year: Int
    /// Whether the line ran before this month, so "from this month on" means
    /// something other than "all months" (`BudgetLineSplitter.canSplit`).
    let allowsFromThisMonth: Bool
    let monthOnly: BudgetMonthOnlyDraft
    let currencyCode: String

    @MainActor
    init(item: BudgetItem, month: Int, year: Int) {
        self.month = month
        self.year = year
        allowsFromThisMonth = BudgetLineSplitter.canSplit(item, month: month, year: year)
        monthOnly = BudgetMonthOnlyDraft(item: item, month: month, year: year)
        currencyCode = item.currencyCode
    }

    /// The editor's starting choice. "From this month on" when there's an
    /// earlier month to keep: it's the common reason to edit (a raise, a new
    /// price), and it never rewrites a month that has already been planned.
    var defaultScope: BudgetEditScope {
        allowsFromThisMonth ? .fromThisMonth : .allMonths
    }

    var scopes: [BudgetEditScope] {
        allowsFromThisMonth ? [.thisMonth, .fromThisMonth, .allMonths] : [.thisMonth, .allMonths]
    }

    /// "דצמבר", or "דצמבר 2027" outside the current year.
    var monthName: String {
        let name = BudgetSchedule.hebrewMonthName(month)
        let currentYear = CategoryBudgetStatus.calendar.component(.year, from: .now)
        return year == currentYear ? name : "\(name) \(String(year))"
    }
}

/// A line editor to open: its draft, and the month it was opened for when the
/// scope picker applies. One value, presented with `sheet(item:)`, so the
/// context can't arrive a render after the draft: a separate `@State` set in
/// the same tap reached the editor too late, and its scope started from
/// "every month".
struct BudgetLineEditRequest<Draft: Identifiable>: Identifiable {
    let draft: Draft
    var scopeContext: BudgetEditScopeContext? = nil
    var id: Draft.ID { draft.id }
}

/// What the editor hands back with its draft: how far the save reaches, and
/// the month's own values for "only this month".
struct BudgetEditChoice {
    let scope: BudgetEditScope
    let month: Int
    let year: Int
    let monthOnly: BudgetMonthOnlyDraft
}

/// The scope picker at the top of a line's editor: "רק בדצמבר" / "מדצמבר
/// והלאה" / "כל החודשים". In the form rather than asked on save, so the
/// choice is in view before anything is typed, and the form below it reshapes
/// to match (only this month shows just the month's own fields).
struct BudgetEditScopeSection: View {
    let context: BudgetEditScopeContext
    @Binding var scope: BudgetEditScope

    var body: some View {
        Section {
            Picker(selection: $scope) {
                ForEach(context.scopes, id: \.self) { option in
                    Text(label(for: option)).tag(option)
                }
            } label: {
                Text("על אילו חודשים")
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("על אילו חודשים")
        } footer: {
            Text(footer)
        }
    }

    private func label(for option: BudgetEditScope) -> String {
        switch option {
        case .thisMonth: return "רק ב\(context.monthName)"
        case .fromThisMonth: return "מ\(context.monthName) והלאה"
        case .allMonths: return "כל החודשים"
        }
    }

    private var footer: String {
        switch scope {
        case .thisMonth:
            return "שאר החודשים לא משתנים."
        case .fromThisMonth:
            return "החודשים שלפני \(context.monthName) נשארים כמו שתוכננו."
        case .allMonths:
            return context.allowsFromThisMonth
                ? "משנה גם את החודשים שעברו בגרפים ובייצוא. הישגים שכבר נקבעו לא משתנים."
                : "משנה את הפריט כולו."
        }
    }
}

/// "Only this month": the month's amount, a skip switch, and — for a line
/// pinned to a day — the month's day. The rest of the line's form is hidden
/// while this scope is picked.
struct BudgetMonthOnlySections: View {
    let context: BudgetEditScopeContext
    @Binding var draft: BudgetMonthOnlyDraft
    let showsMissingFields: Bool

    /// `BigAmountField` binds a currency; this one is fixed to the line's.
    @State private var currencyCode: String

    init(context: BudgetEditScopeContext, draft: Binding<BudgetMonthOnlyDraft>, showsMissingFields: Bool) {
        self.context = context
        self._draft = draft
        self.showsMissingFields = showsMissingFields
        self._currencyCode = State(initialValue: context.currencyCode)
    }

    var body: some View {
        Section {
            Toggle("דילוג החודש", isOn: $draft.isSkipped)
        } footer: {
            Text("בחודש שמדלגים עליו לא מתוכנן כלום ולא מגיעה תזכורת.")
        }

        if !draft.isSkipped {
            Section {
                BigAmountField(
                    value: $draft.amount,
                    currencyCode: $currencyCode,
                    supportedCurrencies: [context.currencyCode],
                    isCurrencyLocked: true
                )
                .listRowBackground(Color.clear)
            } header: {
                Text(draft.isMonthTotal ? "הסכום הכולל ב\(context.monthName)" : "הסכום ב\(context.monthName)")
                    .missingFieldBadge(showsMissingFields && draft.amount <= 0)
            } footer: {
                Text("הסכום הרגיל: \(draft.usualAmount.formatted(.currency(code: context.currencyCode)))")
            }

            if let usualDay = draft.usualDay {
                Section {
                    Picker("יום בחודש", selection: $draft.day) {
                        ForEach(1...31, id: \.self) { day in
                            Text(day, format: .number).tag(day)
                        }
                    }
                    .pickerStyle(.menu)
                } footer: {
                    Text("היום הרגיל: \(usualDay) בחודש")
                }
            }
        }
    }

    /// Whether the month-only form can be saved: a skipped month needs
    /// nothing else; otherwise the amount must be above zero (skipping is how
    /// a month says "nothing").
    static func canSave(_ draft: BudgetMonthOnlyDraft) -> Bool {
        draft.isSkipped || draft.amount > 0
    }
}
