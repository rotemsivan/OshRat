import SwiftUI

/// "Budget vs. actual" — the merged dashboard card that replaces the old
/// separate *planned budget* and *this month* cards.
///
/// For the selected period — this month or this year, toggled with the same
/// segmented חודש/שנה control the Analytics roadmap uses — it lays the plan
/// and reality side by side, one row per bucket (income / needs / wants):
/// the actual amount, the planned amount it's measured against, and a
/// progress bar that fills toward the plan and turns red on an overrun. A
/// banner at the top calls out any budget breach; `HomeView` additionally
/// raises a one-per-month alert (see there).
///
/// All the arithmetic lives in the pure `BudgetVsActual` value type — this
/// view only lays it out — so the same numbers can later feed an Analytics
/// station with no duplication.
struct BudgetVsActualCard: View {
    let report: BudgetVsActual
    /// The period this particular card covers — a scope (month/year) plus
    /// the anchor date picking *which* month or year. A plain value, not a
    /// binding: in the pager every page renders a different period, and the
    /// anchor is moved by scrolling rather than by anything inside the card.
    let period: AnalyticsPeriod
    /// The month/year scope, shared across every page — toggling it on any
    /// card re-scopes the whole pager, so this one *is* a binding.
    @Binding var scope: AnalyticsPeriod.Scope
    /// Tapped via the header pencil. Parent owns the budget-editor sheet.
    let onEdit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Flipped true on appear so the progress bars grow in from empty.
    @State private var revealed = false

    private var code: String { report.currencyCode }

