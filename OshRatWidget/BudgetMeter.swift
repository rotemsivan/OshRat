import SwiftUI
import WidgetKit

/// The month's budget as a bar, in the dashboard bar's colours, with a thin
/// mark where the month has got to. Spending ahead of the mark is spending
/// ahead of the calendar. It's a mark, not a projection, as on the
/// analytics budget station: rent paid on the 1st would throw a projection off.
///
/// The fill grows from the leading edge, which is the visual right in the
/// app's RTL layout, like every bar in the app. It's a `Rectangle` clipped to
/// a capsule, not a second capsule: a rounded growing edge reads as a
/// toggle switch (`XPLevelBadge`).
struct BudgetMeter: View {
    let budget: WidgetBudget
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.fill.tertiary)
                Rectangle()
                    .fill(WidgetPalette.color(for: budget.status))
                    .frame(width: width * fill)
                    .widgetAccentable()
                Rectangle()
                    .fill(.primary.opacity(0.55))
                    .frame(width: 2, height: height + 4)
                    .offset(x: width * budget.elapsedFraction - 1)
            }
            .clipShape(.capsule)
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel(Text("התקציב החודשי"))
        .accessibilityValue(Text(accessibilityValue))
    }

    private var fill: CGFloat {
        CGFloat(min(max(budget.usedFraction ?? 0, 0), 1))
    }

    private var accessibilityValue: String {
        let elapsed = Int((budget.elapsedFraction * 100).rounded())
        return String(localized: "\(budget.percent ?? 0)% נוצל, \(elapsed)% מהחודש עבר")
    }
}
