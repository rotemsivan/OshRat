import SwiftUI

/// Modal form for adding or editing a single income source during the
/// budget step. Mirrors `AccountEditorSheet`: the parent passes in a
/// draft, we mutate a local copy, and only call back through `onSave`
/// when the user confirms.
struct IncomeSourceEditorSheet: View {
    @State private var draft: IncomeSourceDraft
    private let isNew: Bool
    private let onSave: (IncomeSourceDraft, BudgetEditChoice?) -> Void
    private let onCancel: () -> Void
    /// The month the line was opened for, when it's an existing recurring
    /// line: the form then starts with the scope picker. `nil` (onboarding,
    /// a new line) edits the whole line.
    private let scopeContext: BudgetEditScopeContext?
    @State private var scope: BudgetEditScope
    @State private var monthOnly: BudgetMonthOnlyDraft
    /// Set by a save tapped with a required field empty; the empty fields
    /// then show `MissingFieldBadge`.
    @State private var showsMissingFields = false

    @Environment(\.dismiss) private var dismiss

    private let supportedCurrencies: [String] = ["ILS", "USD", "EUR", "GBP"]

    init(
        draft: IncomeSourceDraft,
        isNew: Bool,
        scopeContext: BudgetEditScopeContext? = nil,
        onSave: @escaping (IncomeSourceDraft, BudgetEditChoice?) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.scopeContext = scopeContext
        self._scope = State(initialValue: scopeContext?.defaultScope ?? .allMonths)
        self._monthOnly = State(initialValue: scopeContext?.monthOnly ?? .empty)
        self._draft = State(initialValue: draft)
        self.isNew = isNew
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var body: some View {
        NavigationStack {
            Form {
                if let scopeContext {
                    BudgetEditScopeSection(context: scopeContext, scope: $scope)
                }
                if let scopeContext, scope == .thisMonth {
                    BudgetMonthOnlySections(context: scopeContext, draft: $monthOnly, showsMissingFields: showsMissingFields)
                } else {
                    lineSections
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.Colors.background)
            .font(Theme.Typography.body)
            .navigationTitle(isNew ? Text("מקור הכנסה חדש") : Text("עריכת מקור הכנסה"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("ביטול") {
                        onCancel()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("שמירה") {
                        let isMissing = isMonthOnly
                            ? !BudgetMonthOnlySections.canSave(monthOnly)
                            : isNameEmpty
                        guard !isMissing else {
                            showsMissingFields = true
                            MissingFields.signalRefusedSave()
                            return
                        }
                        onSave(draft, choice)
                        dismiss()
                    }
                    // A start after the end isn't a missing field: it stays
                    // disabled, and the schedule section's footer says why.
                    .disabled(!isMonthOnly && draft.schedule.hasInvalidRange)
                }
            }
        }
        .tint(Theme.Colors.accent)
    }

    private var isMonthOnly: Bool {
        scopeContext != nil && scope == .thisMonth
    }

    private var choice: BudgetEditChoice? {
        scopeContext.map {
            BudgetEditChoice(scope: scope, month: $0.month, year: $0.year, monthOnly: monthOnly)
        }
    }

    /// The whole line's fields: every scope but "only this month".
    @ViewBuilder
    private var lineSections: some View {
        Section {
            HebrewTextField("שם מקור ההכנסה", text: $draft.name, submitLabel: .next)
                .missingFieldBadge(showsMissingFields && isNameEmpty)
        } footer: {
            Text("למשל: משכורת, עבודה צדדית, השכרת דירה.")
        }

        Section {
            // Same big amount + inline currency field used across
            // the app's money inputs. Row background cleared so only
            // the field's own card shows.
            BigAmountField(
                value: $draft.plannedAmount,
                currencyCode: $draft.currencyCode,
                supportedCurrencies: supportedCurrencies
            )
            .listRowBackground(Color.clear)
        } header: {
            Text("סכום מתוכנן")
        } footer: {
            Text("הסכום הצפוי. אם הוא משתנה — רשמו ממוצע משוער ועדכנו בעתיד.")
        }

        // Income doesn't use the averaged sub-monthly cadences (a
        // salary doesn't arrive "every few days"), so we hide them and
        // offer only monthly / every-N-months / yearly / one-off.
        BudgetScheduleSection(
            schedule: $draft.schedule,
            allowsSubMonthlyCadence: false,
            currencyCode: draft.currencyCode,
            plannedAmount: draft.plannedAmount
        )
    }

    private var isNameEmpty: Bool {
        draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

#Preview {
    IncomeSourceEditorSheet(
        draft: IncomeSourceDraft(),
        isNew: true,
        onSave: { _, _ in },
        onCancel: {}
    )
}