    var body: some View {
        VStack(alignment: .trailing, spacing: Theme.Spacing.md) {
            header

            // The period toggle only earns its place when there are numbers
            // to re-scope; the empty state stays a single quiet line.
            if report.hasAnyBudget || report.hasAnyActivity {
                scopePicker
            }

            if report.hasAnyBudget {
                comparison
            } else if report.hasAnyActivity {
                // Activity but nothing to compare against — show the actuals
                // and nudge the user toward setting a budget.
                actualsOnly
            } else {
                emptyState
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .cardStyle()
        .onAppear { revealed = true }
    }

    // MARK: - Header

    /// Title + month label, with a pencil affordance opposite the label
    /// (always available, even in the empty state, so the user can add lines).
    private var header: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Text("התקציב מול הביצוע")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .textCase(.uppercase)
            Text(periodLabel)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .contentTransition(.numericText())
            Spacer()
            Button(action: onEdit) {
                Image(systemName: "pencil")
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.Colors.accent)
                    .padding(Theme.Spacing.xs)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("עריכת התקציב"))
        }
        .frame(maxWidth: .infinity)
    }

    /// The חודש/שנה toggle — the same control (and Hebrew labels) as the
    /// Analytics period selector, so the two screens speak one language.
    /// Switching scope keeps the anchor: viewing August and tapping שנה
    /// shows August's year.
    private var scopePicker: some View {
        Picker("תקופה", selection: $scope.animation(reduceMotion ? nil : .easeInOut(duration: 0.25))) {
            ForEach(AnalyticsPeriod.Scope.allCases) { scope in
                Text(scope.hebrewLabel).tag(scope)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: 200)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    // MARK: - States

    private var emptyState: some View {
        // The wizard lets the budget be skipped, so this is where it's set up
        // later — point at the pencil in the header.
        Text("עדיין לא הוגדר תקציב. אפשר להוסיף הכנסות והוצאות מתוכננות בעיפרון שלמעלה.")
            .font(Theme.Typography.body)
            .foregroundStyle(Theme.Colors.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Full plan-vs-reality layout.
    private var comparison: some View {
        VStack(alignment: .trailing, spacing: Theme.Spacing.md) {
            if let summary = report.overrunSummary {
                OverrunBanner(summary: summary, code: code)
            }

            BudgetProgressRow(line: report.income, baseColor: Theme.Colors.income,
                              code: code, revealed: revealed, reduceMotion: reduceMotion)

            Divider().overlay(Theme.Colors.separator)

            BudgetProgressRow(line: report.needs, baseColor: Theme.Colors.expense,
                              code: code, revealed: revealed, reduceMotion: reduceMotion)
            BudgetProgressRow(line: report.wants, baseColor: Theme.Colors.wants,
                              code: code, revealed: revealed, reduceMotion: reduceMotion)

            Divider().overlay(Theme.Colors.separator)

            netRow

            scheduledExtrasNote
                .frame(maxWidth: .infinity, alignment: .leading)
            monthChangesNote
                .frame(maxWidth: .infinity, alignment: .leading)
            fxFootnote
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Fallback when there's spending but no budget: just the actual totals.
    private var actualsOnly: some View {
        VStack(alignment: .trailing, spacing: Theme.Spacing.sm) {
            amountRow(title: "הכנסות", amount: report.income.actual, color: Theme.Colors.income)
            amountRow(title: "הוצאות", amount: report.totalActualExpense, color: Theme.Colors.expense)
            netRow

            Label("הגדירו תקציב כדי לראות השוואה לתכנון", systemImage: "slider.horizontal.3")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            fxFootnote
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Rows

    private func amountRow(title: LocalizedStringKey, amount: Decimal, color: Color) -> some View {
        HStack {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Colors.textPrimary)
            Spacer()
            Text(amount.formattedCurrency(code))
                .font(Theme.Typography.amount)
                .foregroundStyle(Theme.Colors.textPrimary)
                .monospacedDigit()
        }
    }

    /// Actual net is the bottom line; the planned net rides underneath as a
    /// quiet reference so the user sees how the month tracked against plan.
    private var netRow: some View {
        VStack(alignment: .trailing, spacing: Theme.Spacing.xxs) {
            HStack {
                Text("נטו בפועל")
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.Colors.textSecondary)
                Spacer()
                Text(report.actualNet.formattedSignedCurrency(code))
                    .font(Theme.Typography.amount)
                    .foregroundStyle(report.actualNet >= 0 ? Theme.Colors.income : Theme.Colors.expense)
                    .monospacedDigit()
            }
            if report.hasAnyBudget {
                HStack {
                    Text("מתוכנן")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                    Spacer()
                    Text(report.plannedNet.formattedSignedCurrency(code))
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .monospacedDigit()
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Footnotes

    @ViewBuilder
    private var scheduledExtrasNote: some View {
        if report.hasScheduledExtras {
            Label(
                period.scope == .month ? "כולל הוצאות מתוכננות לחודש זה" : "כולל הוצאות מתוכננות לשנה זו",
                systemImage: "calendar.badge.clock"
            )
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    /// Months that differ from their line's usual plan, which the planned
    /// figures above already include.
    @ViewBuilder
    private var monthChangesNote: some View {
        let count = report.monthChangeCount
        if count > 0 {
            Label(monthChangesText(count), systemImage: "pencil.and.list.clipboard")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    /// Hebrew counts one apart from the rest ("שינוי אחד", "3 שינויים").
    private func monthChangesText(_ count: Int) -> String {
        let period = period.scope == .month ? String(localized: "לחודש זה") : String(localized: "לשנה זו")
        return count == 1
            ? String(localized: "כולל שינוי אחד \(period)")
            : String(localized: "כולל \(count) שינויים \(period)")
    }

    @ViewBuilder
    private var fxFootnote: some View {
        if report.hasCrossCurrency, report.fxUnavailable {
            Text("שערי חליפין לא זמינים — מוצגים רק פריטים ב-\(code).")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    /// "יולי 2026" in month scope, "2026" in year scope — the pager slides
    /// across periods, so the label must say *which* one, not just its kind.
    /// (Formatting lives in `AnalyticsPeriod.label`, shared with Analytics.)
    private var periodLabel: String {
        period.label()
    }
}

// MARK: - Month/year pager

/// Wraps `BudgetVsActualCard` in a horizontally paged scroll view: one card
/// per period, snapping a full card per swipe — months in month scope, years
/// in year scope, effectively unbounded in both directions (a budget is a
/// plan, so the future is exactly as browsable as the past). The חודש/שנה
/// toggle inside the card still chooses the unit; flipping it re-bases the
/// page sequence on the period currently on screen.
///
/// **Why a real `ScrollView` and not a drag gesture.** Two earlier iterations
/// failed here: a `DragGesture` version fought the dashboard's vertical
/// scroll (a custom gesture has no directional locking, so diagonal drags
/// stole the pan), and the stepper-button version that replaced it worked but
/// cost a swipe affordance and two buttons of chrome. A nested `ScrollView`
/// on the perpendicular axis is the one option that separates the axes
/// *natively* — UIKit locks a pan to whichever direction it starts in — so
/// vertical drags scroll the dashboard and horizontal ones turn the page,
/// with no gesture code of our own to arbitrate.
///
/// Layout contract with the caller: the pager wants the **full screen width**
/// (bleed it past the dashboard's horizontal padding) and re-insets its own
/// content by that same gutter via `contentMargins`. The result is a card
/// exactly as wide as its dashboard siblings, with the neighbouring period
/// peeking a few points in from the screen edge as the "this slides" cue —
/// and the scroll view's clip well clear of the cards' soft shadows.
struct BudgetCardCarousel: View {
    @Binding var period: AnalyticsPeriod
    /// Builds the report for a given period — the caller owns the data.
    let makeReport: (AnalyticsPeriod) -> BudgetVsActual
    let onEdit: () -> Void

    /// The period sitting at offset 0, i.e. the middle of the page range.
    /// Re-based when the scope flips, since months and years are different
    /// sequences of pages.
    @State private var basePeriod: AnalyticsPeriod
    /// The page the scroll view has settled on, as an offset from
    /// `basePeriod`. Settling on a page *is* the period change — there is no
    /// gesture handling of our own.
    @State private var scrolledOffset: Int?

    /// How many periods either side of the base stay mounted. Deliberately
    /// small: every page rebuilds a whole `BudgetVsActual` from the entire
    /// ledger, and `defaultScrollAnchor` has to measure the full row to
    /// centre it — so the window size *is* the cost, and a wide one hangs
    /// the main thread rather than paging lazily.
    private static let window = 6
    /// Settle this far from centre and the window re-bases around the page
    /// on screen, which keeps the pager endless without ever mounting more
    /// than `2 * window + 1` cards. Leaves headroom beyond it so a fast
    /// multi-page flick doesn't hit the end before the re-base lands.
    private static let rebaseThreshold = 3

    /// Gap between pages. Narrower than the dashboard gutter on purpose: the
    /// difference is how much of the neighbouring card peeks past the screen
    /// edge, hinting that the card slides.
    private let spacing: CGFloat = Theme.Spacing.md

    init(
        period: Binding<AnalyticsPeriod>,
        makeReport: @escaping (AnalyticsPeriod) -> BudgetVsActual,
        onEdit: @escaping () -> Void
    ) {
        _period = period
        _basePeriod = State(initialValue: period.wrappedValue)
        _scrolledOffset = State(initialValue: 0)
        self.makeReport = makeReport
        self.onEdit = onEdit
    }

    var body: some View {
        ScrollView(.horizontal) {
            // Ascending offsets run earlier → later. Under the app's RTL
            // layout that puts the past on the visual right and the future
            // on the visual left, matching how the steppers used to read.
            //
            // A plain `HStack`, not a `LazyHStack`: a lazy row sized itself
            // from the pages it had built so far, so the scroll view took the
            // height of a *quiet* neighbouring month and clipped the current
            // one — its net row and footnotes were cut off mid-card, and the
            // overrun banner truncated instead of wrapping. Eagerly measuring
            // every page gives the row the tallest card's height. Nothing is
            // lost: `.defaultScrollAnchor(.center)` below has to measure the
            // whole row anyway, so the window was never actually lazy — which
            // is exactly why it has to stay small (see `window`).
            HStack(alignment: .top, spacing: spacing) {
                ForEach(-Self.window...Self.window, id: \.self) { offset in
                    let pagePeriod = basePeriod.shifted(by: offset)
                    BudgetVsActualCard(
                        report: makeReport(pagePeriod),
                        period: pagePeriod,
                        scope: $period.scope,
                        onEdit: onEdit
                    )
                    .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        // Re-inset the full-bleed scroll view back to the dashboard gutter,
        // which is also what sizes each page to a sibling card's width.
        .contentMargins(.horizontal, Theme.Spacing.lg, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $scrolledOffset)
        .scrollIndicators(.hidden)
        // The page range is symmetric around the base period, so centring
        // the content lands on it even before `scrollPosition` applies —
        // the dashboard must never open on the wrong month.
        .defaultScrollAnchor(.center)
        .onChange(of: scrolledOffset) { _, offset in
            guard let offset else { return }
            let landed = basePeriod.shifted(by: offset)
            if landed != period { period = landed }
            // Walked far enough out that the end of the window is in sight:
            // re-centre on the page that's on screen. The card at the new
            // offset 0 is the one already displayed, and its neighbours
            // shift with it, so the swap changes no pixels. Re-entering this
            // handler with offset 0 is a no-op, so it can't loop.
            if abs(offset) >= Self.rebaseThreshold {
                basePeriod = landed
                scrolledOffset = 0
            }
        }
        .onChange(of: period.scope) {
            // `period` already carries the new scope; re-base the sequence
            // on it and return to the middle. The card on screen doesn't
            // move — only the unit the neighbours now step in.
            basePeriod = period
            scrolledOffset = 0
        }
    }
}

// MARK: - Progress row

/// One bucket's plan-vs-reality line: a coloured dot + label, the actual
/// amount measured against the planned one, and a progress bar that fills
/// toward the plan (and goes red on an overrun or un-budgeted spend).
private struct BudgetProgressRow: View {
    let line: BudgetLine
    /// The bucket's identity colour when on budget; an overrun overrides it.
    let baseColor: Color
    let code: String
    let revealed: Bool
    let reduceMotion: Bool

    /// Width reserved for the percentage beside the bar, so every row's bar
    /// ends at the same x. `@ScaledMetric` rather than a constant: at the
    /// larger Dynamic Type sizes a fixed 44pt clipped "128%" down to "12…".
    @ScaledMetric(relativeTo: .caption) private var percentWidth: CGFloat = 44

    /// Overruns (and spending with no budget) read red, consistent with the
    /// banner — a single, unambiguous "over" signal across the card.
    private var barColor: Color {
        (line.isOverBudget || line.isUnbudgetedSpend) ? Theme.Colors.expense : baseColor
    }

    private var amountColor: Color {
        (line.isOverBudget || line.isUnbudgetedSpend) ? Theme.Colors.expense : Theme.Colors.textPrimary
    }

    /// Bar fill, clamped to the track: full when over (it can't show >100%),
    /// and full for un-budgeted spend so the red bar reads as "off-plan".
    private var fillFraction: Double {
        if let progress = line.progress { return min(max(progress, 0), 1) }
        return line.actual > 0 ? 1 : 0
    }

    private var percentText: String? {
        guard let progress = line.progress else { return nil }
        return progress.formatted(.percent.precision(.fractionLength(0)))
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: Theme.Spacing.xs) {
            HStack {
                Circle().fill(baseColor).frame(width: 8, height: 8)
                Text(LocalizedStringKey(line.bucket.hebrewLabel))
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Spacer(minLength: Theme.Spacing.sm)
                // Claims its width before the label does: the figures are the
                // point of the row, and the label is a single short word.
                amounts
                    .layoutPriority(1)
            }

            HStack(spacing: Theme.Spacing.sm) {
                BudgetProgressBar(fillFraction: fillFraction, color: barColor,
                                  revealed: revealed, reduceMotion: reduceMotion)
                if let percentText {
                    Text(percentText)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(line.isOverBudget ? Theme.Colors.expense : Theme.Colors.textSecondary)
                        .monospacedDigit()
                        .frame(width: percentWidth, alignment: .leading)
                }
            }

            if line.isOverBudget {
                Text("חריגה של \(line.overAmount.formattedCurrency(code))")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.expense)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityLabel))
    }

    /// Actual amount, then the planned figure it's measured against — or a
    /// "not budgeted" note when there was no plan for this bucket.
    ///
    /// Side by side when they fit, stacked when they don't. This used to be
    /// one `HStack` with `.minimumScaleFactor(0.7)`, which let each row shrink
    /// independently to whatever width the layout handed it — so one row's
    /// figures could render at 70% beside full-size neighbours. Stacking keeps
    /// every row at the same type size. The two candidates genuinely differ in
    /// width, which is what `ViewThatFits` needs to choose between them.
    private var amounts: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.xs) {
                actualText
                planNote
            }
            VStack(alignment: .trailing, spacing: 0) {
                actualText
                planNote
            }
        }
        .lineLimit(1)
    }

    private var actualText: some View {
        Text(line.actual.formattedCurrency(code))
            .font(Theme.Typography.amount)
            .foregroundStyle(amountColor)
            .monospacedDigit()
    }

    @ViewBuilder
    private var planNote: some View {
        if line.planned > 0 {
            Text("מתוך \(line.planned.formattedCurrency(code))")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .monospacedDigit()
        } else if line.isUnbudgetedSpend {
            Text("לא תוקצב")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.expense)
        }
    }

    private var accessibilityLabel: String {
        let label = line.bucket.hebrewLabel
        let actual = line.actual.formattedCurrency(code)
        if line.planned > 0 {
            let planned = line.planned.formattedCurrency(code)
            let base = "\(label): בפועל \(actual), מתוך \(planned) מתוכננים"
            return line.isOverBudget ? "\(base), חריגה של \(line.overAmount.formattedCurrency(code))" : base
        }
        if line.isUnbudgetedSpend {
            return "\(label): בפועל \(actual), ללא תקציב"
        }
        return "\(label): \(actual)"
    }
}

/// A single-value progress bar that fills from the leading (RTL: right) edge
/// to `fillFraction`, growing in once the card appears (unless Reduce Motion
/// is on, where it's drawn at its final width immediately). Shared with the
/// category budget in a transaction's expanded card, so a budget reads the
/// same wherever it's shown.
struct BudgetProgressBar: View {
    let fillFraction: Double
    let color: Color
    let revealed: Bool
    let reduceMotion: Bool
    var height: CGFloat = 10

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.15))
                Capsule()
                    .fill(color)
                    .frame(width: geo.size.width * CGFloat(revealed || reduceMotion ? fillFraction : 0))
            }
            .animation(reduceMotion ? nil : .spring(response: 0.7, dampingFraction: 0.85), value: revealed)
            // Also ease when the value itself changes — e.g. the card's
            // month/year scope toggle swapping in a different report.
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: fillFraction)
        }
        .frame(height: height)
    }
}

// MARK: - Overrun banner

/// The persistent in-card warning shown whenever the month is over budget.
/// Honest about *what* is over: the total expense plan, or a specific
/// category when the total still has room.
private struct OverrunBanner: View {
    let summary: OverrunSummary
    let code: String

    private var message: String {
        if summary.isTotalOver {
            return "חריגה מהתקציב החודשי — \(summary.totalOverAmount.formattedCurrency(code))"
        }
        // No total breach, so name the category/categories that are over.
        let names = summary.lines.map(\.bucket.hebrewLabel).joined(separator: " ו")
        return "חריגה ב\(names)"
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(message)
                .font(Theme.Typography.body)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.Colors.expense)
        .padding(Theme.Spacing.sm)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .background(Theme.Colors.expense.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Previews

#Preview("On budget") {
    ZStack {
        Theme.Colors.background.ignoresSafeArea()
        BudgetVsActualCard(
            report: BudgetVsActual(
                currencyCode: "ILS",
                income: BudgetLine(bucket: .income, planned: 9000, actual: 8200),
                needs: BudgetLine(bucket: .needs, planned: 4000, actual: 3100),
                wants: BudgetLine(bucket: .wants, planned: 2000, actual: 1100),
                hasAnyBudget: true,
                hasAnyActivity: true,
                fxUnavailable: false,
                hasCrossCurrency: false,
                hasScheduledExtras: false
            ),
            period: .current(),
            scope: .constant(.month),
            onEdit: {}
        )
        .padding(Theme.Spacing.lg)
    }
}

#Preview("Over budget") {
    ZStack {
        Theme.Colors.background.ignoresSafeArea()
        BudgetVsActualCard(
            report: BudgetVsActual(
                currencyCode: "ILS",
                income: BudgetLine(bucket: .income, planned: 9000, actual: 9300),
                needs: BudgetLine(bucket: .needs, planned: 4000, actual: 4300),
                wants: BudgetLine(bucket: .wants, planned: 2000, actual: 1100),
                hasAnyBudget: true,
                hasAnyActivity: true,
                fxUnavailable: false,
                hasCrossCurrency: false,
                hasScheduledExtras: true
            ),
            period: .current(),
            scope: .constant(.month),
            onEdit: {}
        )
        .padding(Theme.Spacing.lg)
    }
}
