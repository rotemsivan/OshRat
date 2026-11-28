import SwiftUI
import SwiftData
import StoreKit

/// The dashboard.
///
/// All visual decisions — colours, fonts, spacing, card shape — come
/// from `Theme`. Sections, top to bottom:
///   1. Greeting (with name; in DEBUG, the admin panel's hammer next to it).
///   2. Assets — combined hero balance in the preferred currency +
///      per-account rows.
///   3. Budget — combined planned monthly income, needs, wants, net.
///   4. This month — combined actual income, expense, net.
///
/// Cross-currency totals use cached Frankfurter FX rates (see
/// `FXRatesService`). On first appearance we kick off a refresh if
/// the cached snapshot is stale or missing; the rest of the view
/// reads from the cache via `@Query`.
struct HomeView: View {
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \UserProfile.createdAt) private var profiles: [UserProfile]
    // Live rows only — soft-deleted accounts/transactions sit in
    // "Recently Deleted" (see `TrashService`) until restored or purged,
    // so every dashboard total ignores them.
    @Query(filter: #Predicate<Account> { $0.deletedAt == nil }, sort: \Account.name)
    private var accounts: [Account]
    @Query(filter: #Predicate<Transaction> { $0.deletedAt == nil }, sort: \Transaction.date, order: .reverse)
    private var transactions: [Transaction]
    /// Soft-deleted accounts, surfaced only as a count so the assets card
    /// can offer a "Recently Deleted" entry when there's something to recover.
    @Query(filter: #Predicate<Account> { $0.deletedAt != nil })
    private var deletedAccounts: [Account]
    @Query private var budgetItems: [BudgetItem]
    /// Live transactions that log a scheduled budget occurrence — what tells
    /// the budget reminder a line is already taken care of. Its own narrow
    /// query rather than a pass over `transactions`, which is the whole ledger.
    @Query(filter: #Predicate<Transaction> { $0.deletedAt == nil && $0.budgetOccurrenceDate != nil })
    private var budgetLoggedTransactions: [Transaction]
    /// XP / streak standing. A `@Query` rather than a one-off fetch so the
    /// dashboard card and the level-up toast both re-render the moment
    /// `ProgressService` writes — including when the write came from inside a
    /// sheet that's busy dismissing itself. Sorted oldest-first to match the
    /// row `ProgressService` resolves to.
    @Query(sort: \UserProgress.createdAt, order: .forward)
    private var progressRows: [UserProgress]
    /// Sorted newest first so `fxSnapshots.first` is always the freshest
    /// cached snapshot (or nil if we've never successfully fetched).
    @Query(sort: \FXRateSnapshot.fetchedAt, order: .reverse) private var fxSnapshots: [FXRateSnapshot]

    @State private var selectedTab: HomeBottomBar.Tab = HomeView.initialTab
    /// The transactions list's filters, owned here rather than by the list.
    /// Switching tabs rebuilds the branch below, which used to wipe them — a
    /// glance at the dashboard shouldn't cost the user the filter they just
    /// set. Lives for the session; see `TransactionFilters`.
    @State private var transactionFilters = TransactionFilters()
    @State private var editingAccount: Account?
    /// Drives the "חשבון חדש" sheet from the assets card's add button.
    /// Boolean rather than item-based because the sheet seeds its own
    /// fresh draft — there's no existing account to hand it.
    @State private var isAddingAccount: Bool = false
    /// Drives the "תנועה חדשה" sheet. Boolean rather than an item-based
    /// trigger because the sheet builds its own draft internally; we
    /// just need to know "is it open or closed".
    @State private var isAddingTransaction: Bool = false
    /// Drives the budget editor sheet. Boolean for the same reason as
    /// `isAddingTransaction` — the sheet sources its own data via
    /// `@Query` and doesn't need a per-presentation seed value.
    @State private var isEditingBudget: Bool = false
    /// Drives the "Recently Deleted" sheet, opened from the assets card
    /// when there are soft-deleted accounts to recover.
    @State private var isShowingRecentlyDeleted: Bool = false
    /// Drives the wardrobe. Owned here because two tabs open it — the
    /// dashboard's greeting rat and the profile picture — and a level-up
    /// toast that unlocked an item does too.
    @State private var isShowingWardrobe: Bool = HomeView.opensWardrobeAtLaunch
    /// Which rat opened the wardrobe, so it zooms out of the right one.
    @State private var wardrobeEntryPoint: WardrobeEntryPoint = .greeting
    /// Shared by the rats the wardrobe zooms out of and the zoom itself.
    @Namespace private var wardrobeTransition
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The period the budget card shows: the card's segmented control picks
    /// the unit (month/year) and the surrounding carousel steps the anchor
    /// back and forward in time — same vocabulary as the Analytics roadmap.
    /// Lives here because HomeView builds the report.
    @State private var budgetPeriod: AnalyticsPeriod = .current()
    /// Drives the budget-overrun alert. Raised at most **once per calendar
    /// month** — the card's inline banner carries the warning from then on.
    @State private var overrunAlertPresented: Bool = false
    /// The month whose overrun has already been announced, as "2026-9".
    ///
    /// Persisted in `UserDefaults` rather than held in `@State`: a session
    /// latch still re-fired the alert on every cold launch, which is the
    /// nagging the user saw. Once told that *this* month is over budget,
    /// the user doesn't need telling again — but a new month re-arms it,
    /// so the next breach still gets its one alert. Device-local UI state,
    /// so it stays out of `UserProfile` (and out of a later iCloud sync).
    @AppStorage("acknowledgedOverrunMonth") private var acknowledgedOverrunMonth: String = ""

    /// The matured deposit currently being asked about, if any. Item-based so
    /// the sheet always has a deposit to talk about, and so dismissing clears
    /// the queue position in one place.
    @State private var depositAwaitingPayout: Account?
    /// Deposits the user said "לא עכשיו" to. Session-scoped on purpose: the
    /// reminder is meant to come back, just not immediately — a new launch
    /// asks again. (Contrast the overrun alert, which is latched for the whole
    /// month in `UserDefaults`; that one is a warning, this one is a task
    /// that still needs doing.)
    @State private var postponedDeposits: Set<PersistentIdentifier> = []
    /// The deposit whose read-only detail sheet is open, if any. Item-based
    /// like the maturity prompt, so the sheet always has a deposit to describe
    /// and dismissing clears it in one place.
    @State private var depositShowingInfo: Account?
    /// The deposit paid out automatically this launch, surfaced as a quiet
    /// confirmation so money never moves without the user being told.
    @State private var autoPaidDeposit: Account?
    /// How many *other* deposits were paid out in the same pass. Rare (it
    /// takes two deposits maturing on the same day, both set to automatic)
    /// but the confirmation would otherwise report one transfer when several
    /// happened.
    @State private var autoPaidExtraCount: Int = 0

    /// The budget occurrence a reminder toast tap is logging. Presented from
    /// here (not the calendar) because the toast plays over every tab.
    @State private var budgetLogRequest: BudgetLogRequest?
    /// XP earned and not yet shown — see the `totalXP` watcher in `body`.
    @State private var xpGain: XPGain?
    /// This version's "מה חדש" sheet, raised once after an update.
    @State private var whatsNewRelease: WhatsNewRelease?
    /// The App Store rating prompt, asked for after a level-up (see
    /// `askForReviewIfDue`).
    @Environment(\.requestReview) private var requestReview
    /// The level badge's measured height, so the greeting can keep its text
    /// clear of it at the accessibility sizes (see `badgeClearance`).
    @State private var levelBadgeHeight: CGFloat = 0
    /// A card payment from the Wallet automation, being logged in a
    /// pre-filled sheet. Taken from `paymentRouter`, which only parks it.
    @State private var paymentRequest: PaymentPrefill?
    /// Where `LogPaymentIntent` leaves a payment. Read in `body`, so
    /// Observation re-runs the `onChange` below the moment one arrives.
    private let paymentRouter = IncomingPaymentRouter.shared
    /// Set while the payments sheet is (or was just) up, so the gate doesn't
    /// re-present a line the user swiped away. Cleared by a new payment or
    /// the app coming back to the front.
    @State private var arePaymentsSnoozed = false
    /// Where `ContentView` parks the widget's "new transaction" link. Opening
    /// the sheet the moment the URL arrives collided with launch-time alerts
    /// (overrun, auto payout), and one of the two was silently dropped — so
    /// it waits there until the screen is free.
    private let linkRouter = DeepLinkRouter.shared
    /// Notifications that arrived while the app was open, shown as toasts.
    private let noticeCenter = InAppNoticeCenter.shared
    /// The deposit settle pass found the screen busy and should run again
    /// once it clears. See `settleMaturedDeposits`.
    @State private var isDepositSettleDeferred = false
    /// Start of today, for the budget reminder. State rather than read from
    /// `.now` on each render so that a day rolling over while the app is open
    /// actually re-renders — nothing else would prompt one at midnight.
    @State private var today: Date = BudgetReminderService.calendar.startOfDay(for: .now)
    /// The time the quiet-day prompt and the rat's mood judge by. Ticked at
    /// 17:00 and 19:00 (and on every activation), so both change in an app
    /// left open into the evening.
    @State private var reminderClock: Date = .now
    /// Bumped on every activation, so the evening reminders are rescheduled
    /// then too — the user may have allowed notifications in Settings meanwhile.
    @State private var activationCount = 0
    @AppStorage(DailyReminderService.isEnabledKey) private var isEveningReminderEnabled = true
    #if DEBUG
    /// The admin panel's forced mood (`MascotMoodScenario`); empty follows the data.
    @AppStorage(MascotMoodScenario.storageKey) private var debugMoodScenario = ""
    #endif

    var body: some View {
        ZStack {
            Theme.Colors.background.ignoresSafeArea()

            // The two tab branches share the outer chrome (background,
            // bottom bar, FAB, sheets). Picking inside the ZStack keeps
            // the safeAreaInset and overlay below from re-rendering on
            // every tab swap.
            Group {
                switch selectedTab {
                case .home:
                    dashboardScroll
                case .transactions:
                    NavigationStack {
                        TransactionsListView(filters: transactionFilters)
                    }
                case .analytics:
                    NavigationStack {
                        AnalyticsView()
                    }
                case .calendar:
                    NavigationStack {
                        BudgetCalendarView()
                    }
                case .profile:
                    NavigationStack {
                        ProfileView(
                            wardrobeTransition: wardrobeTransition,
                            onOpenWardrobe: { openWardrobe(from: .profilePicture) },
                            mood: mascotMood.mood
                        )
                    }
                }
            }
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.2), value: selectedTab)
        }
        .safeAreaInset(edge: .bottom) {
            HomeBottomBar(
                selection: $selectedTab,
                calendarHasReminder: BudgetReminderService.needsAttention(budgetDueToday, on: today)
            )
                .padding(.horizontal, Theme.Spacing.md)
                // The home button pops above the bar by half its
                // diameter — reserve that headroom in the inset so
                // the popped portion isn't clipped by the scroll
                // content above.
                .padding(.top, HomeBottomBar.homeButtonDiameter / 2)
                .padding(.bottom, Theme.Spacing.sm)
        }
        // The FAB hovers above the bottom bar in the visual right
        // corner. `.bottomLeading` is intentional: the app is RTL
        // Hebrew, so leading maps to the visual right edge — that's
        // the corner the user reaches with their thumb.
        .overlay(alignment: .bottomLeading) {
            FloatingAddButton {
                isAddingTransaction = true
            }
            // Lift the FAB high enough that it reads as a separate
            // floating element from the bottom bar — clearing both
            // the bar's height *and* the home button that pops out
            // of its notch, with a generous gap on top so they don't
            // visually touch. The figure lives on `HomeBottomBar` so the
            // scrolling screens can derive their bottom clearance from the
            // same number.
            .padding(.leading, Theme.Spacing.lg)
            .padding(.bottom, HomeBottomBar.floatingButtonBottomPadding)
        }
        // Celebrations — level-ups and unlocked achievements — play at the
        // shell level, not on the dashboard: the XP behind one was almost
        // certainly earned in a sheet on top of some other tab, and the user
        // should see it wherever they are. The toast pops the queue itself
        // once it has finished animating out, and the next one follows.
        //
        // It waits out any sheet or alert presented from here: an overlay on
        // this view sits *under* them, so a toast mounted then would play its
        // whole run unseen and pop the queue — which is how a deposit's
        // maturity prompt used to eat a batch of retroactive level-ups.
        // Unmounting mid-run is safe: the toast leaves the queue alone when
        // its task is cancelled, so the celebration replays once the way is
        // clear.
        //
        // The budget reminder shares the slot and waits its turn behind any
        // celebration, so the two banners never stack or talk over each other.
        .overlay(alignment: .top) {
            if !isPresentingModal {
                // Points first: a level-up is the *result* of the points, so
                // its toast reads best right after the bar has filled.
                if let xpGain {
                    XPGainToast(gain: xpGain, onDismiss: { self.xpGain = nil })
                } else if let celebration = progressRows.first?.nextCelebration {
                    CelebrationToast(
                        celebration: celebration,
                        // An achievement's toast leads to the shelf it now sits on.
                        onOpenAchievements: { selectedTab = .profile },
                        onOpenWardrobe: { openWardrobe(from: .toast) },
                        onDismiss: {
                            ProgressService.dismissCelebration(celebration, in: modelContext)
                            if case .levelUp(let level) = celebration {
                                askForReviewIfDue(afterReaching: level)
                            }
                        }
                    )
                } else if let notice = noticeCenter.next {
                    // A notification that arrived while the app was open.
                    InAppNoticeToast(
                        notice: notice,
                        onOpen: { isAddingTransaction = true },
                        onDismiss: { noticeCenter.dismiss(notice) }
                    )
                } else if let reminder = BudgetReminderService.nextReminder(budgetDueToday, on: today) {
                    BudgetReminderToast(
                        reminder: reminder,
                        onOpen: { openReminder(reminder) },
                        onDismiss: {
                            let items = budgetItems.filter { reminder.itemIDs.contains($0.persistentModelID) }
                            BudgetReminderService.markAnnounced(items, on: reminder.day, in: modelContext)
                        }
                    )
                }
            }
        }
        // Every XP award, whatever earned it, raises the total — so watching
        // the total catches them all without each write point announcing
        // itself. `nil` on either side is a row appearing or being wiped (a
        // first launch, a demo reset), not points earned.
        .onChange(of: progressRows.first?.totalXP) { old, new in
            guard let old, let new, new > old else { return }
            xpGain = xpGain?.merging(upTo: new) ?? XPGain(fromXP: old, toXP: new)
        }
        .sheet(isPresented: $isAddingTransaction) {
            NewTransactionSheet()
        }
        // Apple Pay → the Wallet automation → `LogPaymentIntent` → here.
        // `initial: true` catches a payment that arrived on a cold launch,
        // before this view existed. The payment is only taken once nothing
        // else is up: presenting a sheet while another sheet or an alert is
        // being presented is silently dropped, and the payment with it. So it
        // waits in the router, and this fires again when the way clears.
        //
        // `isBlockingPayment` only knows this view's own modals; an alert or
        // confirmation raised by a child screen (the calendar's delete, the
        // categories editor) is invisible to it. So the payment also waits
        // until UIKit has nothing presented — polled, since a child's alert
        // closing changes nothing this view observes. Taken from the router
        // only then, so a payment is never lost to a dropped presentation.
        //
        // Showing the line snoozes it (`arePaymentsSnoozed`) until a new
        // payment arrives, the user asks for the skipped ones from the
        // transactions list, or the app comes back to the front. The sheet walks
        // the whole queue itself; the snooze is for when the user swipes it
        // away ("later") — the gate, freed by that very dismissal, would
        // otherwise bring the put-back payment straight up again. Set before
        // presenting, so it can't lose a race with the dismissal.
        .task(id: PaymentGate(pendingID: paymentRouter.pending?.id, isBlocked: isBlockingPayment || arePaymentsSnoozed)) {
            guard !isBlockingPayment, !arePaymentsSnoozed, paymentRouter.pending != nil else { return }
            // The blank new-transaction sheet is the one presentation a
            // payment replaces, so it isn't waited out.
            if !isAddingTransaction {
                while ModalPresentation.isActive {
                    try? await Task.sleep(for: .milliseconds(500))
                    if Task.isCancelled { return }
                }
            }
            guard !isBlockingPayment, let payment = paymentRouter.take() else { return }
            // It's on screen now; its notification has done its job.
            PaymentNotifier.clear(payment)
            arePaymentsSnoozed = true
            guard isAddingTransaction else {
                paymentRequest = payment
                return
            }
            // A payment beats a blank sheet the user left open. Presenting
            // while that one is still sliding away is silently dropped, so
            // wait out its dismissal first.
            isAddingTransaction = false
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                paymentRequest = payment
            }
        }
        // Every waiting payment in one sheet that stays up until the last is
        // done, so the XP they earn shows once, afterwards (`PaymentQueueSheet`).
        .sheet(item: $paymentRequest) { payment in
            PaymentQueueSheet(first: payment)
        }
        .onChange(of: paymentRouter.presentationRequests) { arePaymentsSnoozed = false }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            arePaymentsSnoozed = false
            reminderClock = .now
            activationCount += 1
        }
        // Keep the evening reminders in step with today: scheduled ahead, and
        // today's taken down once something is logged or the day is marked
        // quiet — on this device or, once it syncs in, another one.
        .task(id: EveningReminderKey(
            day: today,
            hasActivityToday: progressRows.first.map { ProgressService.hasActivity(on: .now, progress: $0) } ?? false,
            isQuietToday: progressRows.first.map { ProgressService.isQuietDay(.now, progress: $0) } ?? false,
            isEnabled: isEveningReminderEnabled,
            activation: activationCount
        )) {
            await DailyReminderService.askPermissionOnce()
            await DailyReminderService.reschedule(in: modelContext)
        }
        // Tick the clock at each hour the screen changes by itself if the app
        // is open then: the rat's worry at 17:00, and the quiet-day prompt
        // and the rat's sadness at 19:00.
        .task(id: today) {
            reminderClock = .now
            let hours = Set(MascotMood.clockThresholds + [DailyReminder.hour]).sorted()
            for hour in hours {
                guard let moment = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: today),
                      moment > .now else { continue }
                try? await Task.sleep(for: .seconds(moment.timeIntervalSinceNow))
                if Task.isCancelled { return }
                reminderClock = .now
            }
        }
        .sheet(isPresented: $isEditingBudget) {
            BudgetEditorSheet()
        }
        .sheet(item: $budgetLogRequest) { request in
            if let item = budgetItems.first(where: { $0.persistentModelID == request.itemID }) {
                NewTransactionSheet(logging: item, occurrenceDay: request.occurrenceDay)
            }
        }
        .sheet(isPresented: $isShowingRecentlyDeleted) {
            RecentlyDeletedView()
        }
        // A screen of its own rather than a sheet: the wardrobe grows out of
        // the rat that was tapped (the system zoom transition), and a swipe
        // down shrinks it back into it. Reduce Motion gets the plain
        // presentation instead of the zoom.
        .fullScreenCover(isPresented: $isShowingWardrobe) {
            // `-demoWardrobe` presents before the greeting rat — the zoom's
            // source — is in the window, and UIKit asserts building a morph
            // from a view that isn't there. That flag gets the plain cover.
            if reduceMotion || Self.opensWardrobeAtLaunch {
                WardrobeView()
            } else {
                WardrobeView()
                    .navigationTransition(.zoom(sourceID: wardrobeEntryPoint, in: wardrobeTransition))
            }
        }
        .sheet(isPresented: $isAddingAccount) {
            AccountEditorSheet(
                // Seed the draft in the user's preferred currency, matching
                // the onboarding add button. Nothing is persisted yet, so
                // the currency picker stays editable (unlike the edit flow
                // below, which locks it on an already-saved account).
                draft: AccountDraft(currencyCode: preferredCurrencyCode),
                isNew: true,
                lockCurrency: false,
                // A brand-new deposit can already pick where it pays out.
                // Nothing to exclude — it isn't one of the saved accounts yet.
                payoutCandidates: payoutCandidateOptions(),
                onSave: { draft in addAccount(draft) },
                onCancel: {}
            )
        }
        .sheet(item: $editingAccount) { account in
            AccountEditorSheet(
                draft: AccountDraft(from: account),
                isNew: false,
                // Dashboard edits target a persisted account, so the
                // currency picker is locked here — see AccountEditorSheet
                // for the reasoning. Onboarding leaves it on the default
                // (unlocked) since drafts haven't been committed yet.
                lockCurrency: true,
                // Every other live account is a possible payout target for a
                // deposit. Onboarding feeds the same picker from its drafts.
                payoutCandidates: payoutCandidateOptions(excluding: account),
                onSave: { updated in
                    updated.apply(to: account, in: modelContext)
                },
                onCancel: {}
            )
        }
        // A day rolling over while the app is open (or while it sat in the
        // background) moves the budget reminder on to the new day's lines.
        // `significantTimeChangeNotification` is posted on the main thread at
        // midnight and on time-zone / clock changes.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            today = BudgetReminderService.calendar.startOfDay(for: .now)
        }
        // The widget's quick add (`DeepLink.newTransaction`): `ContentView`
        // receives the URL and parks it in `linkRouter`, and it opens the same
        // sheet as the FAB once nothing else is up — the same wait a card
        // payment gets, so a cold launch from the widget can't collide with a
        // launch-time alert or sheet.
        .task(id: LinkGate(isPending: linkRouter.isNewTransactionPending, isBlocked: isBlockingPayment)) {
            guard linkRouter.isNewTransactionPending, !isBlockingPayment else { return }
            guard !isAddingTransaction else {
                linkRouter.isNewTransactionPending = false
                return
            }
            while ModalPresentation.isActive {
                try? await Task.sleep(for: .milliseconds(500))
                if Task.isCancelled { return }
            }
            guard !isBlockingPayment else { return }
            linkRouter.isNewTransactionPending = false
            isAddingTransaction = true
        }
        // "מה חדש" after an update — once, and only into a clear screen: a
        // waiting payment or the widget's link came first (the user opened
        // the app to *do* something), and a second presentation while one is
        // up is silently dropped. The gate re-fires as the way clears.
        .task(id: WhatsNewGate(isBlocked: isBlockingWhatsNew)) {
            guard !isBlockingWhatsNew, whatsNewRelease == nil else { return }
            let lastSeen = UserDefaults.standard.string(forKey: WhatsNew.lastSeenKey)
            guard let release = WhatsNew.releaseToShow(lastSeen: lastSeen, current: WhatsNew.currentVersion) else {
                // Nothing to say for this version (a fix-only release): it
                // still counts as seen, so the next one compares against it.
                WhatsNew.markSeen()
                return
            }
            // A beat for the dashboard to land before a sheet covers it, and
            // for anything presented from deeper in the tree to show itself.
            try? await Task.sleep(for: .seconds(1))
            while ModalPresentation.isActive {
                try? await Task.sleep(for: .milliseconds(500))
                if Task.isCancelled { return }
            }
            guard !Task.isCancelled, !isBlockingWhatsNew else { return }
            whatsNewRelease = release
        }
        .sheet(item: $whatsNewRelease, onDismiss: { WhatsNew.markSeen() }) { release in
            WhatsNewSheet(release: release)
        }
        // Refresh once per dashboard appearance. The service itself
        // gates on cache freshness, so this is cheap when the cache
        // is still warm.
        .task {
            await FXRatesService.refreshIfNeeded(in: modelContext)
        }
        // Sweep out anything that's sat in "Recently Deleted" past the
        // retention window. Cheap on a hand-entered ledger, so doing it on
        // appearance is plenty — there's no background scheduler in the MVP.
        .task {
            TrashService.purgeExpired(in: modelContext)
        }
        // Load the celebration sounds while nothing is happening, rather than
        // on the first toast (see `CelebrationFeedback.prewarm`).
        .task {
            try? await Task.sleep(for: .seconds(2))
            CelebrationFeedback.shared.prewarm()
        }
        // The achievements pass. The write points run it too, but only this
        // catches what happens with no write at all — a month closing — and
        // it gives a long-standing user their retroactive patches on the
        // first launch after achievements shipped.
        .task {
            ProgressService.evaluateAchievements(in: modelContext)
        }
        // Heal rows that predate the "deposits can't be favourite" rule. The
        // write paths all enforce it now, so this only ever fires once, for a
        // savings account starred before the rule existed — after which the
        // guard above keeps it clear.
        .task {
            let healed = accounts.reduce(into: false) { changed, account in
                changed = account.clearFavoriteIfNotAllowed() || changed
            }
            if healed { try? modelContext.save() }
        }
    }

    /// Dashboard branch of the tab switch — the original home-screen
    /// scroll view, just lifted into its own property so the tab
    /// switch in `body` reads as a flat picker between two surfaces.
    private var dashboardScroll: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                headerRow

                AssetsSummaryCard(
                    accounts: accounts,
                    preferredCurrencyCode: preferredCurrencyCode,
                    fxSnapshot: fxSnapshots.first,
                    onEditAccount: { account in
                        editingAccount = account
                    },
                    onDeleteAccount: { account in
                        // Soft delete: the account is hidden (and drops out
                        // of every total) but kept for recovery from
                        // "Recently Deleted". `withAnimation` wraps the
                        // mutation so the @Query refire animates the row
                        // out instead of a hard cut. Its holdings and
                        // transactions stay attached for a later restore.
                        withAnimation {
                            TrashService.softDelete(account)
                            try? modelContext.save()
                        }
                    },
                    onToggleFavorite: { account in
                        // Enforce the "at most one favourite" rule here
                        // rather than in the card — the card only knows
                        // about the row it owns. Toggling off clears the
                        // flag without picking a replacement, since the
                        // sheet falls back to `accounts.first` anyway.
                        // Deposits are excluded from the star entirely
                        // (`AccountType.allowsFavorite`). The card doesn't
                        // offer the swipe for one, so this is belt-and-braces
                        // — but it keeps the invariant true at the write point
                        // rather than resting on a view remembering it.
                        guard account.canBeFavorite else { return }
                        withAnimation {
                            let willBeFavorite = !account.isFavorite
                            if willBeFavorite {
                                for other in accounts where other.isFavorite && other !== account {
                                    other.isFavorite = false
                                }
                            }
                            account.isFavorite = willBeFavorite
                            try? modelContext.save()
                        }
                    },
                    onShowDepositInfo: { depositShowingInfo = $0 },
                    // Opens the maturity prompt on demand. Deliberately also
                    // clears the deposit from `postponedDeposits`: the user
                    // reaching for the badge *is* them taking it off "later",
                    // and leaving it postponed would mean a payout they
                    // cancelled from here never re-prompts this session.
                    onShowPayout: { deposit in
                        postponedDeposits.remove(deposit.persistentModelID)
                        depositAwaitingPayout = deposit
                    },
                    onAddAccount: { isAddingAccount = true },
                    deletedAccountCount: deletedAccounts.count,
                    onShowRecentlyDeleted: { isShowingRecentlyDeleted = true }
                )
                // The XP badge hovers just above the card's top edge, at the
                // opposite corner to the greeting mascot sitting on the other
                // end of that same edge. `.topTrailing` is the visual
                // top-*left* under RTL.
                //
                // Redefining the badge's `.top` guide as a point *below* its
                // own `.bottom` is what parks it there: the overlay lines that
                // guide up with the card's top, so the badge's base lands a
                // fixed gap above the card's edge. Doing it this way rather
                // than with a fixed negative `.offset` means the Dynamic-Type
                // height never has to be guessed at from here — the gap stays
                // put at every text size, which an offset tuned to one size
                // would not.
                .overlay(alignment: .topTrailing) {
                    XPLevelBadge(progress: progressRows.first)
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { levelBadgeHeight = $0 }
                        .alignmentGuide(.top) { $0[.bottom] + Theme.Spacing.md }
                        .padding(.trailing, Theme.Spacing.md)
                }

                // Empty outside 19:00–midnight on a working day with nothing
                // logged. Below the assets card rather than under the
                // greeting, whose rat rests on that card's top edge.
                QuietDayPrompt(now: reminderClock)

                // Swipeable previous/next-period pager. Negative padding
                // cancels the VStack's gutter so the scroll view spans the
                // full screen and its clip stays clear of the card shadows;
                // the pager puts the same gutter back as content margins, so
                // the card itself lines up with the ones above.
                BudgetCardCarousel(
                    period: $budgetPeriod,
                    makeReport: { report(for: $0) },
                    onEdit: { isEditingBudget = true }
                )
                .padding(.horizontal, -Theme.Spacing.lg)
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.top, Theme.Spacing.md)
            // Just a breath, not a clearance. Unlike the other tabs, the
            // dashboard isn't inside a `NavigationStack`, so the bar's
            // `safeAreaInset` above *does* reach this scroll view and already
            // lifts the content clear of the bar. Adding `barClearance` on top
            // counted the bar twice — measured, ~166pt of empty page under the
            // budget card. Its last element is a card, not a control, so the
            // floating "+" may hover beside it.
            .padding(.bottom, Theme.Spacing.md)
        }
        .scrollIndicators(.hidden)
        // Raise the overrun alert the moment the month goes over budget, and
        // then not again for that month. `initial: true` catches a breach
        // that happened while the app was closed (the @Query data is ready
        // synchronously); `acknowledgedOverrunMonth` is the latch.
        // Keyed to the *monthly* report on purpose: the alert warns about
        // this month's budget, so toggling the card to the year view must
        // neither trigger nor re-word it.
        //
        // It waits for a clear screen, and is only latched once it's actually
        // raised: two presentations at once drop one of them, and a latch set
        // for an alert that never appeared lost the month's warning. Someone
        // who just paid (or tapped the widget) wants to log it first, so a
        // waiting payment or link holds it back too. The gate re-fires when
        // the way clears, so a held-back alert still arrives this launch.
        .onChange(of: OverrunGate(
            isOverBudget: monthlyBudgetReport.hasOverrun,
            isBlocked: isPresentingModal || paymentRouter.pending != nil || linkRouter.isNewTransactionPending
        ), initial: true) { _, gate in
            guard gate.isOverBudget, !gate.isBlocked, acknowledgedOverrunMonth != currentMonthKey else { return }
            overrunAlertPresented = true
            acknowledgedOverrunMonth = currentMonthKey
        }
        .alert(
            Text("חריגה מהתקציב"),
            isPresented: $overrunAlertPresented,
            presenting: monthlyBudgetReport.overrunSummary
        ) { _ in
            Button("הבנתי", role: .cancel) {}
            Button("לתקציב") { isEditingBudget = true }
        } message: { summary in
            Text(overrunMessage(summary))
        }
        // Deposits that have reached maturity. Checked on every dashboard
        // appearance rather than once at launch: a deposit can mature while
        // the app sits open overnight, and coming back to the dashboard is
        // the moment the user is looking at their money anyway.
        .task(id: maturedDepositIDs) {
            settleMaturedDeposits()
        }
        .onChange(of: isPresentingModal) { _, isPresenting in
            guard !isPresenting, isDepositSettleDeferred else { return }
            isDepositSettleDeferred = false
            settleMaturedDeposits()
        }
        .sheet(item: $depositShowingInfo) { deposit in
            DepositInfoSheet(deposit: deposit)
        }
        .sheet(item: $depositAwaitingPayout) { deposit in
            DepositMaturitySheet(
                deposit: deposit,
                candidates: payoutCandidates(excluding: deposit),
                fxSnapshot: fxSnapshots.first,
                onConfirm: { amount, target in
                    payOut(deposit, amount: amount, to: target)
                },
                onPostpone: {
                    postponedDeposits.insert(deposit.persistentModelID)
                }
            )
        }
        .alert(
            Text("הפיקדון נפדה"),
            isPresented: autoPaidAlertBinding,
            presenting: autoPaidDeposit
        ) { _ in
            Button("הבנתי", role: .cancel) {}
        } message: { deposit in
            Text(autoPayoutMessage(deposit))
        }
    }

    private var headerRow: some View {
        // Read once: it walks today's rows and, when over budget, the month's.
        let mood = mascotMood
        return HStack(alignment: .top) {
            GreetingHeaderView(
                name: profiles.first?.name ?? "",
                wardrobeTransition: wardrobeTransition,
                onAvatarTap: { openWardrobe(from: .greeting) },
                // The greeting row's content ends `sm` below the card's top
                // edge (its negative bottom padding, less the stack spacing);
                // the badge's base hovers `md` above it. So the text has to
                // stop `sm + md + badge` above the row's bottom, plus a breath.
                badgeClearance: Theme.Spacing.sm + Theme.Spacing.md + levelBadgeHeight + Theme.Spacing.xs,
                mood: mood.mood,
                moodLine: mood.reason.line
            )
            #if DEBUG
            // Was a bare reset button; the wipe now lives inside the panel
            // alongside the demo scenarios, so there's one place to go.
            AdminPanelButton()
            #endif
        }
    }

    /// Turns a freshly filled draft into a persisted `Account`.
    ///
    /// This mirrors the per-account loop in `OnboardingViewModel.commit`
    /// rather than reusing `AccountDraft.apply(to:in:)` on purpose: `apply`
    /// logs a "manual balance edit" transaction whenever the balance
    /// differs from the account's previous value, which for a brand-new
    /// account (previous balance 0) would fabricate a bogus transaction
    /// for the opening balance. Opening balances are the source of truth,
    /// not a logged movement — so we create the row directly here.
    private func addAccount(_ draft: AccountDraft) {
        withAnimation {
            // A new account may claim the single "favourite" slot. Clear
            // the flag off every existing account first so the invariant
            // (at most one favourite) holds — same rule as the toggle
            // handler above.
            if draft.isFavorite {
                for other in accounts where other.isFavorite {
                    other.isFavorite = false
                }
            }

            let account = Account(
                name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines),
                type: draft.type,
                balance: draft.balance,
                currencyCode: draft.currencyCode,
                lastUpdated: .now,
                isFavorite: draft.isFavorite
            )
            modelContext.insert(account)

            // Deposit terms, if this is a savings account. Mirrors the same
            // block in `OnboardingViewModel.commit` — but here the payout
            // target *can* be resolved, because every candidate is already
            // persisted by the time the dashboard offers them.
            if draft.type == .savings {
                account.depositKind = draft.depositKind
                account.interestRatePercent = draft.storedInterestRate
                account.depositStartDate = draft.depositStartDate
                account.maturityDate = draft.storedMaturityDate
                account.autoPayoutOnMaturity = draft.autoPayoutOnMaturity
                account.payoutAccount = draft.payoutTarget.flatMap { target in
                    // Only a saved reference resolves here — the dashboard's
                    // candidates are all persisted. A `.draft` one belongs to
                    // onboarding, which wires its own links in `commit`.
                    guard case .saved(let id) = target else { return nil }
                    return modelContext.model(for: id) as? Account
                }
            }

            // Holdings only make sense on investment accounts. Setting the
            // inverse relationship keeps `Account.holdings` in sync without
            // appending by hand.
            if draft.type == .investment {
                for hd in draft.holdings {
                    let holding = Holding(
                        symbol: hd.symbol.trimmingCharacters(in: .whitespacesAndNewlines),
                        name: hd.name.trimmingCharacters(in: .whitespacesAndNewlines),
                        quantity: hd.quantity,
                        marketValue: hd.marketValue,
                        currencyCode: hd.currencyCode,
                        lastUpdated: .now
                    )
                    holding.account = account
                    modelContext.insert(holding)
                }
            }

            try? modelContext.save()
        }
    }

    private var preferredCurrencyCode: String {
        profiles.first?.preferredCurrencyCode ?? "ILS"
    }

    /// Which tab the app opens on. Always `.home`, except in DEBUG where
    /// `-demoTab analytics` (or transactions / calendar) lands straight on a
    /// screen — the companion to `-demoScenario`, since the simulator can't be
    /// driven by gestures from the command line (see CLAUDE.md).
    /// `-demoWardrobe` opens the wardrobe at launch, for screenshots — the
    /// simulator can't tap the rat.
    private static var opensWardrobeAtLaunch: Bool {
        #if DEBUG
        return LaunchArguments.contains("-demoWardrobe")
        #else
        return false
        #endif
    }

    private static var initialTab: HomeBottomBar.Tab {
        #if DEBUG
        if let tab = LaunchArguments.value(after: "-demoTab").flatMap(HomeBottomBar.Tab.init(rawValue:)) {
            return tab
        }
        #endif
        return .home
    }

    // MARK: - Budget reminder

    /// Today's scheduled lines that no transaction logs yet.
    private var budgetDueToday: [BudgetItem] {
        BudgetReminderService.dueItems(
            on: today,
            in: budgetItems,
            logged: BudgetReminderService.loggedOccurrences(from: budgetLoggedTransactions),
            shiftIncomeToBusinessDay: profiles.first?.shiftsIncomeToBusinessDay ?? true
        )
    }

    /// A single reminder goes straight to the pre-filled sheet; a batch goes
    /// to the calendar, where every line it covers is marked.
    private func openReminder(_ reminder: BudgetReminder) {
        if reminder.isBatch {
            selectedTab = .calendar
        } else if let id = reminder.itemIDs.first {
            budgetLogRequest = BudgetLogRequest(itemID: id, occurrenceDay: reminder.day)
        }
    }

    private func openWardrobe(from entryPoint: WardrobeEntryPoint) {
        wardrobeEntryPoint = entryPoint
        isShowingWardrobe = true
    }

    /// Whether a sheet or alert is up that a card payment must wait for. The
    /// blank new-transaction sheet doesn't count: a payment replaces it.
    private var isBlockingPayment: Bool {
        paymentRequest != nil
            || budgetLogRequest != nil
            || isEditingBudget
            || isShowingRecentlyDeleted
            || isShowingWardrobe
            || isAddingAccount
            || editingAccount != nil
            || depositShowingInfo != nil
            || depositAwaitingPayout != nil
            || autoPaidDeposit != nil
            || overrunAlertPresented
    }

    /// Whether any sheet or alert presented from this view is up — every
    /// place a level-up can be earned is one of these, or a task of this view.
    private var isPresentingModal: Bool {
        whatsNewRelease != nil
            || isAddingTransaction
            || paymentRequest != nil
            || budgetLogRequest != nil
            || isEditingBudget
            || isShowingRecentlyDeleted
            || isShowingWardrobe
            || isAddingAccount
            || editingAccount != nil
            || depositShowingInfo != nil
            || depositAwaitingPayout != nil
            || autoPaidDeposit != nil
            || overrunAlertPresented
    }

    /// What holds the "מה חדש" sheet back: anything up, or a payment or link
    /// the user opened the app for.
    private var isBlockingWhatsNew: Bool {
        isPresentingModal || paymentRouter.pending != nil || linkRouter.isNewTransactionPending
    }

    // MARK: - App Store rating

    /// Asks iOS for the rating prompt after a level-up toast, when
    /// `ReviewPromptPolicy` allows it — a moment the user has just been
    /// rewarded, never in the middle of a task.
    ///
    /// Waits a beat after the toast has gone, then backs off if anything else
    /// has come up meanwhile: a sheet, another toast in the queue (a patch
    /// unlocked by the same entry), or points still filling. Skipping isn't
    /// recorded, so the next level-up can ask instead.
    private func askForReviewIfDue(afterReaching level: Int) {
        guard ReviewPromptPolicy.shouldAsk(level: level) else { return }
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            guard !isPresentingModal, !ModalPresentation.isActive,
                  xpGain == nil, progressRows.first?.nextCelebration == nil
            else { return }
            ReviewPromptPolicy.recordAsk()
            requestReview()
        }
    }

    // MARK: - Deposit maturity

    /// Identities of the deposits currently owed a payout. Used as the
    /// `.task(id:)` key so the settle pass re-runs when a deposit matures or
    /// one is dealt with, and *not* on every unrelated redraw.
    private var maturedDepositIDs: [PersistentIdentifier] {
        DepositPayoutService.depositsAwaitingPayout(in: accounts).map(\.persistentModelID)
    }

    /// Deal with every deposit that has come due: pay out the ones set to
    /// automatic, and queue the first of the rest for the prompt.
    ///
    /// Automatic payouts still need a target — a deposit set to "transfer
    /// automatically" whose payout account was never chosen (or was since
    /// deleted) has nowhere to send the money, so it falls through to the
    /// prompt rather than guessing an account on the user's behalf.
    ///
    /// Both outcomes present something (a confirmation alert, a prompt
    /// sheet), so the pass waits while anything else is up — a widget sheet
    /// opened on the same cold launch, say — and runs again once it closes.
    private func settleMaturedDeposits() {
        let due = DepositPayoutService.depositsAwaitingPayout(in: accounts)
        guard !due.isEmpty else { return }
        guard !isPresentingModal, !ModalPresentation.isActive else {
            isDepositSettleDeferred = true
            return
        }

        var needsPrompt: [Account] = []
        for deposit in due {
            guard deposit.autoPayoutOnMaturity,
                  let target = deposit.payoutAccount,
                  target.deletedAt == nil,
                  DepositPayoutService.canPayOut(deposit, to: target, using: fxSnapshots.first)
            else {
                needsPrompt.append(deposit)
                continue
            }
            payOut(deposit, amount: DepositPayoutService.suggestedPayoutAmount(for: deposit), to: target)
            if autoPaidDeposit == nil {
                autoPaidDeposit = deposit
            } else {
                autoPaidExtraCount += 1
            }
        }

        // One at a time: clearing a backlog of prompts in a single stack of
        // sheets would be worse than being asked again on the next appearance.
        if depositAwaitingPayout == nil {
            depositAwaitingPayout = needsPrompt.first {
                !postponedDeposits.contains($0.persistentModelID)
            }
        }
    }

    /// Runs the payout and saves. `withAnimation` so the assets card's rows
    /// and totals move rather than jumping — money leaving one account and
    /// landing in another is exactly the kind of change worth seeing happen.
    private func payOut(_ deposit: Account, amount: Decimal, to target: Account) {
        withAnimation {
            DepositPayoutService.payOut(
                deposit,
                amount: amount,
                to: target,
                in: modelContext,
                using: fxSnapshots.first
            )
            try? modelContext.save()
        }
        // A payout is the one money write with no XP entry point of its own,
        // and it's what `deposit-matured` waits for.
        ProgressService.evaluateAchievements(in: modelContext)
    }

    /// Accounts a deposit can pay into: live **עו״ש** accounts only.
    ///
    /// A matured deposit lands in a current account — that's what the bank
    /// actually does. Offering wallets, other deposits or investment accounts
    /// filled the picker with targets that made no sense (and a deposit paying
    /// into itself would be a no-op that zeroes nothing).
    ///
    /// The one exception is an account this deposit *already* points at: it
    /// stays in the list even if it isn't an עו״ש, so a deposit set up before
    /// this rule doesn't open with a blank picker and quietly lose its target.
    private func payoutCandidates(excluding deposit: Account? = nil) -> [Account] {
        let existingTarget = deposit?.payoutAccount?.persistentModelID
        return accounts.filter { account in
            guard account.persistentModelID != deposit?.persistentModelID else { return false }
            return account.type == .current || account.persistentModelID == existingTarget
        }
    }

    /// The same candidates as references the account editor can hold. The
    /// editor works on a value draft (and is shared with onboarding, where the
    /// candidates aren't persisted at all), so it never takes the models.
    private func payoutCandidateOptions(excluding deposit: Account? = nil) -> [PayoutCandidate] {
        payoutCandidates(excluding: deposit).map {
            PayoutCandidate(id: .saved($0.persistentModelID), name: $0.name)
        }
    }

    /// `.alert(presenting:)` wants a `Binding<Bool>`; bridge it through the
    /// optional deposit so dismissing clears it in one place. Same shape as
    /// the delete confirmation in `AssetsSummaryCard`.
    private var autoPaidAlertBinding: Binding<Bool> {
        Binding(
            get: { autoPaidDeposit != nil },
            set: {
                if !$0 {
                    autoPaidDeposit = nil
                    autoPaidExtraCount = 0
                }
            }
        )
    }

    private func autoPayoutMessage(_ deposit: Account) -> String {
        let name = deposit.name.isEmpty ? "הפיקדון" : deposit.name
        let target = deposit.payoutAccount?.name ?? ""
        var message = "\(name) הועבר אל \(target). ההעברה והריבית מופיעות ביומן התנועות."
        if autoPaidExtraCount > 0 {
            // `String(localized:)` so the count pluralises properly in Hebrew
            // (פיקדון אחד / שני פיקדונות / N פיקדונות) via the catalog.
            message += " " + String(localized: "נפדו גם \(autoPaidExtraCount) פיקדונות נוספים.")
        }
        return message
    }

    /// Identity of the month the alert latch is keyed to ("2026-9"). Changing
    /// month is what re-arms the alert, so the granularity has to match the
    /// report's scope exactly.
    private var currentMonthKey: String {
        let parts = Calendar.current.dateComponents([.year, .month], from: .now)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)"
    }

    /// Always *this month's* plan-vs-reality, backing the overrun alert —
    /// its semantics ("this month's budget was breached") must not follow
    /// the card as the user browses other periods or the year view. Cheap on
    /// a hand-entered ledger, so recomputing per render is fine.
    /// How the rat feels, and why — for the greeting and the profile picture.
    /// The facts come from data this view already holds; the rules are
    /// `MascotMood.reading`'s.
    private var mascotMood: (mood: MascotMood, reason: MascotMoodReason) {
        #if DEBUG
        // A mood forced from the admin panel, or `-demoMood sad` on the
        // launch line — for testing and screenshots, whatever the data says.
        let forced = MascotMoodScenario(rawValue: debugMoodScenario)
            ?? LaunchArguments.value(after: "-demoMood").flatMap { MascotMoodScenario(mood: $0) }
        if let forced { return forced.reading }
        #endif
        let now = reminderClock
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: now)
        let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? now
        let lookback = (LuxuryTrend.Rules.baselineWeeks + 1) * 7
        let earliest = calendar.date(byAdding: .day, value: -lookback, to: startOfToday) ?? startOfToday

        // Luxury spending over the trend's window and the usual before it, in
        // the preferred currency (a row with no rate is left out). The ledger
        // is newest first: skip anything dated after today, stop at the first
        // row before the lookback.
        var luxurySpends: [(date: Date, amount: Decimal)] = []
        let fx = fxSnapshots.first
        for transaction in transactions {
            if transaction.date >= startOfTomorrow { continue }
            if transaction.date < earliest { break }
            guard transaction.kind == .expense, !transaction.isTransfer, !transaction.isManualBalanceEdit,
                  transaction.category?.nature == .want else { continue }
            let amount = transaction.currencyCode == preferredCurrencyCode
                ? transaction.amount
                : fx.flatMap { CurrencyConverter.convert(transaction.amount, from: transaction.currencyCode, to: preferredCurrencyCode, using: $0) }
            if let amount { luxurySpends.append((transaction.date, amount)) }
        }

        let thisMonth = monthlyBudgetReport
        let luxury = LuxuryTrend.make(
            spends: luxurySpends,
            historyStart: transactions.last?.date,
            plannedMonthlyWants: thisMonth.wants.planned,
            now: now,
            calendar: calendar
        )

        // How last month closed — only worth a second pass when there's a plan.
        var lastMonthKept: Bool?
        if thisMonth.hasAnyBudget {
            let lastMonth = report(for: AnalyticsPeriod.current(now).previous(calendar))
            if lastMonth.totalPlannedExpense > 0 { lastMonthKept = !lastMonth.hasOverrun }
        }

        let progress = progressRows.first
        let facts = MascotMoodFacts(
            now: now,
            isReminderDay: DailyReminder.isReminderDay(now),
            hasActivityToday: progress.map { ProgressService.hasActivity(on: now, progress: $0) } ?? false,
            isQuietToday: progress.map { ProgressService.isQuietDay(now, progress: $0) } ?? false,
            missedWorkingDays: MascotMood.missedWorkingDays(
                before: now,
                lastActivity: progress?.lastActivityDate,
                quietDays: Set(progress?.quietDays ?? []),
                calendar: calendar
            ),
            luxury: luxury,
            isOverBudget: thisMonth.hasOverrun,
            lastMonthKeptBudget: lastMonthKept,
            celebratedToday: progress?.lastCelebrationAt.map { calendar.isDate($0, inSameDayAs: now) } ?? false
        )
        return MascotMood.reading(for: facts)
    }


    private var monthlyBudgetReport: BudgetVsActual {
        report(for: .current())
    }

    /// Plan-vs-reality for an arbitrary period (any month or year, past or
    /// future), rebuilt from the live `@Query` data. Feeds the carousel's
    /// centre card and its peeking neighbours.
    private func report(for period: AnalyticsPeriod) -> BudgetVsActual {
        BudgetVsActual(
            budgetItems: budgetItems,
            transactions: transactions,
            preferredCurrency: preferredCurrencyCode,
            fxSnapshot: fxSnapshots.first,
            scope: period.scope,
            now: period.anchor
        )
    }

    /// Multi-line Hebrew breakdown for the overrun alert: each budgeted
    /// category that ran over, plus a total line when the whole expense plan
    /// was blown.
    private func overrunMessage(_ summary: OverrunSummary) -> String {
        let code = preferredCurrencyCode
        var lines = summary.lines.map { line in
            "\(line.bucket.hebrewLabel): \(line.actual.formattedCurrency(code)) מתוך \(line.planned.formattedCurrency(code)) — חריגה של \(line.overAmount.formattedCurrency(code))"
        }
        if summary.isTotalOver {
            lines.append(
                "סך ההוצאות: \(summary.totalActual.formattedCurrency(code)) מתוך \(summary.totalPlanned.formattedCurrency(code)) — חריגה של \(summary.totalOverAmount.formattedCurrency(code))"
            )
        }
        return lines.joined(separator: "\n")
    }
}

