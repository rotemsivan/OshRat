import SwiftUI
import SwiftData

/// Post-onboarding budget editor. Lets the user revisit every budget
/// line they entered during the wizard — add new ones, tweak amounts,
/// fix categories, delete what no longer applies. Reachable from the
/// pencil button on `BudgetVsActualCard`.
///
/// A single `List`: income first, then the expenses nested the way a budget
/// is read — צרכים / מותרות / אחר, each category a collapsible group (closed
/// to start, so the list is short at a glance) with its monthly total, and
/// its lines inside (`BudgetLineGroups`). Rows are tap-to-edit and
/// swipe-to-delete, and each section ends with a "+ הוסף" button. Editing reuses the same per-line
/// sheets as onboarding (`IncomeSourceEditorSheet`,
/// `PlannedExpenseEditorSheet`) so behavior is identical between the
/// two entry points — including validation rules like "income needs a
/// name" and "expense needs a category".
///
/// Unlike the wizard, this sheet writes straight to SwiftData rather
/// than through draft structs: there's no "finish" step to commit
/// against, and every save here is a discrete user action.
struct BudgetEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \BudgetItem.name) private var budgetItems: [BudgetItem]
    @Query(sort: \Category.name) private var categories: [Category]
    @Query(sort: \UserProfile.createdAt) private var profiles: [UserProfile]
    @Query(sort: \FXRateSnapshot.fetchedAt, order: .reverse) private var fxSnapshots: [FXRateSnapshot]

    /// Selected income line being edited (or a fresh draft when adding).
    /// `pendingIncomeItem` tracks the SwiftData row the draft maps back
    /// to — nil means "new line, insert on save".
    @State private var editingIncome: BudgetLineEditRequest<IncomeSourceDraft>?
    @State private var pendingIncomeItem: BudgetItem?

    @State private var editingExpense: BudgetLineEditRequest<PlannedExpenseDraft>?
    @State private var pendingExpenseItem: BudgetItem?

    /// The category groups the user has opened (`BudgetLineGroups.CategoryGroup.id`).
    /// Empty to start: every category closed.
    @State private var expandedCategories: Set<String> = []

    /// Opened from the widget's "פריט תקציב" button: start by asking what
    /// kind of line to add, instead of showing the list and leaving the user
    /// to find the right "+".
    let startsAdding: Bool
    @State private var isChoosingNewLine = false

    /// First day of the month on screen (Gregorian, like the lines' months).
    /// Lines and totals are that month's; editing a recurring line asks how
    /// far from it the change reaches.
    @State private var displayedMonth: Date

    /// - Parameter month: any day in the month to open on — the dashboard
    ///   passes the month its budget card is showing.
    init(startsAdding: Bool = false, month: Date = .now) {
        self.startsAdding = startsAdding
        self._displayedMonth = State(initialValue: Self.startOfMonth(month))
    }

    private static var calendar: Calendar { CategoryBudgetStatus.calendar }

    private static func startOfMonth(_ date: Date) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? date
    }

    var body: some View {
        NavigationStack {
            List {
                monthHeader
                incomeSection
                expenseSections
                upcomingSection
            }
            .scrollContentBackground(.hidden)
            .background(Theme.Colors.background)
            .font(Theme.Typography.body)
            .navigationTitle(Text("עריכת התקציב"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("סיום") { dismiss() }
                }
            }
            // A dialog rather than a `Menu`: no button summoned this, so
            // there's nothing for a menu to hang from, and at the bottom of
            // the screen the choice sits where the thumb already is.
            .confirmationDialog(Text("מה להוסיף לתקציב?"), isPresented: $isChoosingNewLine, titleVisibility: .visible) {
                Button("הוצאה מתוכננת") { startNewExpense() }
                Button("מקור הכנסה") { startNewIncome() }
            }
            .task {
                guard startsAdding else { return }
                // Let the sheet finish rising: a dialog raised while its
                // presenter is still animating in is dropped.
                try? await Task.sleep(for: .milliseconds(450))
                isChoosingNewLine = true
            }
            .sheet(item: $editingIncome) { request in
                IncomeSourceEditorSheet(
                    draft: request.draft,
                    isNew: pendingIncomeItem == nil,
                    scopeContext: request.scopeContext,
                    onSave: { saved, choice in saveIncome(saved, choice: choice) },
                    onCancel: {}
                )
            }
            .sheet(item: $editingExpense) { request in
                PlannedExpenseEditorSheet(
                    categories: categories,
                    draft: request.draft,
                    isNew: pendingExpenseItem == nil,
                    scopeContext: request.scopeContext,
                    onSave: { saved, choice in saveExpense(saved, choice: choice) },
                    onCancel: {}
                )
            }
        }
        .tint(Theme.Colors.accent)
    }

    // MARK: - Sections

    /// "התקציב של דצמבר 2026" between the two arrows. Under right-to-left the
    /// earlier month sits on the right (`chevron.backward` mirrors to point
    /// right), so going back in time reads the way Hebrew does.
    private var monthHeader: some View {
        Section {
            HStack {
                Button {
                    shiftMonth(by: -1)
                } label: {
                    Label("החודש הקודם", systemImage: "chevron.backward")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                }
                Spacer()
                Text("התקציב של \(monthTitle)")
                    .font(Theme.Typography.amount)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    shiftMonth(by: 1)
                } label: {
                    Label("החודש הבא", systemImage: "chevron.forward")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            .buttonStyle(.borderless)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }

    /// Lines that begin after the month on screen — a raise from March, a
    /// lease from next year, a one-off later on — each with the month it
    /// starts. Tapping one jumps there, where it can be edited.
    @ViewBuilder
    private var upcomingSection: some View {
        let upcoming = BudgetLineGroups.upcoming(items: budgetItems, after: displayedMonth)
        if !upcoming.isEmpty {
            Section {
                ForEach(upcoming) { line in
                    Button {
                        jump(toMonth: line.startMonth, year: line.startYear)
                    } label: {
                        UpcomingLineRow(line: line)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("מעבר לחודש שבו הוא מתחיל"))
                }
            } header: {
                Text("שינויים מתוכננים")
            }
        }
    }

    private var incomeSection: some View {
        Section {
            if incomeItems.isEmpty {
                Text("עדיין לא הוגדרה הכנסה.")
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.Colors.textSecondary)
            } else {
                ForEach(incomeItems) { item in
                    Button {
                        pendingIncomeItem = item
                        editingIncome = BudgetLineEditRequest(draft: IncomeSourceDraft(from: item), scopeContext: makeScopeContext(for: item))
                    } label: {
                        IncomeItemRow(item: item, month: displayedMonthNumber, year: displayedYear)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("הקש לעריכה"))
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        // Trash icon + full swipe to delete — the same
                        // delete gesture used across the accounts and
                        // transactions lists.
                        Button(role: .destructive) {
                            deleteIncome(item)
                        } label: {
                            Image(systemName: "trash")
                        }.tint(.red)
                        .accessibilityLabel(Text("מחיקה"))
                    }
                }
            }

            Button {
                startNewIncome()
            } label: {
                Label("הוספת מקור הכנסה", systemImage: "plus.circle.fill")
                    .foregroundStyle(Theme.Colors.accent)
            }
        } header: {
            Text("הכנסות")
        }
    }

    /// One section per bucket (needs, wants, other), each category a
    /// collapsible group. Drawn from value snapshots: a deleted line is gone
    /// from the store at once, while its row is still animating out.
    @ViewBuilder
    private var expenseSections: some View {
        let groups = expenseGroups
        if groups.sections.isEmpty {
            Section {
                Text("עדיין לא הוגדרו הוצאות מתוכננות.")
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.Colors.textSecondary)
                addExpenseButton
            } header: {
                Text("הוצאות מתוכננות")
            }
        } else {
            ForEach(groups.sections) { section in
                Section {
                    ForEach(section.groups) { group in
                        DisclosureGroup(isExpanded: expansion(of: group.id)) {
                            ForEach(group.lines) { line in
                                expenseLineRow(line)
                            }
                        } label: {
                            CategoryGroupLabel(group: group, currencyCode: preferredCurrencyCode)
                        }
                    }
                    // The add button closes the last section, as it did the
                    // single expenses section before.
                    if section.id == groups.sections.last?.id {
                        addExpenseButton
                    }
                } header: {
                    BucketHeader(bucket: section.bucket, total: section.monthlyTotal, currencyCode: preferredCurrencyCode)
                } footer: {
                    if section.id == groups.sections.last?.id, groups.fxUnavailable {
                        Text("חלק מהסכומים לא נספרו — אין שער חליפין עדכני.")
                    }
                }
            }
        }
    }

    private func expenseLineRow(_ line: BudgetLineGroups.Line) -> some View {
        Button {
            guard let item = budgetItem(line.id) else { return }
            pendingExpenseItem = item
            editingExpense = BudgetLineEditRequest(draft: PlannedExpenseDraft(from: item), scopeContext: makeScopeContext(for: item))
        } label: {
            ExpenseLineRow(line: line)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("הקש לעריכה"))
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                if let item = budgetItem(line.id) { deleteExpense(item) }
            } label: {
                Image(systemName: "trash")
            }.tint(.red)
            .accessibilityLabel(Text("מחיקה"))
        }
    }

    private var addExpenseButton: some View {
        Button {
            startNewExpense()
        } label: {
            Label("הוספת הוצאה מתוכננת", systemImage: "plus.circle.fill")
                .foregroundStyle(Theme.Colors.accent)
        }
    }

    private func startNewIncome() {
        pendingIncomeItem = nil
        editingIncome = BudgetLineEditRequest(draft: IncomeSourceDraft(currencyCode: preferredCurrencyCode, schedule: newLineSchedule))
    }

    private func startNewExpense() {
        pendingExpenseItem = nil
        editingExpense = BudgetLineEditRequest(draft: PlannedExpenseDraft(currencyCode: preferredCurrencyCode, schedule: newLineSchedule))
    }

    /// A line added while a later month is on screen starts in that month:
    /// that's why the user went there. On the current month or an earlier
    /// one it runs as lines always have.
    private var newLineSchedule: BudgetSchedule {
        var schedule = BudgetSchedule()
        if displayedMonth > Self.startOfMonth(.now) {
            schedule.hasStartDate = true
            schedule.startDate = displayedMonth
            // A one-off defaults to the shown month too, should it become one.
            schedule.oneTimeDate = displayedMonth
        }
        return schedule
    }

    /// The scope picker is offered for recurring lines only; a one-time line
    /// has one month to begin with.
    private func makeScopeContext(for item: BudgetItem) -> BudgetEditScopeContext? {
        guard !item.isOneTime else { return nil }
        return BudgetEditScopeContext(item: item, month: displayedMonthNumber, year: displayedYear)
    }

    private func shiftMonth(by months: Int) {
        guard let moved = Self.calendar.date(byAdding: .month, value: months, to: displayedMonth) else { return }
        displayedMonth = Self.startOfMonth(moved)
    }

    private func jump(toMonth month: Int, year: Int) {
        guard let date = Self.calendar.date(from: DateComponents(year: year, month: month, day: 1)) else { return }
        withAnimation { displayedMonth = date }
    }

    private func expansion(of groupID: String) -> Binding<Bool> {
        Binding(
            get: { expandedCategories.contains(groupID) },
            set: { isOpen in
                if isOpen { expandedCategories.insert(groupID) } else { expandedCategories.remove(groupID) }
            }
        )
    }

    // MARK: - Derived data

    private var displayedMonthNumber: Int { Self.calendar.component(.month, from: displayedMonth) }
    private var displayedYear: Int { Self.calendar.component(.year, from: displayedMonth) }

    /// "דצמבר 2026".
    private var monthTitle: String {
        "\(BudgetSchedule.hebrewMonthName(displayedMonthNumber)) \(String(displayedYear))"
    }

    /// The income lines that run in the month on screen.
    private var incomeItems: [BudgetItem] {
        budgetItems.filter {
            $0.kind == .income && $0.isListed(inMonth: displayedMonthNumber, year: displayedYear)
        }
    }

    private var expenseGroups: BudgetLineGroups {
        BudgetLineGroups(
            items: budgetItems,
            preferredCurrency: preferredCurrencyCode,
            fxSnapshot: fxSnapshots.first,
            now: displayedMonth
        )
    }

    /// The live model behind a snapshot row, looked up only when acting on it.
    private func budgetItem(_ id: PersistentIdentifier) -> BudgetItem? {
        budgetItems.first { $0.persistentModelID == id }
    }

    private var preferredCurrencyCode: String {
        profiles.first?.preferredCurrencyCode ?? "ILS"
    }

    // MARK: - Persistence

    /// Saved through `BudgetLineEditing`, shared with the calendar: inside
    /// `BudgetCommitmentService.change`, and as far as the editor's scope
    /// reaches (only this month, from it on, or every month).
    private func saveIncome(_ draft: IncomeSourceDraft, choice: BudgetEditChoice?) {
        BudgetLineEditing.save(existing: pendingIncomeItem, kind: .income, choice: choice, in: modelContext) {
            draft.apply(to: $0)
        }
        pendingIncomeItem = nil
    }

    private func saveExpense(_ draft: PlannedExpenseDraft, choice: BudgetEditChoice?) {
        let saved = BudgetLineEditing.save(existing: pendingExpenseItem, kind: .expense, choice: choice, in: modelContext) {
            draft.apply(to: $0)
        }
        pendingExpenseItem = nil
        // Open the line's category, so a new line — or one moved to another
        // category — is in view where it landed rather than in a closed group.
        if let groupID = BudgetLineGroups(
            items: [saved], preferredCurrency: preferredCurrencyCode, fxSnapshot: nil, now: displayedMonth
        ).groupID(containing: saved.persistentModelID) {
            expandedCategories.insert(groupID)
        }
    }

    private func deleteIncome(_ item: BudgetItem) {
        withAnimation {
            BudgetCommitmentService.change(in: modelContext) {
                modelContext.delete(item)
                // A deleted line changes the month's plan; the budget
                // achievements need to know even though the row is gone.
                ProgressService.recordBudgetLineDeleted(in: modelContext)
            }
        }
    }

    private func deleteExpense(_ item: BudgetItem) {
        withAnimation {
            BudgetCommitmentService.change(in: modelContext) {
                modelContext.delete(item)
                // A deleted line changes the month's plan; the budget
                // achievements need to know even though the row is gone.
                ProgressService.recordBudgetLineDeleted(in: modelContext)
            }
        }
    }
}

