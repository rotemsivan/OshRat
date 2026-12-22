import SwiftUI
import SwiftData

/// "תנועה חדשה" — the modal sheet for adding a new income, expense, or
/// account-to-account transfer.
///
/// Top to bottom:
///   1. **Segmented picker** — הכנסה / הוצאה / העברה בין חשבונות. All
///      three flows are functional; switching kind animates the form
///      between the income/expense layout and the transfer layout.
///   2. **Accounts** — one picker for income/expense (pre-selected to
///      the user's favourite account); for transfers, an animated
///      source → destination diagram with a picker on each side.
///   3. **Category** — same list as the budget builder, filtered to the
///      side that matches the selected kind. Transfers don't take one.
///   4. **Title** — short headline ("שם התנועה").
///   5. **Details** — long-form note (income/expense only).
///   6. **Amount** — large `BigAmountField` with the user's preferred
///      currency as the trailing label. For a transfer the currency is
///      locked to the source account (what leaves it), and a preview
///      shows what the destination receives after FX conversion.
///   7. **Slide-to-confirm** — replaces a "save" button so the act of
///      committing money feels deliberate. Tinted per kind; snaps into a
///      checkmark when the user crosses the threshold, fires a themed
///      glow, then dismisses the sheet.
///
/// Side input flows in (`onSave` callback) so the parent can run a
/// quick haptic / toast if it wants to celebrate. The sheet inserts
/// the SwiftData row itself so a future "edit transaction" sheet can
/// reuse the same body without rewiring the save path.
struct NewTransactionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    /// Decorative motion (the flowing transfer arrow, the kind-switch
    /// transition, the post-confirm glow pulse) is softened or dropped
    /// when the user has Reduce Motion on.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Soft-deleted accounts (see `TrashService`) can't be picked for a
    // new or edited transaction, so they're filtered out here.
    @Query(filter: #Predicate<Account> { $0.deletedAt == nil }, sort: \Account.name)
    private var accounts: [Account]
    @Query(sort: \Category.name) private var categories: [Category]
    @Query(sort: \UserProfile.createdAt) private var profiles: [UserProfile]
    /// Newest snapshot first; the head of the array is the freshest FX
    /// snapshot we have. Used to convert when the transaction's currency
    /// differs from the account's currency.
    @Query(sort: \FXRateSnapshot.fetchedAt, order: .reverse) private var fxSnapshots: [FXRateSnapshot]

    /// Currencies the user can pick for the transaction amount. Kept in
    /// sync with `AccountEditorSheet.supportedCurrencies` — if you add
    /// one there, add it here too.
    private let supportedCurrencies: [String] = ["ILS", "USD", "EUR"]

    /// The transaction being edited, or `nil` for a brand-new entry.
    /// When set, the sheet opens pre-filled from this row and the
    /// confirm path *updates* it (reversing its old balance effect and
    /// applying the new one) instead of inserting a fresh row.
    private let editingTransaction: Transaction?

    /// The scheduled budget occurrence this new row logs, when the sheet was
    /// opened from a budget reminder or the calendar's wallet swipe. The form
    /// opens pre-filled from the line, and the saved row is linked back to the
    /// occurrence so the calendar can grey it out.
    private let budgetLink: BudgetLink?

    /// Whether this new row started as a copy of an existing one (the
    /// transactions list's copy swipe). Only the title and the currency
    /// handling care — see `init(copying:)`.
    private let isCopy: Bool

    /// The card payment this new row logs, when the sheet was opened by the
    /// Wallet automation (`LogPaymentIntent`). Amount and currency come from
    /// it in `init`; title, category and account are worked out from the
    /// user's history in `primeDefaults`, where the store is reachable. The
    /// raw merchant and card are saved on the row so the next payment can
    /// learn from it.
    private let payment: PaymentPrefill?

    /// Optional ping for the parent ("a transaction was saved"). The
    /// sheet handles the SwiftData insert/update internally — this is
    /// just so callers can react (e.g. haptic, confetti) without
    /// re-querying.
    let onSaved: ((Transaction) -> Void)?

    // MARK: - Form state

    @State private var kind: SheetKind = .expense
    @State private var sourceAccount: Account?
    @State private var destinationAccount: Account?
    @State private var category: Category?
    @State private var isCreatingCategory = false
    @State private var title: String = ""
    @State private var details: String = ""
    /// Whether the optional "פרטים נוספים" editor is open. Collapsed by
    /// default so the form stays short; opened from `init` when the row being
    /// edited or copied already carries a note, so nothing is hidden from view.
    @State private var isShowingDetails: Bool = false
    /// The expense's category, this month, *before* the row being entered —
    /// see `refreshBudgetBaseline`. The indicator under the date adds the
    /// typed amount on top, so typing needs no refetch.
    @State private var budgetBaseline: CategoryBudgetStatus?
    /// When the transaction happened. Defaults to "now" for a new entry,
    /// seeded from the row in edit mode. The picker is capped at the
    /// present (`...Date.now`) so a transaction can never be future-dated.
    @State private var date: Date = .now
    /// Whether `date`'s time of day is one the user saw (`Transaction.hasTimeOfDay`).
    /// True for everything entered here — the picker shows hours and minutes,
    /// defaulting to now — and seeded from the row in edit mode, where a row
    /// from before the time field reads false until "הוספת שעה" is tapped.
    @State private var hasTime: Bool = true
    @State private var amount: Decimal = 0
    /// Currency the user is typing the amount in. Starts as the source
    /// account's currency (so the common case is zero-conversion) but
    /// can diverge — the confirm path then converts via the cached FX
    /// snapshot before touching the account balance.
    @State private var amountCurrencyCode: String = "ILS"
    /// The body slides/fades in with a tiny stagger when the sheet
    /// first appears — sets to `true` in `.onAppear`.
    @State private var hasAppeared: Bool = false
    /// Flips to `true` the instant the slide-to-confirm crosses its
    /// threshold, driving the themed glow that flashes over the sheet
    /// (coloured by `kind`) just before it dismisses.
    @State private var hasConfirmed: Bool = false
    /// Set when the user slides to confirm with a required field still
    /// empty; each empty one then shows `MissingFieldBadge` by its label.
    @State private var showsMissingFields = false

    /// Files staged for this transaction (receipts, invoices). Held in
    /// memory while the sheet is open, then materialized into
    /// `TransactionAttachment` rows on confirm (`applyAttachments`). In edit
    /// mode it's seeded from the row's existing attachments so the save can
    /// diff keep/delete/insert.
    @State private var attachmentDrafts: [AttachmentDraft] = []

    /// The Apple Pay shortcut suggestion (`ApplePayTipPopup`) and the setup
    /// guide it leads to, pushed inside this sheet so the form is still there
    /// on the way back.
    @State private var isShowingApplePayTip = false
    /// How many waiting payments "רישום כולם" logged, when the one on
    /// screen was left for the user to finish (`logAllPayments`).
    @State private var batchLoggedCount: Int?
    /// Where the other waiting payments are, for the "N ממתינים" banner.
    private let paymentRouter = IncomingPaymentRouter.shared
    /// Set when this sheet is one step of `PaymentQueueSheet`.
    private let queueStep: PaymentQueueStep?
    /// "תשלום N מתוך M" as it stood when this payment came up, held in state
    /// so it stays put. The queue hands over the next payment a moment before
    /// this sheet slides away, and reading the live counts made the outgoing
    /// banner flash "1 מתוך 4" on its way out.
    @State private var queueCounts: QueueCounts?
    @State private var isShowingApplePaySetup = false
    @AppStorage(ApplePayTip.enabledKey) private var isApplePayTipEnabled = true

    // MARK: Smart logging (see `EntrySuggester`)

    /// The recent ledger as plain values, fetched once on appear — a plain
    /// new entry only. Matching on every keystroke reads this, not the store.
    @State private var precedents: [EntryPrecedent] = []
    /// The earlier entries with the title as typed, when there are some:
    /// it filled the category and account, and offers its usual amount.
    @State private var titleMatch: EntrySuggestion?
    /// What the user usually logs around this time, for the chips on an
    /// empty sheet. Worked out once, on appear.
    @State private var likelyNow: [EntrySuggestion] = []
    /// Fields the user picked by hand. A suggestion never overwrites one.
    @State private var touchedFields: Set<SuggestedField> = []
    /// The title a completion was just picked for, so the list doesn't
    /// stay open offering longer titles under the one chosen.
    @State private var completionsDismissedFor: String?
    /// The currency a filled-in amount is in, held while a change of
    /// account is pending: `onChange(of: sourceAccount)` runs after the fill
    /// and would otherwise re-label the amount in the account's currency.
    @State private var pendingAmountCurrency: String?

    /// - Parameters:
    ///   - transaction: an existing row to edit, or `nil` to add a new
    ///     one. In edit mode every form field is seeded from the row via
    ///     `State(initialValue:)` so the sheet opens pre-filled.
    ///   - onSaved: optional callback fired after the save lands.
    init(transaction: Transaction? = nil, onSaved: ((Transaction) -> Void)? = nil) {
        self.init(transaction: transaction, budgetLink: nil, copying: nil, payment: nil, onSaved: onSaved)
    }

    /// A blank new row with the income / expense switch already set: the
    /// widget's "הכנסה" and "הוצאה" buttons.
    init(kind: SheetKind, onSaved: ((Transaction) -> Void)? = nil) {
        self.init(transaction: nil, budgetLink: nil, copying: nil, payment: nil, kind: kind, onSaved: onSaved)
    }

    /// A new row pre-filled from an existing one — the "copy transaction"
    /// swipe, for the coffee or the fuel bought again. Kind, accounts,
    /// category, title, note, amount and currency carry over; transfers copy
    /// as transfers.
    ///
    /// Deliberately **not** carried over:
    /// - the **date** — a copy is a new transaction, so it's today;
    /// - **attachments** — a receipt belongs to the purchase it records;
    /// - the **budget-occurrence link** — the original already settles that
    ///   occurrence, and a second link would count it twice.
    /// A soft-deleted account isn't copied either (it can't be picked), so
    /// `primeDefaults` fills that side in as it would for a blank sheet.
    init(copying source: Transaction, onSaved: ((Transaction) -> Void)? = nil) {
        self.init(transaction: nil, budgetLink: nil, copying: source, payment: nil, onSaved: onSaved)
    }

    /// A new expense pre-filled from a card payment — what opens when the
    /// user pays with Apple Pay and the Wallet automation runs. Only what the
    /// card issuer sent is filled; the date is now.
    init(payment: PaymentPrefill, onSaved: ((Transaction) -> Void)? = nil) {
        self.init(transaction: nil, budgetLink: nil, copying: nil, payment: payment, onSaved: onSaved)
    }

    /// One payment of several waiting, inside `PaymentQueueSheet`: saving or
    /// cancelling hands over to the next payment (`queueStep.onFinish`)
    /// instead of closing, and the banner says where in the line this is.
    init(payment: PaymentPrefill, queueStep: PaymentQueueStep) {
        self.init(transaction: nil, budgetLink: nil, copying: nil, payment: payment, queueStep: queueStep, onSaved: nil)
    }

    /// A new row logging one scheduled occurrence of a budget line: kind,
    /// amount, currency, category and title come from the line. The date
    /// stays **today** — the row records when the money actually moved, while
    /// `occurrenceDay` records which scheduled day it settles (logging next
    /// week's rent early is allowed and greys next week, not today).
    init(logging item: BudgetItem, occurrenceDay: Date, onSaved: ((Transaction) -> Void)? = nil) {
        self.init(
            transaction: nil,
            budgetLink: BudgetLink(item: item, occurrenceDay: occurrenceDay),
            copying: nil,
            payment: nil,
            onSaved: onSaved
        )
    }

    private init(
        transaction: Transaction?,
        budgetLink: BudgetLink?,
        copying copySource: Transaction?,
        payment: PaymentPrefill?,
        queueStep: PaymentQueueStep? = nil,
        kind: SheetKind? = nil,
        onSaved: ((Transaction) -> Void)?
    ) {
        if let kind {
            _kind = State(initialValue: kind)
        }
        self.queueStep = queueStep
        _queueCounts = State(initialValue: queueStep.map { QueueCounts(position: $0.position, total: $0.total) })
        self.editingTransaction = transaction
        self.budgetLink = budgetLink
        self.isCopy = copySource != nil
        self.payment = payment
        self.onSaved = onSaved

        if let payment {
            _kind = State(initialValue: .expense)
            if let amount = payment.amount, amount > 0 {
                _amount = State(initialValue: amount)
            }
            if let code = payment.currencyCode {
                _amountCurrencyCode = State(initialValue: code)
            }
            _title = State(initialValue: payment.trimmedMerchant ?? "")
            // When the card was tapped: the payment may have waited hours
            // for its notification to be tapped.
            _date = State(initialValue: min(payment.receivedAt, .now))
        }

        if let copySource {
            _kind = State(initialValue: copySource.isTransfer ? .transfer : SheetKind(copySource.kind))
            _sourceAccount = State(initialValue: copySource.account.flatMap { $0.deletedAt == nil ? $0 : nil })
            _destinationAccount = State(initialValue: copySource.destinationAccount.flatMap { $0.deletedAt == nil ? $0 : nil })
            _category = State(initialValue: copySource.category)
            _title = State(initialValue: copySource.title)
            _details = State(initialValue: copySource.note)
            _isShowingDetails = State(initialValue: !copySource.note.isEmpty)
            _amount = State(initialValue: copySource.amount)
            _amountCurrencyCode = State(initialValue: copySource.currencyCode)
        }

        if let budgetLink {
            let item = budgetLink.item
            // The occurrence's own month decides the amount. Logging a day
            // the line doesn't land on (any line can be logged on any day)
            // falls back to its usual amount rather than zero.
            let occurrenceAmount = item.occurrenceAmount(on: budgetLink.occurrenceDay)
            _kind = State(initialValue: SheetKind(item.kind))
            _category = State(initialValue: item.category)
            _title = State(initialValue: Self.suggestedTitle(for: item))
            _amount = State(initialValue: occurrenceAmount > 0 ? occurrenceAmount : item.plannedAmount)
            _amountCurrencyCode = State(initialValue: item.currencyCode)
        }

        if let transaction {
            _kind = State(initialValue: SheetKind(transaction.kind))
            _sourceAccount = State(initialValue: transaction.account)
            _category = State(initialValue: transaction.category)
            _title = State(initialValue: transaction.title)
            _details = State(initialValue: transaction.note)
            _date = State(initialValue: transaction.date)
            _hasTime = State(initialValue: transaction.hasTimeOfDay)
            _amount = State(initialValue: transaction.amount)
            _amountCurrencyCode = State(initialValue: transaction.currencyCode)
            _isShowingDetails = State(initialValue: !transaction.note.isEmpty)
            // Seed the staged attachments from the row's existing files
            // (oldest first for a stable strip order). Each carries its
            // backing row in `existing` so the save path can tell kept files
            // from removed ones.
            _attachmentDrafts = State(initialValue: (transaction.attachments ?? [])
                .sorted { $0.createdAt < $1.createdAt }
                .compactMap { AttachmentDraft(existing: $0) })
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.Colors.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: Theme.Spacing.lg) {
                        if let payment {
                            PaymentSourceBanner(payment: payment)
                                .appearStagger(index: 0, visible: hasAppeared)
                            if let queueCounts, queueCounts.total > 1 || batchLoggedCount != nil {
                                PendingPaymentsBanner(
                                    position: queueCounts.position,
                                    total: queueCounts.total,
                                    canLogAll: paymentRouter.waitingCount > 0,
                                    loggedCount: batchLoggedCount,
                                    onLogAll: logAllPayments
                                )
                                .appearStagger(index: 0, visible: hasAppeared)
                            }
                        }
                        kindPickerSection
                            .appearStagger(index: 0, visible: hasAppeared)
                        if showsLikelyNow {
                            LikelyNowChips(suggestions: likelyNow, look: { suggestionLook($0) }, onPick: { pickLikelyNow($0) })
                                .appearStagger(index: 1, visible: hasAppeared)
                                .transition(.opacity)
                        }

                        if kind == .transfer {
                            transferSection
                                .appearStagger(index: 1, visible: hasAppeared)
                                .transition(kindTransition)
                            amountSection
                                .appearStagger(index: 2, visible: hasAppeared)
                                .transition(kindTransition)
                            titleSection
                                .appearStagger(index: 3, visible: hasAppeared)
                                .transition(kindTransition)
                            dateSection
                                .appearStagger(index: 4, visible: hasAppeared)
                                .transition(kindTransition)
                        } else {
                            accountSection
                                .appearStagger(index: 1, visible: hasAppeared)
                                .transition(kindTransition)
                            categorySection
                                .appearStagger(index: 2, visible: hasAppeared)
                                .transition(kindTransition)
                            titleSection
                                .appearStagger(index: 3, visible: hasAppeared)
                                .transition(kindTransition)
                            amountSection
                                .appearStagger(index: 5, visible: hasAppeared)
                                .transition(kindTransition)
                            attachmentsSection
                                .appearStagger(index: 6, visible: hasAppeared)
                                .transition(kindTransition)
                            dateSection
                                .appearStagger(index: 7, visible: hasAppeared)
                                .transition(kindTransition)
                        }
                    }
                    // Animate the swap between the income/expense layout and
                    // the transfer layout. Reduce Motion users get an
                    // instant cut (the `kindTransition` collapses to
                    // `.identity` and we pass `nil` here).
                    .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.85), value: kind)
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.top, Theme.Spacing.md)
                    // The slide bar is a `safeAreaInset`, so the scroll content
                    // already ends above it — this is only a small gap, not
                    // clearance for the bar itself.
                    .padding(.bottom, Theme.Spacing.lg)
                }
                .scrollIndicators(.hidden)
            }
            // Themed glow that flashes from the bottom (where the slider
            // lives) once the user confirms — green for income, red for
            // expense, accent for a transfer.
            .overlay(alignment: .bottom) { confirmGlow }
            .safeAreaInset(edge: .bottom) {
                SlideToConfirm(
                    label: confirmLabel,
                    isEnabled: canConfirm,
                    tint: kindTint,
                    onBlockedAttempt: {
                        showsMissingFields = true
                        MissingFields.signalRefusedSave()
                    },
                    onConfirm: handleConfirm
                )
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.bottom, Theme.Spacing.md)
            }
            .font(Theme.Typography.body)
            .navigationDestination(isPresented: $isShowingApplePaySetup) {
                ApplePaySetupView()
            }
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("ביטול", action: finish)
                }
                // A payment can also be kept for later rather than logged or
                // thrown away; it waits, counted, in the transactions list.
                if let queueStep {
                    ToolbarItem(placement: .primaryAction) {
                        Button("דילוג", action: queueStep.onSkip)
                    }
                }
            }
        }
        // Over the whole stack, slide bar included, so nothing behind the
        // card can be used while it's up.
        .overlay {
            if isShowingApplePayTip {
                ApplePayTipPopup(
                    onSetUp: { dontShowAgain in
                        closeApplePayTip(dontShowAgain: dontShowAgain)
                        isShowingApplePaySetup = true
                    },
                    onDismiss: { dontShowAgain in
                        closeApplePayTip(dontShowAgain: dontShowAgain)
                    }
                )
                .transition(.opacity)
            }
        }
        .tint(Theme.Colors.accent)
        // The app is Hebrew-only, but the sheet is composed of custom
        // VStack/HStack/TextField — not Form — so we don't get the
        // automatic Form-driven mirroring some other screens lean on.
        // Forcing the layout direction here pins placeholders, picker
        // rows, and section labels to a consistent RTL layout no
        // matter what the simulator locale happens to be.
        .environment(\.layoutDirection, .rightToLeft)
        .onAppear {
            // Only seed defaults for a *new* transaction. In edit mode the
            // form is already populated from the row in `init`, and
            // re-priming would clobber the user's chosen account/currency.
            if editingTransaction == nil {
                primeDefaults()
            }
            if isPlainNewEntry {
                loadPrecedents()
            }
            // Slight delay so the spring entrance reads as motion rather
            // than a flash. The staggered modifier inside each section
            // then layers small offsets on top.
            withAnimation(.spring(response: 0.55, dampingFraction: 0.85).delay(0.05)) {
                hasAppeared = true
            }
        }
        .task {
            guard shouldOfferApplePayTip() else { return }
            ApplePayTip.shownThisLaunch = true
            // After the form has staggered in, so the card arrives over a
            // settled sheet rather than into the middle of its entrance.
            try? await Task.sleep(for: .seconds(0.6))
            withAnimation(.easeOut(duration: 0.25)) {
                isShowingApplePayTip = true
            }
        }
        .onChange(of: kind) { _, new in
            // When switching to a side where the current category no
            // longer fits (income → expense or vice versa), drop it so
            // we never persist a mismatched (kind, category) pair.
            if let c = category, c.kind.rawValue != new.transactionKind?.rawValue {
                category = nil
            }
            if new == .transfer {
                // The transfer amount is locked to the source's currency,
                // so pin it now (the user may have typed in another
                // currency while in expense mode), and seed a destination
                // that isn't the source.
                if let source = sourceAccount {
                    amountCurrencyCode = source.currencyCode
                }
                if destinationAccount == nil
                    || destinationAccount?.persistentModelID == sourceAccount?.persistentModelID {
                    destinationAccount = transferAccounts.first {
                        $0.persistentModelID != sourceAccount?.persistentModelID
                    }
                }
            }
        }
        // Only what moves the month's figures refetches — the amount is added
        // on top of the baseline at render time.
        .onChange(of: budgetBaselineKey, initial: true) {
            refreshBudgetBaseline()
        }
        // Matching the title waits for a pause in typing, so the category
        // doesn't flicker through every prefix on the way to the word.
        .task(id: "\(kind.rawValue)|\(title)") {
            guard isPlainNewEntry, !precedents.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            applyTitleMatch()
        }
        .onChange(of: sourceAccount) { old, new in
            // A suggestion just filled the amount in its own currency.
            if let pending = pendingAmountCurrency {
                pendingAmountCurrency = nil
                amountCurrencyCode = pending
                return
            }
            // A budget line's amount arrives in the line's own currency, so
            // the first account `primeDefaults` picks mustn't re-label it —
            // "$1,000 salary" silently becoming "₪1,000" is exactly the
            // surprise the snap below exists to prevent.
            // The same holds for a copy whose account had to be re-picked.
            // And a card payment's amount is in whatever currency the card
            // was charged in.
            if old == nil, budgetLink != nil || isCopy || payment?.currencyCode != nil { return }
            // When the user switches accounts, snap the amount currency
            // to the new account's currency. Avoids the silent surprise
            // of typing 50 in "USD" while the new account is ILS.
            if let account = new {
                amountCurrencyCode = account.currencyCode
            }
        }
    }

    // MARK: - Sections

    private var kindPickerSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            sectionLabel("סוג")
            Picker("סוג", selection: $kind) {
                ForEach(SheetKind.allCases) { k in
                    Text(k.hebrewLabel).tag(k)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    /// Animated "source → destination" transfer picker. A chip on each
    /// side (tap to choose its account) with a flowing arrow between them.
    /// Any account type is selectable here — unlike income/expense, a
    /// transfer is exactly how money reaches savings / investment accounts.
    private var transferSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            sectionLabel("העברה בין חשבונות", isMissing: isMissing(sourceAccount == nil || destinationAccount == nil))
            HStack(spacing: Theme.Spacing.xs) {
                // Source first → lands on the visual right under RTL; the
                // arrow then flows leftward toward the destination chip.
                accountChip(
                    caption: "מהחשבון",
                    account: sourceAccount,
                    excluding: destinationAccount
                ) { sourceAccount = $0 }

                TransferFlowArrow(animated: !reduceMotion) {
                    swapTransferAccounts()
                }

                accountChip(
                    caption: "לחשבון",
                    account: destinationAccount,
                    excluding: sourceAccount
                ) { destinationAccount = $0 }
            }
        }
    }

    /// One side of the transfer diagram: a tappable chip showing the
    /// chosen account (type icon + name + currency) or a "choose" prompt.
    /// `excluding` is the account already picked on the other side — hidden
    /// from this menu so a transfer can't have the same account on both
    /// ends. A spring on the selection makes a freshly-picked account pop.
    private func accountChip(
        caption: LocalizedStringKey,
        account: Account?,
        excluding other: Account?,
        onPick: @escaping (Account) -> Void
    ) -> some View {
        Menu {
            ForEach(transferAccounts.filter { $0.persistentModelID != other?.persistentModelID }) { option in
                Button {
                    onPick(option)
                } label: {
                    Label(option.name, systemImage: option.type.symbolName)
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(caption)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                HStack(spacing: Theme.Spacing.xs) {
                    Image(systemName: account.map { $0.type.symbolName } ?? "circle.dashed")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.Colors.accent)
                    Text(account?.name ?? "בחרו חשבון")
                        .font(Theme.Typography.body)
                        .foregroundStyle(account == nil ? Theme.Colors.textSecondary : Theme.Colors.textPrimary)
                        .lineLimit(1)
                }
                Text(account?.currencyCode ?? " ")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .environment(\.layoutDirection, .leftToRight)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Spacing.md)
            .background(Theme.Colors.surface)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .stroke(account == nil ? Theme.Colors.separator : Theme.Colors.accent.opacity(0.45), lineWidth: 1)
            )
            .environment(\.layoutDirection, .rightToLeft)
        }
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.7), value: account?.persistentModelID)
    }

    private var accountSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            sectionLabel(kind == .income ? "לאיזה חשבון להוסיף" : "מאיזה חשבון", isMissing: isMissing(sourceAccount == nil))
            Menu {
                ForEach(selectableAccounts) { account in
                    Button {
                        sourceAccount = account
                        touchedFields.insert(.account)
                    } label: {
                        Label {
                            Text(account.name)
                            if account.isFavorite {
                                Text("(מועדף)")
                            }
                        } icon: {
                            Image(systemName: account.isFavorite ? "star.fill" : "circle")
                        }
                    }
                }
            } label: {
                pickerRow(text: sourceAccount?.name ?? "בחרו חשבון")
            }
        }
    }

    /// Accounts the user may pick as source for an income or expense.
    /// Savings and investment accounts are deliberately excluded: those
    /// move money via the dedicated "העברה בין חשבונות" flow, not as
    /// income / expense rows. Filtering here (rather than disabling at
    /// confirm time) keeps the picker honest — the user only sees
    /// options that will actually save.
    private var selectableAccounts: [Account] {
        accounts.filter { $0.type == .current || $0.type == .digitalWallet }
    }

    /// Endpoints offered for a transfer: *every* account, regardless of
    /// type. Moving money into a savings or investment account is the
    /// whole point of the transfer flow, so the current-only restriction
    /// that income/expense uses deliberately doesn't apply here.
    private var transferAccounts: [Account] {
        accounts
    }

    /// The app's shared category menu (see `CategoryMenuContent`): an
    /// expense lists its categories grouped into צרכים / מותרות / אחר like
    /// the budget does, an income its income categories — same order and
    /// glyphs as every other category picker. The row shows the chosen
    /// category's glyph too, as the budget editor's does.
    private var categorySection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            sectionLabel("קטגוריה", isMissing: isMissing(category == nil))
            Menu {
                if let transactionKind = kind.transactionKind {
                    CategoryMenuContent(
                        categories: categories,
                        kinds: [transactionKind],
                        onSelect: {
                            category = $0
                            touchedFields.insert(.category)
                        },
                        onCreate: { isCreatingCategory = true }
                    )
                }
            } label: {
                PickerRowLabel(text: category?.name ?? "בחרו קטגוריה", systemImage: category?.symbolName)
            }
            // A category made here is selected straight away — making it was
            // the point.
            .sheet(isPresented: $isCreatingCategory) {
                CategoryEditorSheet(fixedKind: kind.transactionKind) {
                    category = $0
                    touchedFields.insert(.category)
                }
            }
        }
    }

    /// The title, with the optional note tucked directly under it (income and
    /// expense only — a transfer takes no note).
    private var titleSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            // Only income and expense need a title; a transfer may go without.
            sectionLabel("שם התנועה", isMissing: kind != .transfer && isMissing(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            VStack(alignment: .leading, spacing: 0) {
                HebrewTextField(titlePlaceholder, text: $title)
                    .padding(Theme.Spacing.md)
                    .background(Theme.Colors.surface)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                            .stroke(Theme.Colors.separator, lineWidth: 1)
                    )
                let completions = titleCompletions
                if !completions.isEmpty {
                    TitleCompletionList(suggestions: completions, look: { suggestionLook($0) }, onPick: { pickCompletion($0) })
                        .padding(.top, Theme.Spacing.xs)
                        .transition(.opacity)
                }
                if kind != .transfer {
                    detailsDisclosure
                }
            }
        }
    }

    /// The optional note, folded away behind a small row hugging the title
    /// field — most rows never get one, and folded it costs so little height
    /// that the amount stays on the first screen. Opening it pushes the rest
    /// of the form down.
    private var detailsDisclosure: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Button {
                withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.9)) {
                    isShowingDetails.toggle()
                }
            } label: {
                HStack(spacing: Theme.Spacing.xs) {
                    Text("פרטים נוספים")
                    // Shown folded so the user can tell a note is waiting.
                    if !isShowingDetails, !details.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Image(systemName: "text.alignright")
                            .accessibilityHidden(true)
                    }
                    // Up/down rather than a sideways chevron, so the glyph
                    // needs no thought about which way RTL mirrors it.
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .rotationEffect(.degrees(isShowingDetails ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .padding(.horizontal, Theme.Spacing.xs)
                .padding(.vertical, Theme.Spacing.sm)
                // Visually one caption line, but the tap area reaches out to
                // roughly the HIG's 44pt without spending that height.
                .contentShape(Rectangle().inset(by: -Theme.Spacing.sm))
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(isShowingDetails ? "פתוח" : "סגור"))

            if isShowingDetails {
                HebrewTextEditor("לא חובה — מקום לפירוט", text: $details, minHeight: 60)
                    .padding(Theme.Spacing.md)
                    .background(Theme.Colors.surface)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                            .stroke(Theme.Colors.separator, lineWidth: 1)
                    )
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    /// When the transaction happened, to the minute. The picker is bounded to
    /// `...Date.now` so future moments can't be entered — a ledger only
    /// records what has already occurred. The list still groups by day; the
    /// time orders the rows within it and shows in the expanded card.
    ///
    /// A row from before the time field (`hasTime` false) shows its date
    /// alone, with "הוספת שעה" to give it one: its stored time is whatever the
    /// clock said when it was entered, so it isn't presented as known.
    private var dateSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            sectionLabel(hasTime ? "תאריך ושעה" : "תאריך")
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "calendar")
                    .foregroundStyle(Theme.Colors.textSecondary)
                DatePicker(
                    hasTime ? "תאריך ושעת התנועה" : "תאריך התנועה",
                    selection: $date,
                    in: ...Date.now,
                    displayedComponents: hasTime ? [.date, .hourAndMinute] : .date
                )
                .labelsHidden()
                .environment(\.locale, Locale(identifier: "he_IL"))
                Spacer()
                if !hasTime {
                    Button {
                        hasTime = true
                    } label: {
                        Label("הוספת שעה", systemImage: "clock")
                            .font(Theme.Typography.bodySmall)
                    }
                    .buttonStyle(.borderless)
                    .tint(Theme.Colors.accent)
                }
            }
            .padding(Theme.Spacing.md)
            .background(Theme.Colors.surface)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .stroke(Theme.Colors.separator, lineWidth: 1)
            )
        }
    }

    /// Where this expense leaves its category's budget for the month it's
    /// dated in, pinned right under the amount it reacts to. Same colours as the transaction card's budget bar:
    /// accent with room left, orange from 90%, red once over. Says nothing
    /// when the category has no plan that month (or no rate to convert the
    /// typed amount), rather than showing a bar against zero.
    @ViewBuilder
    private var budgetImpactIndicator: some View {
        if let base = budgetBaseline, let category, let added = amountInPreferredCurrency {
            let projected = base.actual + added
            let fraction = base.planned > 0 ? NSDecimalNumber(decimal: projected / base.planned).doubleValue : 0
            let code = base.currencyCode
            let isOver = projected > base.planned
            let color = isOver ? Theme.Colors.expense : (fraction >= 0.9 ? Theme.Colors.wants : Theme.Colors.accent)

            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
                    Image(systemName: isOver ? "exclamationmark.triangle.fill" : (fraction >= 0.9 ? "exclamationmark.circle.fill" : "checkmark.circle.fill"))
                        .foregroundStyle(color)
                        .accessibilityHidden(true)
                    Group {
                        if isOver {
                            Text("חריגה של \((projected - base.planned).formattedCurrency(code)) מתקציב \(Text(category.name).bold())")
                        } else {
                            Text("נשארים \((base.planned - projected).formattedCurrency(code)) בתקציב \(Text(category.name).bold())")
                        }
                    }
                    .foregroundStyle(isOver ? Theme.Colors.expense : Theme.Colors.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(Theme.Typography.caption)

                BudgetProgressBar(
                    fillFraction: min(fraction, 1),
                    color: color,
                    revealed: true,
                    reduceMotion: reduceMotion,
                    height: 6
                )
            }
            .padding(.horizontal, Theme.Spacing.xs)
            .monospacedDigit()
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: isOver)
            .accessibilityElement(children: .combine)
            .transition(.opacity)
        }
    }

    private var amountSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            sectionLabel(kind == .transfer ? "סכום להעברה" : "סכום", isMissing: isMissing(amount <= 0))
            // Tighter than the section spacing so the budget bar reads as
            // part of the amount box rather than a section of its own.
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                BigAmountField(
                    value: $amount,
                    currencyCode: $amountCurrencyCode,
                    supportedCurrencies: supportedCurrencies,
                    // For a transfer the amount is what leaves the *source*, so
                    // its currency is pinned to the source account; the
                    // destination figure is derived below via FX.
                    isCurrencyLocked: kind == .transfer
                )
                if kind == .expense {
                    budgetImpactIndicator
                }
            }
            if let match = titleMatch, kind != .transfer,
               amount != match.usualAmount || amountCurrencyCode != match.currencyCode {
                UsualAmountChip(amount: match.usualAmount, currencyCode: match.currencyCode) {
                    amount = match.usualAmount
                    amountCurrencyCode = match.currencyCode
                }
            }
            if let preview = conversionPreviewText {
                Text(preview)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// Optional receipts / invoices, sitting under the amount so the figure
    /// stays the focus of the form. Income & expense only — transfers stay
    /// attachment-free for now.
    private var attachmentsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            sectionLabel("קבצים מצורפים")
            AttachmentsEditor(drafts: $attachmentDrafts)
        }
    }

    // MARK: - Small helpers

    private func sectionLabel(_ text: LocalizedStringKey, isMissing: Bool = false) -> some View {
        Text(text)
            .font(Theme.Typography.caption)
            .foregroundStyle(Theme.Colors.textSecondary)
            .textCase(.uppercase)
            .missingFieldBadge(isMissing)
            // `.leading` resolves to the visual right edge under RTL,
            // which is where the eye lands first in Hebrew. Earlier we
            // used `.trailing`, which mirrored to the visual left and
            // read as a stray label floating away from its field.
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Picker label row. Lives in `DesignSystem/PickerRowLabel.swift` now that
    /// the budget editors use the same control — see that file for the RTL
    /// notes. Kept as a local shim so the call sites here read unchanged.
    private func pickerRow(text: String) -> some View {
        PickerRowLabel(text: text)
    }

    // MARK: - Derived state

    /// Categories filtered to the side the user picked. Income shows
    /// only income categories, expense shows only expense ones — keeps
    /// the menu short and prevents accidental mismatches at save time.
    /// `semanticallyUnique` collapses any leftover duplicate rows so
    /// the picker never visually doubles up.
    private var filteredCategories: [Category] {
        switch kind {
        case .income:  return categories.filter { $0.kind == .income }.semanticallyUnique
        case .expense: return categories.filter { $0.kind == .expense }.semanticallyUnique
        case .transfer: return []
        }
    }

    private var preferredCurrencyCode: String {
        profiles.first?.preferredCurrencyCode ?? "ILS"
    }

    /// The typed amount in the preferred currency — the currency budgets are
    /// counted in. `nil` when no rate bridges the two.
    private var amountInPreferredCurrency: Decimal? {
        if amountCurrencyCode == preferredCurrencyCode { return amount }
        guard let snapshot = fxSnapshots.first else { return nil }
        return CurrencyConverter.convert(amount, from: amountCurrencyCode, to: preferredCurrencyCode, using: snapshot)
    }

    /// Everything that changes *which* month of *which* category the budget
    /// indicator reads.
    private var budgetBaselineKey: BudgetBaselineKey {
        BudgetBaselineKey(
            categoryID: kind == .expense ? category?.persistentModelID : nil,
            month: CategoryBudgetStatus.calendar.dateInterval(of: .month, for: date)?.start
        )
    }

    /// Recompute the category's month without the row being entered.
    ///
    /// A fetch narrowed to the month, not a `@Query` of the whole ledger: the
    /// sheet opens often, and this only has to run when the category or the
    /// month changes. The row being edited is left out, since the typed
    /// amount is added back on top — counting both would double it.
    private func refreshBudgetBaseline() {
        guard kind == .expense,
              let category,
              let window = CategoryBudgetStatus.calendar.dateInterval(of: .month, for: date)
        else {
            budgetBaseline = nil
            return
        }
        let start = window.start
        let end = window.end
        let monthRows = FetchDescriptor<Transaction>(
            predicate: #Predicate { $0.deletedAt == nil && $0.date >= start && $0.date < end },
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        let editingID = editingTransaction?.persistentModelID
        let rows = ((try? modelContext.fetch(monthRows)) ?? []).filter { $0.persistentModelID != editingID }
        let items = (try? modelContext.fetch(FetchDescriptor<BudgetItem>())) ?? []

        budgetBaseline = CategoryBudgetStatus.make(
            category: category,
            containing: date,
            budgetItems: items,
            transactions: rows,
            preferredCurrency: preferredCurrencyCode,
            fxSnapshot: fxSnapshots.first
        )
    }

    /// Returns the amount converted into the source account's currency,
    /// or `nil` if conversion is impossible (cross-currency without an
    /// FX snapshot, or a code that the snapshot doesn't cover). Used in
    /// both the confirm path (to apply the balance change) and the
    /// preview line under the picker.
    private func amountInAccountCurrency(_ raw: Decimal, _ account: Account) -> Decimal? {
        if amountCurrencyCode == account.currencyCode { return raw }
        guard let snapshot = fxSnapshots.first else { return nil }
        return CurrencyConverter.convert(
            raw,
            from: amountCurrencyCode,
            to: account.currencyCode,
            using: snapshot
        )
    }

    /// Single-line "≈ X.XX ACC" hint shown below the currency picker
    /// when the user types in a currency that isn't the account's own.
    /// Nil when no conversion is needed (same currency) or when it's
    /// impossible (no FX snapshot) — the latter is surfaced by the
    /// disabled confirm slider instead.
    private var conversionPreviewText: String? {
        if kind == .transfer { return transferPreviewText }
        guard let account = sourceAccount,
              amountCurrencyCode != account.currencyCode,
              amount > 0
        else { return nil }
        if let converted = amountInAccountCurrency(amount, account) {
            return "≈ \(converted.formatted(.currency(code: account.currencyCode)))"
        }
        // FX snapshot missing or doesn't cover this pair — tell the
        // user why the slider is disabled.
        return "שערי חליפין לא זמינים — לא ניתן להמיר ל-\(account.currencyCode)."
    }

    /// Amount the destination account receives, in *its own* currency.
    /// For a same-currency transfer that's just `amount`; otherwise it's
    /// the FX conversion via the latest snapshot, or `nil` when no rate
    /// bridges the two currencies — which disables the confirm slider.
    /// (`amountCurrencyCode` is locked to the source in transfer mode, so
    /// this converts source → destination.)
    private var transferDestAmount: Decimal? {
        guard let destination = destinationAccount else { return nil }
        if amountCurrencyCode == destination.currencyCode { return amount }
        guard let snapshot = fxSnapshots.first else { return nil }
        return CurrencyConverter.convert(
            amount,
            from: amountCurrencyCode,
            to: destination.currencyCode,
            using: snapshot
        )
    }

    /// Preview under the transfer amount: what lands in the destination
    /// after FX. Nil when there's nothing useful to add — no destination
    /// yet, zero amount, or a same-currency transfer where the figure is
    /// identical to what was typed.
    private var transferPreviewText: String? {
        guard let destination = destinationAccount, amount > 0 else { return nil }
        if amountCurrencyCode == destination.currencyCode { return nil }
        if let dest = transferDestAmount {
            return "≈ \(dest.formatted(.currency(code: destination.currencyCode))) יתקבלו בחשבון היעד"
        }
        return "שערי חליפין לא זמינים — לא ניתן להמיר ל-\(destination.currencyCode)."
    }

    /// Whether a required field should show its badge: it's empty *and* the
    /// user has already tried to confirm.
    private func isMissing(_ isEmpty: Bool) -> Bool {
        showsMissingFields && isEmpty
    }

    private var canConfirm: Bool {
        // Defensive: the date picker is already capped at `...Date.now`, but
        // re-check here so a future date can never slip through to a save.
        guard date <= Date.now else { return false }
        if kind == .transfer {
            // Need two *distinct* accounts, a positive amount, and a rate
            // that can express it in the destination's currency — without
            // the last, the credit would silently skip.
            guard let source = sourceAccount,
                  let destination = destinationAccount,
                  source.persistentModelID != destination.persistentModelID,
                  amount > 0,
                  transferDestAmount != nil
            else { return false }
            return true
        }
        guard let account = sourceAccount else { return false }
        // Block confirm when the amount can't be expressed in the
        // account's currency — otherwise the balance update would
        // silently skip and the row would look like it landed but
        // the balance wouldn't move.
        guard amountInAccountCurrency(amount, account) != nil else { return false }
        return category != nil
            && amount > 0
            && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var navigationTitle: Text {
        if editingTransaction != nil { return Text("עריכת תנועה") }
        return isCopy ? Text("העתקת תנועה") : Text("תנועה חדשה")
    }

    /// An example name that fits what's being logged, so the hint never
    /// suggests groceries for a salary or a transfer.
    private var titlePlaceholder: String {
        switch kind {
        case .income:   return "למשל: משכורת ספטמבר"
        case .expense:  return "למשל: קניות בסופר"
        case .transfer: return "למשל: העברה לחיסכון"
        }
    }

    private var confirmLabel: String {
        // Editing keeps the same slide gesture but reframes it as saving
        // changes rather than adding a new row.
        if editingTransaction != nil {
            return "החליקו לשמירת השינויים"
        }
        switch kind {
        case .income:   return "החליקו להוספת הכנסה"
        case .expense:  return "החליקו להוספת הוצאה"
        case .transfer: return "החליקו לביצוע ההעברה"
        }
    }

    /// Colour that themes the confirm slider and the post-confirm glow,
    /// keyed to the kind being committed: income green, expense red,
    /// transfer the brand accent.
    private var kindTint: Color {
        switch kind {
        case .income:   return Theme.Colors.income
        case .expense:  return Theme.Colors.expense
        case .transfer: return Theme.Colors.accent
        }
    }

    /// Transition the form sections use as the layout swaps between the
    /// income/expense and transfer modes. Collapses to `.identity` under
    /// Reduce Motion so the swap is an instant cut.
    private var kindTransition: AnyTransition {
        reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.97, anchor: .top))
    }

    /// A soft band of `kindTint` that blooms up from the bottom of the
    /// sheet the instant the user confirms, then the sheet dismisses over
    /// it — a quick, themed "done" flash. Kept in the tree (at zero
    /// opacity) so flipping `hasConfirmed` animates rather than hard-cuts.
    /// Under Reduce Motion it only cross-fades (no upward bloom).
    private var confirmGlow: some View {
        kindTint
            .frame(maxWidth: .infinity)
            .frame(height: 280)
            .blur(radius: 70)
            .opacity(hasConfirmed ? (reduceMotion ? 0.22 : 0.32) : 0)
            .scaleEffect(reduceMotion ? 1 : (hasConfirmed ? 1 : 0.7), anchor: .bottom)
            .animation(reduceMotion ? .easeOut(duration: 0.3) : .easeOut(duration: 0.55), value: hasConfirmed)
            .allowsHitTesting(false)
            .ignoresSafeArea()
    }

    // MARK: - Behaviour

    /// Pick sensible defaults on first appearance so the user only has
    /// to fill in what's specific to this transaction. The favourite
    /// account becomes the source, falling back to the first account.
    /// The amount currency is seeded from that account so the common
    /// case avoids any FX conversion.
    private func primeDefaults() {
        if let payment {
            primeFromPayment(payment)
        }
        if sourceAccount == nil {
            // Only current accounts are valid for income/expense, so the
            // default lookup honours that — a favourite savings account
            // shouldn't quietly become the seed for an expense.
            let pool = selectableAccounts
            // Logging a budget line prefers an account in the line's own
            // currency, so the common case needs no conversion at all.
            let matching = budgetLink.map { link in
                pool.filter { $0.currencyCode == link.item.currencyCode }
            } ?? []
            sourceAccount = matching.first(where: { $0.isFavorite })
                ?? matching.first
                ?? pool.first(where: { $0.isFavorite })
                ?? pool.first
        }
        if payment != nil {
            // Currency: the payment's own when it sent one (seeded in
            // `init`), otherwise the account's.
            if payment?.currencyCode == nil, let account = sourceAccount {
                amountCurrencyCode = account.currencyCode
            }
            return
        }
        if isCopy {
            // A copied transfer whose destination has since been deleted gets
            // one picked the way switching to "העברה" picks it.
            if kind == .transfer, destinationAccount == nil {
                destinationAccount = transferAccounts.first {
                    $0.persistentModelID != sourceAccount?.persistentModelID
                }
            }
            // The amount arrived in the copy's own currency; keep it.
            return
        }
        if let link = budgetLink {
            // The amount and currency were seeded from the line in `init`;
            // only a missing category (typical for income lines) is filled
            // here, by the line's name when a category of that kind shares it.
            if category == nil {
                category = filteredCategories.first { $0.name == link.item.name }
            }
            return
        }
        if let account = sourceAccount {
            amountCurrencyCode = account.currencyCode
        } else {
            amountCurrencyCode = preferredCurrencyCode
        }
    }

    /// Title, category and account for a card payment, borrowed from how the
    /// user logged earlier payments at the same shop or with the same card
    /// (`PaymentPrefill.resolve`). Two small fetches rather than the whole
    /// ledger: rows that came from payments, and the most recent rows.
    private func primeFromPayment(_ payment: PaymentPrefill) {
        let resolved = resolve(payment)
        title = resolved.title
        category = resolved.category
        sourceAccount = resolved.account
    }

    /// `PaymentPrefill.resolve` against the ledger — shared by this sheet's
    /// own payment and the ones "רישום כולם" logs without a sheet.
    private func resolve(_ payment: PaymentPrefill) -> PaymentPrefill.Resolved {
        var history = FetchDescriptor<Transaction>(
            predicate: #Predicate { $0.deletedAt == nil && ($0.paymentMerchant != nil || $0.paymentCardName != nil) },
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        history.relationshipKeyPathsForPrefetching = [\.category, \.account]
        var recent = FetchDescriptor<Transaction>(
            predicate: #Predicate { $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        recent.fetchLimit = PaymentPrefill.recentRowLimit
        recent.relationshipKeyPathsForPrefetching = [\.category]

        return PaymentPrefill.resolve(
            payment,
            paymentHistory: (try? modelContext.fetch(history)) ?? [],
            recent: (try? modelContext.fetch(recent)) ?? [],
            accounts: selectableAccounts,
            categories: (try? modelContext.fetch(FetchDescriptor<Category>())) ?? []
        )
    }

    // MARK: - Smart logging

    private enum SuggestedField { case category, account }

    /// A new entry with nothing handed in: not an edit, a copy, a card
    /// payment or a budget line, each of which arrives filled already. The
    /// widget's income / expense buttons count as plain.
    private var isPlainNewEntry: Bool {
        editingTransaction == nil && budgetLink == nil && !isCopy && payment == nil
    }

    /// The chips show on an untouched sheet only; the moment the user starts
    /// an entry of their own they'd just be in the way.
    private var showsLikelyNow: Bool {
        isPlainNewEntry && kind != .transfer && !likelyNow.isEmpty
            && title.isEmpty && amount == 0 && touchedFields.isEmpty
    }

    private var titleCompletions: [EntrySuggestion] {
        guard isPlainNewEntry, let transactionKind = kind.transactionKind,
              title != completionsDismissedFor
        else { return [] }
        return EntrySuggester.completions(prefix: title, kind: transactionKind, in: precedents)
    }

    /// The recent rows (the same window the Apple Pay matcher reads), as
    /// values. Category and account are prefetched: `EntryPrecedent` reads
    /// both, and one fault per row would stall the sheet's opening.
    private func loadPrecedents() {
        var recent = FetchDescriptor<Transaction>(
            predicate: #Predicate { $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        recent.fetchLimit = PaymentPrefill.recentRowLimit
        recent.relationshipKeyPathsForPrefetching = [\.category, \.account]
        precedents = ((try? modelContext.fetch(recent)) ?? []).compactMap { EntryPrecedent($0) }
        likelyNow = EntrySuggester.likelyNow(at: .now, in: precedents)
    }

    /// Fills the category and account from earlier entries with this title,
    /// leaving alone whatever the user picked by hand. A title with no
    /// history may still suggest its category by name ("שופרסל").
    private func applyTitleMatch() {
        guard let transactionKind = kind.transactionKind else {
            titleMatch = nil
            return
        }
        let match = EntrySuggester.match(title: title, kind: transactionKind, in: precedents)
        titleMatch = match
        if !touchedFields.contains(.category) {
            if let match, let matched = liveCategory(match.categoryID, kind: transactionKind) {
                category = matched
            } else if match == nil, category == nil,
                      let name = EntrySuggester.guessedCategoryName(forTitle: title, kind: transactionKind) {
                category = categories.first { $0.kind == transactionKind && $0.name == name }
            }
        }
        if !touchedFields.contains(.account), let match, let account = liveAccount(match.accountID) {
            sourceAccount = account
        }
    }

    /// A completion picked: its title, then the same fill as typing it.
    private func pickCompletion(_ suggestion: EntrySuggestion) {
        title = suggestion.title
        completionsDismissedFor = suggestion.title
        applyTitleMatch()
    }

    /// A "likely now" chip: the whole entry, amount included. Choosing the
    /// chip is choosing that entry, so it overrides anything prefilled.
    private func pickLikelyNow(_ suggestion: EntrySuggestion) {
        kind = SheetKind(suggestion.kind)
        title = suggestion.title
        completionsDismissedFor = suggestion.title
        titleMatch = suggestion
        if let matched = liveCategory(suggestion.categoryID, kind: suggestion.kind) {
            category = matched
        }
        if let account = liveAccount(suggestion.accountID),
           account.persistentModelID != sourceAccount?.persistentModelID {
            pendingAmountCurrency = suggestion.currencyCode
            sourceAccount = account
        }
        amount = suggestion.usualAmount
        amountCurrencyCode = suggestion.currencyCode
    }

    private func liveCategory(_ id: PersistentIdentifier?, kind: TransactionKind) -> Category? {
        guard let id else { return nil }
        return categories.first { $0.persistentModelID == id && $0.kind == kind }
    }

    /// Only an account the sheet could offer: not deleted, and one an income
    /// or expense can be booked in.
    private func liveAccount(_ id: PersistentIdentifier?) -> Account? {
        guard let id else { return nil }
        return selectableAccounts.first { $0.persistentModelID == id }
    }

    private func suggestionLook(_ suggestion: EntrySuggestion) -> EntrySuggestionLook {
        guard let category = liveCategory(suggestion.categoryID, kind: suggestion.kind) else {
            return EntrySuggestionLook()
        }
        return EntrySuggestionLook(symbolName: category.symbolName, colorHex: category.colorHex)
    }

    /// Done with this sheet: in a queue of payments, on to the next one;
    /// otherwise close.
    private func finish() {
        if let queueStep {
            queueStep.onFinish()
        } else {
            dismiss()
        }
    }

    /// "רישום כולם": log every waiting payment that already has what it
    /// needs, put the rest back in line, then finish this one — saved like a
    /// normal confirm if it's complete, otherwise left open with a note, as
    /// the first one needing the user. The payments put back follow in the
    /// same `PaymentQueueSheet`, one at a time.
    private func logAllPayments() {
        let fx = fxSnapshots.first
        var logged: [PaymentPrefill] = []
        var incomplete: [PaymentPrefill] = []
        for waiting in paymentRouter.takeAll() {
            // One at a time, so a payment logged a moment ago counts as
            // history for the next one at the same shop.
            if PaymentLogger.log(waiting, resolve(waiting), fxSnapshot: fx, in: modelContext) != nil {
                logged.append(waiting)
            } else {
                incomplete.append(waiting)
            }
        }
        paymentRouter.putBack(incomplete)
        logged.forEach { PaymentNotifier.clear($0) }
        do {
            try modelContext.save()
        } catch {
            // The rows are still in the context, so a later save may bring
            // them in; the log is how anyone would know this one failed.
            PaymentInbox.log(.failure("batch save: \(error.localizedDescription)"))
        }
        queueStep?.onLoggedOthers(logged.count)
        for _ in logged {
            ProgressService.recordTransactionLogged(in: modelContext)
        }

        if canConfirm {
            // The sound and the glow come with this one's confirm.
            handleConfirm()
        } else {
            if !logged.isEmpty { CelebrationFeedback.shared.play(.transactionLogged) }
            withAnimation { batchLoggedCount = logged.count }
        }
    }

    /// Whether to suggest the Apple Pay shortcut on this opening: only on a
    /// plain new transaction (not an edit, a copy, a budget line, or a sheet
    /// the shortcut itself opened), at most once per launch, never after the
    /// user said so — and never once a payment has come in through the
    /// shortcut, since by then it's clearly set up.
    private func shouldOfferApplePayTip() -> Bool {
        guard editingTransaction == nil, budgetLink == nil, !isCopy, payment == nil,
              isApplePayTipEnabled, !ApplePayTip.shownThisLaunch
        else { return false }
        let fromPayments = FetchDescriptor<Transaction>(
            predicate: #Predicate { $0.paymentMerchant != nil || $0.paymentCardName != nil }
        )
        return ((try? modelContext.fetchCount(fromPayments)) ?? 0) == 0
    }

    private func closeApplePayTip(dontShowAgain: Bool) {
        if dontShowAgain { isApplePayTipEnabled = false }
        withAnimation(.easeIn(duration: 0.2)) {
            isShowingApplePayTip = false
        }
    }

    /// The title a logged budget line starts with: its own name when it has
    /// one, otherwise its category's — `canConfirm` needs a title, and the
    /// user shouldn't have to retype what the line already says.
    private static func suggestedTitle(for item: BudgetItem) -> String {
        let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? (item.category?.name ?? "") : name
    }

    /// Flip the transfer's two endpoints in place. Wired to the arrow
    /// between the chips (see `transferSection`) so reversing a transfer is
    /// one tap rather than reopening both menus. Reassigning `sourceAccount`
    /// trips `onChange(of: sourceAccount)` above, which re-pins the amount
    /// currency to the new source — correct, since a transfer's amount is
    /// always denominated in the account the money leaves.
    private func swapTransferAccounts() {
        let previousSource = sourceAccount
        sourceAccount = destinationAccount
        destinationAccount = previousSource
    }

    private func handleConfirm() {
        guard canConfirm else { return }

        let saved: Transaction
        if kind == .transfer {
            guard let source = sourceAccount,
                  let destination = destinationAccount,
                  let destAmount = transferDestAmount
            else { return }
            saved = insertTransfer(source: source, destination: destination, destAmount: destAmount)
        } else {
            guard let account = sourceAccount,
                  let kindModel = kind.transactionKind,
                  let accountAmount = amountInAccountCurrency(amount, account)
            else { return }
            saved = editingTransaction.map { existing in
                applyEdit(to: existing, account: account, kindModel: kindModel, accountAmount: accountAmount)
            } ?? insertNew(account: account, kindModel: kindModel, accountAmount: accountAmount)
            // Commit the staged files onto the saved row (insert new picks,
            // delete ones the user removed). Transfers skip this — they have
            // no attachments section, so `attachmentDrafts` is always empty.
            applyAttachments(to: saved)
        }

        try? modelContext.save()

        // XP for logging, but only for a *new* row. An edit is bookkeeping
        // hygiene rather than new activity, and paying for it would make
        // "open a transaction and save it again" a way to farm points.
        if editingTransaction == nil {
            ProgressService.recordTransactionLogged(in: modelContext)
            // The small two-note chime and tap, landing with the confirm
            // glow below. New rows only, by the same rule as the XP: an edit
            // is housekeeping, not a moment.
            CelebrationFeedback.shared.play(.transactionLogged)
        }

        onSaved?(saved)

        // Light the themed glow (driven by `hasConfirmed`), then dismiss
        // once it's registered. The short delay also lets the slider's
        // checkmark snap in before the sheet slides away.
        hasConfirmed = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            finish()
        }
    }

    /// Insert a transfer row and move the money: debit the source by
    /// `amount` (in the source's own currency) and credit the destination
    /// by `destAmount` (already converted into the destination's
    /// currency). Both figures are stored on the row so the later reversal
    /// (delete) needs no FX. `kind` is left at its default and ignored —
    /// the non-nil `destinationAmount` is what marks the row a transfer.
    private func insertTransfer(source: Account, destination: Account, destAmount: Decimal) -> Transaction {
        let now = Date.now
        source.balance -= amount
        destination.balance += destAmount
        source.lastUpdated = now
        destination.lastUpdated = now

        let transfer = Transaction(
            amount: amount,
            // The user-chosen date (defaults to today); accounts still stamp
            // `lastUpdated = now` above since the balance moved just now.
            date: date,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            note: details.trimmingCharacters(in: .whitespacesAndNewlines),
            currencyCode: amountCurrencyCode,
            // The source's running balance after the debit — same role as
            // an ordinary row's `balanceAfter`, denominated in the source
            // account's currency (which the list reads back from `account`).
            balanceAfter: source.balance,
            account: source,
            destinationAccount: destination,
            destinationAmount: destAmount,
            // The destination's running balance after the credit — the
            // counterpart to `balanceAfter`, in the destination account's
            // own currency, so the list can show both sides of the move.
            destinationBalanceAfter: destination.balance,
            hasTimeOfDay: hasTime
        )
        modelContext.insert(transfer)

        // Money into a replenishable deposit is a sub-deposit with its own
        // term — recorded here, off the transfer that created it, so the user
        // never has to declare the same deposit twice.
        DepositLadderService.registerFunding(for: transfer, in: modelContext)

        return transfer
    }

    /// Insert a brand-new transaction and roll the account balance.
    private func insertNew(account: Account, kindModel: TransactionKind, accountAmount: Decimal) -> Transaction {
        // Roll the balance with the transaction in the account's own
        // currency: income adds, expense subtracts. `accountAmount` is
        // already converted if the user typed a different currency.
        applyEffect(kindModel, accountAmount, to: account)
        account.lastUpdated = .now

        // The transaction keeps the *original* amount and currency the
        // user typed, so foreign-currency rows still read as such in
        // the history. `balanceAfter` snapshots the resulting account
        // balance so the row can show the running balance the user
        // actually saw at the moment of entry.
        let transaction = Transaction(
            amount: amount,
            kind: kindModel,
            date: date,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            note: details.trimmingCharacters(in: .whitespacesAndNewlines),
            currencyCode: amountCurrencyCode,
            balanceAfter: account.balance,
            category: category,
            account: account,
            hasTimeOfDay: hasTime
        )
        if let budgetLink {
            transaction.budgetItem = budgetLink.item
            transaction.budgetOccurrenceDate = budgetLink.occurrenceDay
        }
        if let payment {
            transaction.paymentMerchant = payment.trimmedMerchant
            transaction.paymentCardName = payment.trimmedCardName
        }
        modelContext.insert(transaction)
        return transaction
    }

    /// Update an existing transaction. The net balance change is "new
    /// effect minus old effect": we first reverse the row's *original*
    /// impact on its old account (read off the row before we mutate it),
    /// then apply the freshly-entered impact to the chosen account. When
    /// the account is unchanged this collapses to just the delta; when it
    /// changes, the old account is made whole and the new one absorbs the
    /// full amount. The row's `date` is updated too, so editing can correct
    /// when the transaction happened (still bounded to today or earlier).
    private func applyEdit(to existing: Transaction, account: Account, kindModel: TransactionKind, accountAmount: Decimal) -> Transaction {
        // Reverse first — `balanceEffect` reads the row's *current* (old)
        // amount/kind/currency and account, so it has to run before the
        // fields below are overwritten.
        if let oldAccount = existing.account,
           let oldEffect = existing.balanceEffect(using: fxSnapshots.first) {
            oldAccount.balance -= oldEffect
            oldAccount.lastUpdated = .now
        }

        applyEffect(kindModel, accountAmount, to: account)
        account.lastUpdated = .now

        existing.amount = amount
        existing.kind = kindModel
        existing.date = date
        existing.hasTimeOfDay = hasTime
        existing.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        existing.note = details.trimmingCharacters(in: .whitespacesAndNewlines)
        existing.currencyCode = amountCurrencyCode
        existing.category = category
        existing.account = account
        existing.balanceAfter = account.balance
        return existing
    }

    /// Apply a signed amount to an account's balance: income adds,
    /// expense subtracts. Shared by the insert and edit paths so the
    /// sign convention lives in one place.
    private func applyEffect(_ kind: TransactionKind, _ accountAmount: Decimal, to account: Account) {
        switch kind {
        case .income:  account.balance += accountAmount
        case .expense: account.balance -= accountAmount
        }
    }

    /// Reconcile the staged attachment drafts with the row's persisted
    /// attachments:
    ///   * **delete** any existing attachment the user removed (present on
    ///     the row but no longer backing a draft),
    ///   * **insert** any brand-new pick (a draft with no `existing` row),
    ///   * leave kept ones untouched.
    /// For a brand-new transaction the row has no attachments yet, so this
    /// collapses to "insert every draft".
    private func applyAttachments(to transaction: Transaction) {
        let keptIDs = Set(attachmentDrafts.compactMap { $0.existing?.persistentModelID })
        for attachment in transaction.attachments ?? [] where !keptIDs.contains(attachment.persistentModelID) {
            modelContext.delete(attachment)
        }
        for draft in attachmentDrafts where draft.existing == nil {
            // Setting `transaction:` wires the inverse relationship, so the
            // file shows up in `transaction.attachments` immediately.
            let attachment = TransactionAttachment(
                filename: draft.filename,
                data: draft.data,
                typeIdentifier: draft.typeIdentifier,
                transaction: transaction
            )
            modelContext.insert(attachment)
        }
    }
}

// MARK: - Payment source

/// One quiet line above the form of a sheet opened by a card payment, saying
/// where the pre-filled values came from — so a merchant name the user didn't
/// type doesn't look like a bug, and a missing amount reads as "the card
/// didn't send one" rather than "the app lost it".
///
/// When a detail is missing it also offers what the shortcut actually sent,
/// field by field. An empty field is almost always the automation's action
/// not being connected to the payment (see `ApplePaySetupView`), and this is
/// how that shows up on the phone instead of as a silent blank.
private struct PaymentSourceBanner: View {
    let payment: PaymentPrefill

    private var isMissingSomething: Bool {
        (payment.amount ?? 0) <= 0 || payment.trimmedMerchant == nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Label {
                Text(message)
            } icon: {
                Image(systemName: "wave.3.right.circle.fill")
                    .foregroundStyle(Theme.Colors.accent)
            }

            if isMissingSomething {
                DisclosureGroup("מה התקבל מהקיצור") {
                    VStack(alignment: .leading, spacing: 2) {
                        ReceivedField(label: "סכום", value: payment.rawAmount)
                        ReceivedField(label: "בית עסק", value: payment.merchant)
                        ReceivedField(label: "כרטיס", value: payment.cardName)
                    }
                    .padding(.top, Theme.Spacing.xs)
                }
            }
        }
        .font(Theme.Typography.caption)
        .foregroundStyle(Theme.Colors.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var message: String {
        // Parked on arrival: the setup is known to work, so this one simply
        // came without details. The time is the only clue to which it was.
        if !payment.hasPaymentDetails, payment.isSkipped {
            let time = payment.receivedAt.formatted(
                .dateTime.day().month().hour().minute().locale(Locale(identifier: "he_IL"))
            )
            return payment.possibleDuplicate == true
                ? String(localized: "הגיע בלי פרטים (\(time)), סמוך לתשלום אחר. אם זה אותו תשלום — בטלו; אם לא — השלימו את הפרטים.")
                : String(localized: "הגיע בלי פרטים (\(time)). אם שילמתם אז — השלימו סכום ובית עסק; אם לא — בטלו.")
        }
        guard payment.receivedAnything else {
            return String(localized: "התשלום הגיע בלי פרטים — ודאו שכל שדה בפעולה ״רישום תשלום״ מחובר למשתנה ״עסקה״ (Transaction).")
        }
        let base: String
        if let card = payment.trimmedCardName {
            // "בכרטיס" before the name: the prefix ב can't attach to a
            // Latin card name ("בVisa").
            base = String(localized: "מולא מתשלום בכרטיס \(card)")
        } else {
            base = String(localized: "מולא מתשלום בכרטיס")
        }
        guard payment.amount == nil || payment.amount == 0 else { return base }
        return base + " · " + String(localized: "הסכום לא התקבל, יש להזין אותו")
    }
}

/// One line of "what the shortcut sent": the field's name and its raw value,
/// or "ריק" when nothing came through.
private struct ReceivedField: View {
    let label: LocalizedStringKey
    let value: String?

    private var trimmed: String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Text(label)
            Text(verbatim: "·")
            if let trimmed {
                Text(verbatim: trimmed)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .textSelection(.enabled)
            } else {
                Text("ריק")
            }
        }
    }
}

/// The frozen "N מתוך M" of a payment in a queue — see `queueCounts`.
private struct QueueCounts {
    let position: Int
    let total: Int
}

// MARK: - Budget link

/// The scheduled occurrence a new row is logging — see
/// `NewTransactionSheet.init(logging:occurrenceDay:)`.
private struct BudgetLink {
    let item: BudgetItem
    /// Start of the scheduled day.
    let occurrenceDay: Date
}

/// Identifies the month and category the budget indicator is reading; see
/// `NewTransactionSheet.refreshBudgetBaseline`.
private struct BudgetBaselineKey: Equatable {
    let categoryID: PersistentIdentifier?
    let month: Date?
}

// MARK: - Sheet-local kind

/// The three options shown in the segmented picker. Stored separately
/// from `TransactionKind` so the sheet can model "transfer" without
/// polluting the persistence-level enum (which `Category` and `BudgetItem`
/// share, and where a third case would be meaningless — see CLAUDE.md).
/// A confirmed transfer persists as a single `Transaction` flagged by its
/// `destinationAmount` (`Transaction.isTransfer`), not as a new kind.
enum SheetKind: String, CaseIterable, Identifiable {
    case income
    case expense
    case transfer

    var id: String { rawValue }

    /// Bridge *up* from the persistence-level enum, used when seeding the
    /// sheet to edit an existing row. Transfers are delete-only (never
    /// reopened for editing), so `.transfer` is unreachable here.
    init(_ kind: TransactionKind) {
        switch kind {
        case .income:  self = .income
        case .expense: self = .expense
        }
    }

    var hebrewLabel: String {
        switch self {
        case .income:   return "הכנסה"
        case .expense:  return "הוצאה"
        case .transfer: return "העברה בין חשבונות"
        }
    }

    /// Bridge to the persistence-level enum. Nil for transfer — it isn't
    /// an income/expense kind; the confirm path handles it separately and
    /// stores it as a transfer row.
    var transactionKind: TransactionKind? {
        switch self {
        case .income:   return .income
        case .expense:  return .expense
        case .transfer: return nil
        }
    }
}

// MARK: - Staggered appearance modifier

/// Adds a small fade + slide-in delay per section so the sheet body
/// reads as a single staggered motion instead of a hard cut. Index is
/// 0-based; each step adds ~60ms of delay.
private struct AppearStagger: ViewModifier {
    let index: Int
    let visible: Bool

    func body(content: Content) -> some View {
        content
            .opacity(visible ? 1 : 0)
            .offset(y: visible ? 0 : 12)
            .animation(
                .spring(response: 0.5, dampingFraction: 0.85)
                    .delay(Double(index) * 0.06),
                value: visible
            )
    }
}

private extension View {
    func appearStagger(index: Int, visible: Bool) -> some View {
        modifier(AppearStagger(index: index, visible: visible))
    }
}

// MARK: - Transfer flow arrow

/// The flowing arrow shown between the two transfer chips: three chevrons
/// that "march" toward the destination to suggest money crossing over.
///
/// When `onSwap` is provided the arrow doubles as a **swap control** — a
/// tap flips the transfer's source and destination and spins the arrow a
/// full turn as confirmation, so the user can reverse a transfer without
/// reopening both pickers. Left a non-interactive decoration (and
/// `accessibilityHidden`, since the chips carry the meaning) when nil.
///
/// Pinned to LTR internally so the chevrons always point the same visual
/// direction regardless of the sheet's RTL environment (SF directional
/// symbols otherwise auto-mirror). When `animated` is false (Reduce
/// Motion) it renders a single static, dimmed set and the spin is dropped.
private struct TransferFlowArrow: View {
    let animated: Bool
    /// Invoked on tap to swap the two endpoints. Nil keeps the arrow a
    /// purely decorative, non-interactive element.
    var onSwap: (() -> Void)? = nil

    /// Accumulated full turns. Each tap bumps it so the `rotationEffect`
    /// keeps spinning the same way on repeated taps; a multiple of 360°
    /// leaves the chevrons pointing source → destination as before — the
    /// captions and flow direction are fixed, only the accounts swap.
    @State private var turns: Int = 0

    var body: some View {
        if let onSwap {
            Button {
                if animated {
                    withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
                        turns += 1
                    }
                } else {
                    turns += 1
                }
                onSwap()
            } label: {
                arrow
                    // A 44×44 hit target around the small chevrons so the
                    // swap is comfortably tappable (HIG minimum).
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            // No longer pure decoration: expose it to VoiceOver as the
            // swap affordance it now is.
            .accessibilityLabel(Text("החלפת כיוון ההעברה"))
            .accessibilityHint(Text("מחליף בין חשבון המקור לחשבון היעד"))
        } else {
            arrow.accessibilityHidden(true)
        }
    }

    /// The marching chevrons, pinned LTR and rotated by the accumulated
    /// turns. Shared by the interactive and decorative paths.
    private var arrow: some View {
        Group {
            if animated {
                // PhaseAnimator with no trigger loops through the phases
                // forever, giving a continuous marching highlight.
                PhaseAnimator([0, 1, 2]) { phase in
                    chevrons(highlight: phase)
                }
            } else {
                chevrons(highlight: nil)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .rotationEffect(.degrees(Double(turns) * 360))
    }

    private func chevrons(highlight: Int?) -> some View {
        HStack(spacing: 1) {
            ForEach(0..<3) { index in
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.Colors.accent)
                    // Brighten the marching chevron; the highlight walks
                    // right-to-left (2 → 0) so motion reads source →
                    // destination, matching the RTL chip order.
                    .opacity(opacity(for: index, highlight: highlight))
            }
        }
        .frame(width: 44)
    }

    private func opacity(for index: Int, highlight: Int?) -> Double {
        guard let highlight else { return 0.55 }
        return index == (2 - highlight) ? 1 : 0.3
    }
}

#Preview {
    NewTransactionSheet(onSaved: nil)
        .modelContainer(
            for: [
                UserProfile.self, Account.self, Holding.self, Category.self,
                Transaction.self, TransactionAttachment.self, BudgetItem.self, Goal.self, FXRateSnapshot.self
            ],
            inMemory: true
        )
}