/// Circular floating "+" used to open the new-transaction sheet.
///
/// Tap is two-stage so the press registers as motion: the button springs
/// in for a moment (scale ~0.85 + tiny rotation on the symbol) then
/// rebounds before firing `action`. The delay is small enough that the
/// sheet still feels instant.
private struct FloatingAddButton: View {
    let action: () -> Void

    @State private var isPressed: Bool = false

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.18, dampingFraction: 0.55)) {
                isPressed = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                    isPressed = false
                }
                action()
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white)
                .rotationEffect(.degrees(isPressed ? 45 : 0))
                .frame(
                    width: HomeBottomBar.floatingButtonDiameter,
                    height: HomeBottomBar.floatingButtonDiameter
                )
                .background(
                    Circle().fill(Theme.Colors.accent)
                )
                .shadow(color: .black.opacity(0.22), radius: 10, x: 0, y: 4)
                .scaleEffect(isPressed ? 0.86 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("תנועה חדשה"))
    }
}

#Preview {
    HomeView()
        .modelContainer(for: OshRatSchema.models, inMemory: true)
}

/// What decides whether a waiting card payment can be presented: a new one
/// arriving, or the screen becoming free for it.
private struct PaymentGate: Equatable {
    let pendingID: UUID?
    let isBlocked: Bool
}

/// Same idea for the widget's new-transaction link.
private struct WhatsNewGate: Equatable {
    let isBlocked: Bool
}

private struct LinkGate: Equatable {
    let isPending: Bool
    let isBlocked: Bool
}

/// Everything that can change which evening reminders should be pending.
private struct EveningReminderKey: Equatable {
    let day: Date
    let hasActivityToday: Bool
    let isQuietToday: Bool
    let isEnabled: Bool
    let activation: Int
}

/// The overrun alert fires on going over budget *or* on the screen clearing
/// while it's still owed.
private struct OverrunGate: Equatable {
    let isOverBudget: Bool
    let isBlocked: Bool
}

/// Whether UIKit is presenting anything over the key window — an alert,
/// confirmation dialog, sheet or popover, including ones raised by child
/// screens that `HomeView`'s own flags can't see. Presenting a sheet on top
/// of one of those is silently dropped.
@MainActor
enum ModalPresentation {
    static var isActive: Bool {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .rootViewController?
            .presentedViewController != nil
    }
}
