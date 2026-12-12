import SwiftUI

/// Gives one month of a recurring budget line an amount of its own — "rent is
/// ₪4,300 in March" — leaving every other month at the usual amount. Opened
/// from a calendar day row's "שינוי סכום לחודש זה".
///
/// Works on values only (`OccurrenceAmountRequest`) and hands the amount back;
/// the calendar writes it through `BudgetCommitmentService.change`.
struct OccurrenceAmountSheet: View {
    let request: OccurrenceAmountRequest
    let onSave: (Decimal) -> Void

    @State private var amount: Decimal
    @State private var currencyCode: String
    /// Set by a save tapped with no amount; the field then shows "חובה".
    @State private var showsMissingFields = false
    @Environment(\.dismiss) private var dismiss

    init(request: OccurrenceAmountRequest, onSave: @escaping (Decimal) -> Void) {
        self.request = request
        self.onSave = onSave
        _amount = State(initialValue: request.currentAmount)
        _currencyCode = State(initialValue: request.currencyCode)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // The line's currency is fixed: a month can't be planned
                    // in another one.
                    BigAmountField(
                        value: $amount,
                        currencyCode: $currencyCode,
                        supportedCurrencies: [request.currencyCode],
                        isCurrencyLocked: true
                    )
                    .listRowBackground(Color.clear)
                } header: {
                    Text("הסכום ב\(request.monthLabel)")
                        .missingFieldBadge(showsMissingFields && amount <= 0)
                } footer: {
                    Text("הסכום הרגיל: \(request.usualAmount.formatted(.currency(code: request.currencyCode))). שאר החודשים לא משתנים. אם הפריט לא קורה החודש, אפשר לדלג עליו.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.Colors.background)
            .font(Theme.Typography.body)
            .navigationTitle(Text(request.title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("ביטול") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("שמירה") {
                        // Zero isn't an amount here; skipping the month is its
                        // own action, so the plan says which one was meant.
                        guard amount > 0 else {
                            showsMissingFields = true
                            MissingFields.signalRefusedSave()
                            return
                        }
                        onSave(amount)
                        dismiss()
                    }
                }
            }
        }
        .tint(Theme.Colors.accent)
        .presentationDetents([.medium])
    }
}
