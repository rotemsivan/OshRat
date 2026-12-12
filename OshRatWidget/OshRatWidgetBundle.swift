import WidgetKit
import SwiftUI

/// Entry point of the widget extension. A `WidgetBundle` can host several
/// widgets and controls: the rat (`RatWidget`), which adapts its layout to
/// every size and to the Lock Screen, and the quick-add button
/// (`QuickAddControl`) for Control Center, the Lock Screen's corners and the
/// Action button.
@main
struct OshRatWidgetBundle: WidgetBundle {
    var body: some Widget {
        RatWidget()
        QuickAddControl()
    }
}