// MARK: - Rows

/// Income line row — green dot + name on the leading edge, the month's
/// amount on the trailing edge. Mirrors `IncomeDraftRow` in `BudgetStepView`
/// so the two surfaces read the same. A skipped month is struck through, and
/// a month with its own amount shows the usual one struck through under it,
/// as the calendar's day rows do.
private struct IncomeItemRow: View {
    let item: BudgetItem
    let month: Int
    let year: Int

    var body: some View {
        let isSkipped = item.isSkipped(month: month, year: year)
        let isRepriced = !isSkipped && item.hasAmountOverride(month: month, year: year)
        HStack(spacing: Theme.Spacing.sm) {
            Circle()
                .fill(Theme.Colors.income)
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name.isEmpty ? "ללא שם" : item.name)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .strikethrough(isSkipped)
                if let status = statusLine(isSkipped: isSkipped, isRepriced: isRepriced) {
                    Text(status)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            Spacer()
            MonthAmountColumn(
                amount: isRepriced ? item.occurrenceAmount(inMonth: month, year: year) : item.plannedAmount,
                usualAmount: isRepriced ? item.plannedAmount : nil,
                isSkipped: isSkipped,
                currencyCode: item.currencyCode
            )
        }
    }

    /// The month's mark, then the cadence when it's something other than a
    /// plain "every month" line (common salaries stay quiet).
    private func statusLine(isSkipped: Bool, isRepriced: Bool) -> String? {
        let mark: String? = isSkipped
            ? String(localized: "דילוג בחודש זה")
            : isRepriced ? String(localized: "שונה לחודש זה") : nil
        let schedule = item.hasNoteworthySchedule ? item.scheduleDescription : nil
        let parts = [mark, schedule].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// The amount column shared by the editor's rows: the month's amount, struck
/// through when the month is skipped, with the usual amount struck through
/// under it when the month has its own.
private struct MonthAmountColumn: View {
    let amount: Decimal
    let usualAmount: Decimal?
    let isSkipped: Bool
    let currencyCode: String

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(amount.formatted(.currency(code: currencyCode)))
                .font(Theme.Typography.amount)
                .foregroundStyle(isSkipped ? Theme.Colors.textSecondary : Theme.Colors.textPrimary)
                .strikethrough(isSkipped)
                .monospacedDigit()
            if let usualAmount {
                Text(usualAmount.formatted(.currency(code: currencyCode)))
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .strikethrough()
                    .monospacedDigit()
                    .accessibilityLabel(Text("במקום \(usualAmount.formatted(.currency(code: currencyCode)))"))
            }
        }
    }
}

