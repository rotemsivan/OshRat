import SwiftUI
import UIKit
import WidgetKit

/// The user's own rat, in today's outfit and mood, as the app drew it
/// (`WidgetSnapshotService.renderRats`). The extension can't draw him
/// itself: the wardrobe art and the rig belong to the app.
///
/// Before the app has drawn anything (a fresh install, or the gallery),
/// a plain face symbol stands in.
struct RatFace: View {
    let mood: String
    let diameter: CGFloat
    /// The tinted disc behind him. Off on the Lock Screen, where the system
    /// draws the backdrop.
    var showsBackdrop = true

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        ZStack {
            if showsBackdrop {
                Circle()
                    .fill(renderingMode == .fullColor ? AnyShapeStyle(WidgetPalette.accent.opacity(0.14)) : AnyShapeStyle(.fill.tertiary))
            }
            if let image {
                Image(uiImage: image)
                    // Tinted and clear Home Screens: a desaturated rat in the
                    // tint, as Apple suggests for pictures, rather than a
                    // flat silhouette. An `Image` method, so it goes while
                    // this is still an `Image`.
                    .resizable()
                    .widgetAccentedRenderingMode(.accentedDesaturated)
                    .scaledToFit()
            } else {
                Image(systemName: "face.smiling")
                    .resizable()
                    .scaledToFit()
                    .padding(diameter * 0.22)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: diameter, height: diameter)
        .clipShape(.circle)
        .accessibilityElement()
        .accessibilityLabel(Text(WidgetCopy.moodDescription(mood)))
    }

    /// Read from the App Group on each render. A widget renders rarely and
    /// the file is small, so caching it would save nothing.
    private var image: UIImage? {
        guard let url = WidgetSnapshotStore.ratImageURL(mood: mood) else { return nil }
        return UIImage(contentsOfFile: url.path())
    }
}
