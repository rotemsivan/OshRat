import AppIntents
import SwiftUI
import WidgetKit

/// A button for Control Center, the Lock Screen's bottom corners and the
/// Action button: one tap opens the app on a new expense (or income, or a
/// budget line: the user picks when they place it).
///
/// It's a control, not a widget, because those three places only take
/// controls (`ControlWidget`, iOS 18+). It opens the app through the same
/// `DeepLink` URLs as the rat widget's buttons, so `ContentView` and
/// `HomeView` handle it with no new code: the login is skipped and the sheet
/// opens once the screen is free.
struct QuickAddControl: ControlWidget {
    /// Stable: the system stores a placed control by this kind. The dev and
    /// release apps have different bundle IDs, so they don't collide.
    static let kind = "QuickAddControl"

    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(
            kind: Self.kind,
            intent: QuickAddControlConfiguration.self
        ) { configuration in
            ControlWidgetButton(action: OpenQuickAddIntent(action: configuration.action)) {
                Label(configuration.action.controlTitle, systemImage: configuration.action.controlSymbol)
            }
        }
        .displayName("רישום מהיר")
        .description("פותח את עכבר עו״ש על הוצאה, הכנסה או פריט תקציב חדש.")
    }
}

/// What the control starts. An `AppEnum`, so the system can offer the
/// choice when the control is placed or edited (long-press → edit).
enum QuickAddAction: String, AppEnum {
    case expense, income, budgetItem

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "פעולה"

    static let caseDisplayRepresentations: [QuickAddAction: DisplayRepresentation] = [
        .expense: DisplayRepresentation(title: "הוצאה", image: .init(systemName: "minus.circle")),
        .income: DisplayRepresentation(title: "הכנסה", image: .init(systemName: "plus.circle")),
        .budgetItem: DisplayRepresentation(title: "פריט תקציב", image: .init(systemName: "calendar.badge.plus")),
    ]

    /// The label under the button in Control Center (and VoiceOver's name).
    var controlTitle: LocalizedStringResource {
        switch self {
        case .expense: return "רישום הוצאה"
        case .income: return "רישום הכנסה"
        case .budgetItem: return "פריט תקציב"
        }
    }

    var controlSymbol: String {
        switch self {
        case .expense: return "minus.circle"
        case .income: return "plus.circle"
        case .budgetItem: return "calendar.badge.plus"
        }
    }

    var destination: DeepLink.Destination {
        switch self {
        case .expense: return .newTransaction(kind: .expense)
        case .income: return .newTransaction(kind: .income)
        case .budgetItem: return .newBudgetItem
        }
    }
}

/// The control's settings: which action it starts. Expense by default,
/// since that's what gets logged most.
struct QuickAddControlConfiguration: ControlConfigurationIntent {
    static let title: LocalizedStringResource = "רישום מהיר"

    @Parameter(title: "פעולה", default: .expense)
    var action: QuickAddAction
}

/// What a tap runs. It doesn't log anything itself (the logging stays in the
/// app's own sheets); it hands back an `OpenURLIntent` for the app's deep
/// link, which is Apple's way for a control to open its app at a place.
/// Hidden from Shortcuts: there it would just duplicate the control.
struct OpenQuickAddIntent: AppIntent {
    static let title: LocalizedStringResource = "פתיחת רישום מהיר"
    static let isDiscoverable = false

    @Parameter(title: "פעולה", default: .expense)
    var action: QuickAddAction

    init() {}

    init(action: QuickAddAction) {
        self.action = action
    }

    func perform() async throws -> some IntentResult & OpensIntent {
        guard let url = DeepLink.url(for: action.destination) else {
            throw QuickAddError.noLink
        }
        return .result(opensIntent: OpenURLIntent(url))
    }
}

/// Only reachable if the URL can't be built, which would be a bug in
/// `DeepLink`. The message is what the system shows in that case.
enum QuickAddError: Error, CustomLocalizedStringResourceConvertible {
    case noLink

    var localizedStringResource: LocalizedStringResource {
        "לא הצלחנו לפתוח את האפליקציה"
    }
}