/// A line that hasn't begun by the month on screen: what it is, the month it
/// starts ("החל ממרץ 2027"), and its amount.
private struct UpcomingLineRow: View {
    let line: BudgetLineGroups.UpcomingLine

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Circle()
                .fill(line.kind == .income ? Theme.Colors.income : Theme.Colors.expense)
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(line.title)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text("החל מ\(BudgetSchedule.hebrewMonthName(line.startMonth)) \(String(line.startYear))")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            Spacer()
            Text(line.amount.formatted(.currency(code: line.currencyCode)))
                .font(Theme.Typography.amount)
                .foregroundStyle(Theme.Colors.textPrimary)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// A bucket's header: its name, and its monthly total on the trailing edge.
private struct BucketHeader: View {
    let bucket: BudgetLineGroups.Bucket
    let total: Decimal
    let currencyCode: String

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            if total > 0 {
                Text("\(total.formatted(.currency(code: currencyCode).precision(.fractionLength(0)))) לחודש")
                    .monospacedDigit()
            }
        }
    }

    private var title: LocalizedStringKey {
        switch bucket {
        case .needs: return "צרכים"
        case .wants: return "מותרות"
        case .other: return "אחר"
        }
    }
}

/// A category's row: its glyph in its colour, name, how many lines, and the
/// monthly total. The `DisclosureGroup` around it adds the chevron.
private struct CategoryGroupLabel: View {
    let group: BudgetLineGroups.CategoryGroup
    let currencyCode: String

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: group.symbolName)
                .foregroundStyle(Color(hex: group.colorHex))
                .frame(width: 28)
            Text(group.name ?? String(localized: "ללא קטגוריה"))
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Colors.textPrimary)
            // A badge rather than "· N": a separator glyph beside a number
            // lands on the wrong side of it in right-to-left text.
            Text(group.lines.count, format: .number)
                .font(Theme.Typography.caption.weight(.semibold))
                .foregroundStyle(Theme.Colors.textSecondary)
                .monospacedDigit()
                .padding(.horizontal, 7)
                .padding(.vertical, 1)
                .background(Capsule().fill(Theme.Colors.separator))
                .accessibilityLabel(Text("\(group.lines.count) פריטים"))
            Spacer()
            if group.monthlyTotal > 0 {
                Text(group.monthlyTotal.formatted(.currency(code: currencyCode).precision(.fractionLength(0))))
                    .font(Theme.Typography.amount)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One budget line inside its category: its note (or schedule), the schedule
/// underneath, and the month's amount with a monthly figure for sub-monthly
/// cadences. Marks a skipped month or one with its own amount, as the
/// calendar's day rows do.
private struct ExpenseLineRow: View {
    let line: BudgetLineGroups.Line

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(line.title)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .strikethrough(line.isSkipped)
                if let status {
                    Text(status)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                MonthAmountColumn(
                    amount: line.amount,
                    usualAmount: line.averagedMonthly == nil ? line.usualAmount : nil,
                    isSkipped: line.isSkipped,
                    currencyCode: line.currencyCode
                )
                if let monthly = line.averagedMonthly {
                    Text("~\(monthly.formatted(.currency(code: line.currencyCode))) חודשי")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .strikethrough(line.isSkipped)
                        .monospacedDigit()
                }
            }
        }
    }

    private var status: String? {
        let mark: String? = line.isSkipped
            ? String(localized: "דילוג בחודש זה")
            : line.usualAmount != nil ? String(localized: "שונה לחודש זה") : nil
        let parts = [mark, line.subtitle].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

#Preview {
    BudgetEditorSheet()
        .modelContainer(
            for: [
                UserProfile.self, Account.self, Holding.self, Category.self,
                Transaction.self, TransactionAttachment.self, BudgetItem.self, Goal.self, FXRateSnapshot.self
            ],
            inMemory: true
        )
}
