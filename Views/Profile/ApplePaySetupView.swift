import SwiftUI

/// "רישום אוטומטי מ-Apple Pay" — how to make a tap at the till leave a
/// notification that opens a pre-filled transaction.
///
/// iOS tells apps nothing about Apple Pay payments, so this can't be a
/// switch: the user builds a Shortcuts automation once, and this screen walks
/// them through it (see `LogPaymentIntent` for why this is the only route).
/// Pushed from Settings → רישום מ-Apple Pay.
///
/// A short promise, the steps as a video (`ApplePaySetupVideo`, captioned
/// with `stepTexts` and toggled between a Hebrew and an English iPhone), then
/// the one thing the app itself needs — permission to post the payment's
/// notification (`PaymentNotificationsRow`) — the way into Shortcuts, and the
/// live check (`PaymentSetupCheckCard`), which tells the user whether it
/// worked and, if not, which step to fix. Its advice cites step numbers from
/// `stepTexts`, so renumbering the steps means updating it too — and the
/// video's step times and the videos themselves (see `ApplePaySetupVideo`).
///
/// A ready-made shortcut shared by iCloud link was tried and dropped: a
/// standalone shortcut doesn't accept a Wallet payment as its input, so the
/// automation handed it nothing. The action has to sit in the automation
/// itself, with its fields tied to the Shortcut Input.
struct ApplePaySetupView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                intro
                steps
                PaymentNotificationsRow()
                openShortcutsButton
                PaymentSetupCheckCard()
                limits
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.top, Theme.Spacing.sm)
            // Clear the floating "+" as well as the bar, so nothing near the
            // end of the page sits under it.
            .padding(.bottom, HomeBottomBar.floatingButtonClearance)
        }
        .scrollIndicators(.hidden)
        .background(Theme.Colors.background)
        .navigationTitle(Text("רישום מ-Apple Pay"))
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Sections

    private var intro: some View {
        Label {
            Text("משלמים בארנק, מקישים על ההתראה — והתנועה כבר ממתינה, מולאה מהתשלום.")
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "wave.3.right.circle.fill")
                .foregroundStyle(Theme.Colors.accent)
        }
        .font(Theme.Typography.bodySmall)
        .foregroundStyle(Theme.Colors.textPrimary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    /// The one-time automation, shown as a video with the current step's
    /// text under it. The full list stays one tap away, for VoiceOver and for
    /// anyone who'd rather read it at their own pace.
    private var steps: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("הגדרה חד־פעמית באפליקציית קיצורים")
                .font(Theme.Typography.amount)
                .foregroundStyle(Theme.Colors.textPrimary)
            ApplePaySetupVideo(steps: Self.stepTexts)
            DisclosureGroup {
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    ForEach(Array(Self.stepTexts.enumerated()), id: \.offset) { index, text in
                        SetupStep(number: index + 1, text: text)
                    }
                }
                .padding(.top, Theme.Spacing.sm)
            } label: {
                Text("כל השלבים כטקסט")
                    .font(Theme.Typography.bodySmall)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .tint(Theme.Colors.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    /// In the Shortcuts app's own order, as it is on **iOS 27**, where an
    /// automation is a shortcut whose first block is its trigger ("When …
    /// is tapped"), the payment reaches the actions as the **Transaction**
    /// variable, actions are added from the search bar at the bottom of the
    /// editor, and "run without asking" moved from the old Run Immediately
    /// choice to ⓘ → Privacy → Allow Running When Locked (Apple's Shortcuts
    /// guide, "Add automations"). The English names in brackets are what a
    /// phone set to English shows; their spaces are no-break, so a name like
    /// "Allow Running When Locked" never splits across lines in the RTL text.
    ///
    /// Step 6 also has the user empty the legacy text amount behind the
    /// action's arrow: an automation built before 1.2 still has the payment's
    /// Amount tied there, and that binding is what crashes Shortcuts on a
    /// payment with no amount (see `LogPaymentIntent.amount`).
    ///
    /// Step 3 also has Confirm Before Run turned off: with it on, iOS waits
    /// for a tap that nobody gives on a locked phone at the till.
    ///
    /// `PaymentSetupCheckCard` cites 3 (running when locked), 5 (the amount)
    /// and 6 (merchant and card) by number.
    static let stepTexts: [LocalizedStringKey] = [
        "פתחו את **קיצורים**, הקישו על החץ חזרה ובחרו **אוטומציה** (Automation).",
        "הקישו **+** ובחרו **ארנק** (Wallet). נפתח קיצור חדש, ובראשו השורה **When\u{00A0}…\u{00A0}is\u{00A0}tapped**.",
        "הקישו על הכרטיסים שבשורה ובחרו את שלכם, או **Any\u{00A0}Card**. אחר כך הקישו **ⓘ** בסרגל התחתון ← **פרטיות** (Privacy) והפעילו **הפעלה כשהמכשיר נעול** (Allow\u{00A0}Running\u{00A0}When\u{00A0}Locked). ודאו גם ש־**Confirm\u{00A0}Before\u{00A0}Run** כבוי — אחרת כל תשלום יחכה לאישור שלכם.",
        "בשורת החיפוש שבתחתית המסך חפשו **רישום תשלום** והקישו עליה.",
        "בפעולה, הקישו על המילה **סכום** ובחרו את המשתנה **עסקה** (Transaction). הקישו על **עסקה** שנכנס ובחרו **סכום** (Amount).",
        "עשו אותו דבר ב**בית עסק** (בחרו Merchant) וב**כרטיס** (בחרו Card\u{00A0}or\u{00A0}Pass). אם הגדרתם בעבר, פתחו את החץ שבפעולה וודאו ש**סכום (שדה ישן)** ריק.",
        "הקישו על החץ חזרה — הקיצור נשמר מעצמו.",
        "חזרו לכאן, הקישו **התחלת בדיקה** למטה ושלמו פעם אחת בארנק. הבדיקה תראה מה הגיע, ואם משהו חסר — איזה שלב לתקן."
    ]

    private var limits: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("כדאי לדעת")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
            limitLine("creditcard", "עובד בתשלום בהצמדת הטלפון או השעון בקופה — לא בקניות אונליין או בתוך אפליקציות.")
            limitLine("building.columns", "אילו פרטים מגיעים תלוי בחברת האשראי. מה שלא הגיע יישאר ריק ותוכלו להשלים.")
            limitLine("lock.shield", "בלי חיבור לבנק: הפרטים עוברים מהארנק לאפליקציה בתוך המכשיר, וההתראה היא התראה מקומית. התנועה שנרשמת נשמרת גם ב-iCloud שלך, כמו כל השאר.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func limitLine(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        Label {
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(Theme.Colors.accent)
        }
        .font(Theme.Typography.bodySmall)
        .foregroundStyle(Theme.Colors.textPrimary)
    }

    private var openShortcutsButton: some View {
        // `shortcuts://` opens the Shortcuts app; iOS offers no deep link
        // straight into "new automation".
        Link(destination: URL(string: "shortcuts://")!) {
            Label("פתיחת קיצורים", systemImage: "arrow.up.forward.app")
                .font(Theme.Typography.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .tint(Theme.Colors.accent)
    }
}

/// One numbered step: a filled circle with the number, then the text.
private struct SetupStep: View {
    let number: Int
    let text: LocalizedStringKey

    @ScaledMetric(relativeTo: .caption) private var badgeSize: CGFloat = 24

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
            Text(number, format: .number)
                .font(Theme.Typography.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: badgeSize, height: badgeSize)
                .background(Theme.Colors.accent, in: Circle())
                .accessibilityHidden(true)
            Text(text)
                .font(Theme.Typography.bodySmall)
                .foregroundStyle(Theme.Colors.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("שלב \(number)"))
        .accessibilityValue(Text(text))
    }
}

#Preview {
    NavigationStack {
        ApplePaySetupView()
    }
    .environment(\.layoutDirection, .rightToLeft)
}
