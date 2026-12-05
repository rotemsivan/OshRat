import WidgetKit
import SwiftUI

/// The user's rat on the Home Screen and the Lock Screen: his face and mood,
/// how the month's budget is going, what the budget says happens today, and
/// buttons to log an expense or income, or add a budget line.
///
/// Everything it shows comes from the digest the app writes
/// (`WidgetSnapshot`), which carries no amounts. The extension never opens the
/// store. Each button is a `Link` into the app (`DeepLink`). Apple's guidance
/// is that a control that only opens the app is a link, not an intent button,
/// and that keeps all the logging in the app's own sheets.
struct RatWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            // The original quick-add widget's kind: widgets people already
            // placed become this one instead of disappearing.
            kind: WidgetSnapshotStore.widgetKind,
            provider: RatWidgetProvider()
        ) { entry in
            RatWidgetView(entry: entry)
        }
        .configurationDisplayName("העכבר שלי")
        .description("מצב התקציב, תזכורות להיום, ורישום מהיר של הכנסה, הוצאה ופריט תקציב.")
        .supportedFamilies(Self.families)
    }

    /// Every size there is. `systemExtraLargePortrait` arrived in iOS 27,
    /// and the app still runs on iOS 26.
    private static var families: [WidgetFamily] {
        var families: [WidgetFamily] = [
            .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge,
            .accessoryCircular, .accessoryRectangular, .accessoryInline,
        ]
        if #available(iOS 27.0, *) {
            families.append(.systemExtraLargePortrait)
        }
        return families
    }
}
