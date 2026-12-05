import SwiftUI

/// The three things the widget lets you start. Each one is a link into the
/// app, which opens the matching sheet.
enum WidgetAction: CaseIterable, Identifiable {
    case expense, income, budgetItem

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .expense: return "הוצאה"
        case .income: return "הכנסה"
        case .budgetItem: return "פריט תקציב"
        }
    }

    /// For a row too narrow for `title` (the medium widget's three buttons).
    var shortTitle: LocalizedStringKey {
        switch self {
        case .budgetItem: return "תקציב"
        default: return title
        }
    }

    /// What VoiceOver says. The short title alone is ambiguous out of
    /// context: "הכנסה" could be a figure.
    var accessibilityTitle: LocalizedStringKey {
        switch self {
        case .expense: return "רישום הוצאה"
        case .income: return "רישום הכנסה"
        case .budgetItem: return "הוספת פריט לתקציב"
        }
    }

    var symbolName: String {
        switch self {
        case .expense: return "minus"
        case .income: return "plus"
        case .budgetItem: return "calendar.badge.plus"
        }
    }

    var tint: Color {
        switch self {
        case .expense: return WidgetPalette.expense
        case .income: return WidgetPalette.income
        case .budgetItem: return WidgetPalette.accent
        }
    }

    var url: URL? {
        switch self {
        case .expense: return DeepLink.url(for: .newTransaction(kind: .expense))
        case .income: return DeepLink.url(for: .newTransaction(kind: .income))
        case .budgetItem: return DeepLink.url(for: .newBudgetItem)
        }
    }
}
