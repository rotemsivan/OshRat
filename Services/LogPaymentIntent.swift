import AppIntents
import Foundation
import UserNotifications

/// "רישום תשלום" — the Shortcuts action behind logging Apple Pay payments.
///
/// iOS gives apps no notification of Apple Pay payments (FinanceKit covers
/// only Apple Card / Cash / Savings, US-only, behind an entitlement — and it
/// is bank data, which this app stays away from). What iOS *does* have is the
/// Shortcuts "Wallet" personal automation: it runs the moment a Wallet card
/// is tapped at a till and exposes the payment's amount, merchant and card
/// name. The user builds that automation once (`ApplePaySetupView` walks them
/// through it) with this action in it.
///
/// **It runs in the background and leaves a notification.** It used to bring
/// the app forward, and on a real phone that failed with an error: the
/// automation fires while the phone is usually still locked with the payment
/// sheet on top, and iOS won't open an app then. Now it parks the payment
/// (`PaymentInbox`, in the App Group) and posts "₪42.90 · Cafe Nero"
/// (`PaymentNotification`); a tap on that opens the pre-filled "תנועה חדשה".
///
/// **Compiled into the app and the App Intents extension** (`OshRatIntents`).
/// The system runs it in the app when the app is already running and in the
/// extension when it isn't — a small process with no SwiftUI, store or
/// iCloud, so a cold tap at the till no longer means launching the whole app
/// (which sometimes ran out of the time Shortcuts allows). Keeping it in the
/// app too means the action keeps its identity, so automations users built
/// before the extension existed still find it. Anything it touches must
/// therefore compile in both: no models, no `IncomingPaymentRouter`.
///
/// Every parameter is optional: which details reach the automation depends on
/// the card issuer, and the sheet leaves whatever is missing blank.
struct LogPaymentIntent: AppIntent {
    static let title: LocalizedStringResource = "רישום תשלום"
    static let description = IntentDescription(
        "שומר את התשלום — הסכום, בית העסק והכרטיס — ומציג התראה. הקשה עליה פותחת את עכבר עו״ש עם תנועה חדשה שמולאה מהתשלום."
    )

    /// The amount, as a **number**. This is the field the setup guide ties
    /// to the payment's Amount.
    ///
    /// It replaces the text field below because of a crash in Shortcuts
    /// itself (iOS 26.7): some payments reach the automation with no amount
    /// (a transit tap, a pump that authorises before it knows the sum), and
    /// turning *that* into text makes Shortcuts' background runner abort
    /// before this action is ever called — a generic error, the payment
    /// lost. Its number conversion has no such hole (a missing amount is 0,
    /// which `PaymentPrefill.amount(fromNumber:)` reads as "none"). Read off
    /// the phone's crash reports and ContentKit's
    /// `WFCurrencyAmountContentItem` coercions; nothing here can catch it,
    /// only avoid asking for text. The price: a number carries no currency,
    /// so the sheet falls back to the account's.
    @Parameter(title: "סכום")
    var amountValue: Double?

    /// The original amount field — text, e.g. "‏42.90 ‏₪", read by
    /// `PaymentPrefill.parseAmount`. **Kept under its old name** so
    /// automations built before the number field keep delivering (retyping
    /// it would have emptied the field in every one of them), but it sits
    /// behind the action's expand arrow now and new setups never touch it.
    /// A payment that arrives with anything in it is flagged
    /// (`usedLegacyAmountField`) so the setup check can ask the user to empty
    /// it — the number field alone is the safe setup.
    @Parameter(title: "סכום (שדה ישן)")
    var amount: String?

    @Parameter(title: "בית עסק")
    var merchant: String?

    @Parameter(title: "כרטיס")
    var card: String?

    /// All three fields on the action's face. The card used to sit behind the
    /// action's expand arrow, which in the automation editor was easy to miss.
    /// Only the legacy text amount is behind it.
    static var parameterSummary: some ParameterSummary {
        Summary("רישום תשלום של \(\.$amountValue) ב\(\.$merchant) בכרטיס \(\.$card)") {
            \.$amount
        }
    }

    private static func hasText(_ text: String?) -> Bool {
        !(text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        // First of all, so a run iOS cuts off (a cold start that took too
        // long) still leaves a line; without it such a run looks exactly
        // like an automation that never fired.
        let paymentID = UUID()
        PaymentInbox.log(.started(paymentID))
        // The number field wins; the text one is read only when the number
        // brought nothing (an automation from before the number field).
        let number = PaymentPrefill.amount(fromNumber: amountValue)
        let parsed = number == nil ? PaymentPrefill.parseAmount(amount) : nil
        let payment = PaymentPrefill(
            id: paymentID,
            amount: number ?? parsed?.amount,
            currencyCode: parsed?.currencyCode,
            merchant: merchant,
            cardName: card,
            rawAmount: number != nil ? amountValue.map { String($0) } : amount,
            // Flagged whenever the old text field brought anything, even
            // when the number field won: a binding left in it is what crashes
            // Shortcuts on a payment with no amount, so the check card has
            // to say "empty it" even for an automation that also ties the
            // number field (seen on iOS 27.2.1 — see CLAUDE.md).
            usedLegacyAmountField: Self.hasText(amount) ? true : nil
        )
        // Without the shared container the app would never see a payment
        // saved here (the extension's own defaults are private to it).
        guard PaymentInbox.isShared else {
            PaymentInbox.log(.failure("no shared container"))
            throw LogPaymentError.notSaved
        }
        let delivery: PaymentInbox.Delivery
        do {
            delivery = try PaymentInbox.deliver(payment)
        } catch {
            // Never post a notification for a payment that isn't on disk:
            // tapping it would lead nowhere.
            PaymentInbox.log(.failure("deliver: \(error.localizedDescription)"))
            throw LogPaymentError.notSaved
        }
        switch delivery {
        case .parkedDuplicate, .parkedEmpty:
            // Nothing to announce: an empty payment waits quietly in the
            // transactions list (see `PaymentInbox.deliver`).
            return .result()
        case .queued(let parked):
            if !parked.isEmpty {
                UNUserNotificationCenter.current()
                    .removeDeliveredNotifications(withIdentifiers: parked.map(\.uuidString))
            }
        }
        // The payment is saved either way. If its notification can't be
        // shown, fail loudly: Shortcuts shows a thrown error's message as a
        // banner, which beats a payment waiting where nobody knows to look.
        let result = await PaymentNotification.post(payment)
        PaymentInbox.log(.notification(payment, "\(result)"))
        switch result {
        case .posted:     return .result()
        case .notAllowed: throw LogPaymentError.notificationsOff
        case .failed:     throw LogPaymentError.notificationFailed
        }
    }
}

/// What `LogPaymentIntent` reports back to Shortcuts when it can't finish the
/// job quietly. Shortcuts displays `localizedStringResource` to the user.
enum LogPaymentError: Error, CustomLocalizedStringResourceConvertible {
    case notSaved
    case notificationsOff
    case notificationFailed

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notSaved:
            "עכבר עו״ש לא הצליח לשמור את התשלום. פתחו את האפליקציה ורשמו אותו ידנית."
        case .notificationsOff:
            "התשלום נשמר, אבל ההתראות של עכבר עו״ש כבויות. פתחו את האפליקציה כדי לרשום אותו, ואפשרו התראות בהגדרות."
        case .notificationFailed:
            "התשלום נשמר, אבל לא הצלחנו להציג התראה. פתחו את עכבר עו״ש כדי לרשום אותו."
        }
    }
}
