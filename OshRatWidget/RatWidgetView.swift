import SwiftUI
import WidgetKit

/// Picks the layout for the widget's size and gives it the right
/// background. The app is pinned to Hebrew and right to left, and so is the
/// widget, whatever the phone's language.
struct RatWidgetView: View {
    let entry: RatWidgetEntry

    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .environment(\.layoutDirection, .rightToLeft)
            .containerBackground(for: .widget) {
                if isAccessory {
                    // The Lock Screen draws its own backdrop.
                    Color.clear
                } else {
                    WidgetPalette.background
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryInline:
            InlineRatWidgetView(entry: entry)
        case .accessoryCircular:
            CircularRatWidgetView(entry: entry)
        case .accessoryRectangular:
            RectangularRatWidgetView(entry: entry)
        case .systemSmall:
            SmallRatWidgetView(entry: entry)
        case .systemMedium:
            MediumRatWidgetView(entry: entry)
        case .systemLarge:
            LargeRatWidgetView(entry: entry, layout: .large)
        case .systemExtraLarge:
            LargeRatWidgetView(entry: entry, layout: .wide)
        default:
            // iOS 27's `systemExtraLargePortrait`, named by elimination
            // because the app still builds for iOS 26.
            LargeRatWidgetView(entry: entry, layout: .tall)
        }
    }

    private var isAccessory: Bool {
        switch family {
        case .accessoryInline, .accessoryCircular, .accessoryRectangular: return true
        default: return false
        }
    }
}
