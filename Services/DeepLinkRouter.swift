import Foundation
import Observation

/// Carries a widget link from `ContentView`, which receives every URL, to
/// `HomeView`, which acts on it: it opens the new-transaction sheet or the
/// budget editor, or switches to the calendar.
///
/// The URL can arrive before `HomeView` exists, behind the login screen on a
/// cold launch. So it's parked here rather than handled where it lands, the
/// same way `IncomingPaymentRouter` parks a card payment.
@MainActor
@Observable
final class DeepLinkRouter {
    static let shared = DeepLinkRouter()

    /// A link waiting for `HomeView` to act on it once the screen is free.
    var pending: DeepLink.Destination?

    /// The evening reminder's "רישום תנועה" parks a plain new-transaction
    /// request this way. There's no URL for it, but it goes the same route.
    var isNewTransactionPending: Bool {
        get {
            if case .newTransaction = pending { return true }
            return false
        }
        set {
            pending = newValue ? .newTransaction(kind: nil) : nil
        }
    }

    private init() {}
}
