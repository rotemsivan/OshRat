import Foundation
import SwiftData

/// Saving a budget line from its editor — shared by the budget editor and the
/// calendar, which open the same editors and must save them the same way.
///
/// Every save goes through `BudgetCommitmentService.change`, so this month's
/// plan is written down before it and can only tighten after it (the budget
/// achievements judge the month against that). Inside it the scope decides
/// what's written: a new line, the month's override (only this month), a
/// split (from this month on), or the line itself (all months).
@MainActor
enum BudgetLineEditing {

    /// Saves an editor's draft. `apply` writes the draft onto a line (the
    /// draft's own `apply(to:)`).
    ///
    /// - Returns: the row now holding the edit — the new line, `existing`, or
    ///   the piece a split created — so the caller can bring it into view.
    @discardableResult
    static func save(
        existing: BudgetItem?,
        kind: TransactionKind,
        choice: BudgetEditChoice?,
        in context: ModelContext,
        apply: (BudgetItem) -> Void
    ) -> BudgetItem {
        // A new line is built here but inserted inside `change`, after the
        // month's plan has been written down.
        var saved = existing ?? BudgetItem(kind: kind)
        BudgetCommitmentService.change(in: context) {
            guard let existing else {
                apply(saved)
                context.insert(saved)
                return
            }
            guard let choice else {
                apply(existing)
                return
            }
            if choice.scope == .thisMonth {
                choice.monthOnly.apply(to: existing, month: choice.month, year: choice.year, in: context)
            } else {
                saved = BudgetLineSplitter.edit(
                    existing,
                    scope: choice.scope,
                    month: choice.month,
                    year: choice.year,
                    in: context,
                    apply: apply
                )
            }
        }
        return saved
    }
}
