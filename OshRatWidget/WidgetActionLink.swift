import SwiftUI
import WidgetKit

/// One of the widget's buttons. It's a `Link`: every size from small up
/// supports several, and Apple's advice is that a control that only opens
/// the app should be a link, not an intent button.
///
/// The symbol is an SF Symbol, never a picture. A `Link` wrapped around an
/// image drawn in a non-full-colour accented mode has been seen to open the
/// app without passing the URL (Apple developer forums, iOS 26).
struct WidgetActionLink: View {
    enum Style {
        /// A rounded square with just the symbol, for the small widget.
        case icon
        /// Symbol and title side by side.
        case labeled
    }

    let action: WidgetAction
    let style: Style
    var height: CGFloat = 34

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        if let url = action.url {
            Link(destination: url) {
                label
                    .frame(maxWidth: .infinity, minHeight: height)
                    .background(background, in: .rect(cornerRadius: height * 0.36))
                    .contentShape(.rect)
            }
            .accessibilityLabel(Text(action.accessibilityTitle))
        }
    }

    @ViewBuilder
    private var label: some View {
        switch style {
        case .icon:
            Image(systemName: action.symbolName)
                .font(.body.weight(.bold))
                .foregroundStyle(foreground)
                .widgetAccentable()
        case .labeled:
            // The full title where it fits, the short one where it doesn't:
            // "פריט תקציב" is cut off in the medium widget's row of three.
            ViewThatFits(in: .horizontal) {
                labeled(action.title)
                labeled(action.shortTitle)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 6)
        }
    }

    private func labeled(_ title: LocalizedStringKey) -> some View {
        Label {
            Text(title)
                .lineLimit(1)
        } icon: {
            Image(systemName: action.symbolName)
                .widgetAccentable()
        }
        .fixedSize()
    }

    private var foreground: Color {
        renderingMode == .fullColor ? action.tint : .primary
    }

    private var background: AnyShapeStyle {
        renderingMode == .fullColor
            ? AnyShapeStyle(action.tint.opacity(0.14))
            : AnyShapeStyle(.fill.tertiary)
    }
}

/// The row of all three, the same everywhere: expense first (it's the
/// common one), then income, then the budget.
struct WidgetActionRow: View {
    let style: WidgetActionLink.Style
    var height: CGFloat = 34
    var spacing: CGFloat = 6

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(WidgetAction.allCases) { action in
                WidgetActionLink(action: action, style: style, height: height)
            }
        }
    }
}
