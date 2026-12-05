import Foundation

/// The URLs the widget opens and the app answers. They're defined once, here,
/// and compiled into both targets, so the two can't drift apart.
///
///     oshrat://new-transaction                 the sheet, as the "+" opens it
///     oshrat://new-transaction?kind=expense    …already set to an expense
///     oshrat://new-transaction?kind=income     …already set to income
///     oshrat://new-budget-item                 the budget editor, asking what to add
///     oshrat://calendar                        the budget calendar (today's reminders)
///
/// The scheme comes from the build (`APP_URL_SCHEME`, surfaced through each
/// target's Info.plist as `OshRatURLScheme`). The dev and release apps each
/// own one, so a widget always opens the app it shipped with, never
/// whichever app iOS picks for a shared scheme.
nonisolated enum DeepLink {
    /// Where a link leads.
    enum Destination: Hashable, Sendable {
        /// `kind` pre-selects the sheet's income / expense switch; `nil`
        /// leaves it at the sheet's own default.
        case newTransaction(kind: TransactionDirection?)
        case newBudgetItem
        case calendar
    }

    /// Income or expense, from the link's `kind=` query item. It's a type of
    /// its own because the widget doesn't compile the app's `TransactionKind`.
    enum TransactionDirection: String, Sendable {
        case income, expense
    }

    static var scheme: String {
        Bundle.main.object(forInfoDictionaryKey: "OshRatURLScheme") as? String ?? "oshrat"
    }

    private static let newTransactionHost = "new-transaction"
    private static let newBudgetItemHost = "new-budget-item"
    private static let calendarHost = "calendar"
    private static let kindItem = "kind"

    static func url(for destination: Destination) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        switch destination {
        case .newTransaction(let kind):
            components.host = newTransactionHost
            if let kind {
                components.queryItems = [URLQueryItem(name: kindItem, value: kind.rawValue)]
            }
        case .newBudgetItem:
            components.host = newBudgetItemHost
        case .calendar:
            components.host = calendarHost
        }
        return components.url
    }

    /// Where `url` leads, or `nil` if it isn't one of this app's links.
    static func destination(of url: URL) -> Destination? {
        guard url.scheme == scheme else { return nil }
        switch url.host() {
        case newTransactionHost:
            let kind = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?
                .first { $0.name == kindItem }?
                .value
                .flatMap { TransactionDirection(rawValue: $0) }
            return .newTransaction(kind: kind)
        case newBudgetItemHost:
            return .newBudgetItem
        case calendarHost:
            return .calendar
        default:
            return nil
        }
    }
}
