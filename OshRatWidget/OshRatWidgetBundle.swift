import WidgetKit
import SwiftUI

/// Entry point of the widget extension. A `WidgetBundle` can host several
/// widgets. Today there is one, the rat (`RatWidget`), which adapts its
/// layout to every size and to the Lock Screen.
@main
struct OshRatWidgetBundle: WidgetBundle {
    var body: some Widget {
        RatWidget()
    }
}
