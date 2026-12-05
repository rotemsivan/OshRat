import SwiftUI

/// What every Home Screen size shows before the user has finished setting up
/// the app, or before this version of the app has written its first digest.
/// It's the rat and an invitation. There are no buttons: the app can't log
/// anything until the setup is done.
struct WidgetNotSetUpView: View {
    let entry: RatWidgetEntry
    let ratDiameter: CGFloat

    var body: some View {
        VStack(spacing: 8) {
            RatFace(mood: entry.mood, diameter: ratDiameter)
            Text(WidgetCopy.notSetUp)
                .font(.footnote.weight(.semibold))
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
