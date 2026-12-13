import SwiftUI

// The three small pieces smart logging adds to "תנועה חדשה" (see
// `EntrySuggester`). Kept out of `NewTransactionSheet.swift`, which only wires
// them in. Each takes plain values and a tap action; the sheet decides what a
// tap fills.

/// What a suggestion row or chip shows besides the title: the category's glyph
/// and colour, resolved by the sheet from its live categories.
struct EntrySuggestionLook {
    var symbolName: String = "clock.arrow.circlepath"
    var colorHex: String?
}

/// Up to three earlier titles under the title field while the user types.
/// Tapping one takes that title, and the sheet fills the rest from it.
struct TitleCompletionList: View {
    let suggestions: [EntrySuggestion]
    let look: (EntrySuggestion) -> EntrySuggestionLook
    let onPick: (EntrySuggestion) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, suggestion in
                if index > 0 {
                    Divider().padding(.leading, Theme.Spacing.md)
                }
                Button {
                    onPick(suggestion)
                } label: {
                    HStack(spacing: Theme.Spacing.sm) {
                        SuggestionGlyph(look: look(suggestion))
                        Text(suggestion.title)
                            .font(Theme.Typography.body)
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(suggestion.usualAmount.formattedCurrency(suggestion.currencyCode))
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    .padding(.horizontal, Theme.Spacing.md)
                    .padding(.vertical, Theme.Spacing.sm)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("\(suggestion.title), \(suggestion.usualAmount.formattedCurrency(suggestion.currencyCode))"))
                .accessibilityHint(Text("ממלא את התנועה כמו בפעם הקודמת"))
            }
        }
        .background(Theme.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .stroke(Theme.Colors.separator, lineWidth: 1)
        )
    }
}

/// "בדרך כלל בשעה הזו": what the user usually logs around now, on an empty
/// sheet. One tap fills the whole entry, amount included, since tapping is
/// choosing that entry.
struct LikelyNowChips: View {
    let suggestions: [EntrySuggestion]
    let look: (EntrySuggestion) -> EntrySuggestionLook
    let onPick: (EntrySuggestion) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("בדרך כלל בשעה הזו")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            // Scrolls rather than wraps: at large text sizes three chips can't
            // share a line, and a scroll keeps the section one row tall.
            ScrollView(.horizontal) {
                HStack(spacing: Theme.Spacing.sm) {
                    ForEach(suggestions) { suggestion in
                        chip(suggestion)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private func chip(_ suggestion: EntrySuggestion) -> some View {
        Button {
            onPick(suggestion)
        } label: {
            HStack(spacing: Theme.Spacing.xs) {
                SuggestionGlyph(look: look(suggestion))
                Text(suggestion.title)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                Text(suggestion.usualAmount.formattedCurrency(suggestion.currencyCode))
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .font(Theme.Typography.bodySmall)
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, Theme.Spacing.sm)
            .background(Theme.Colors.surface, in: Capsule())
            .overlay(Capsule().stroke(Theme.Colors.separator, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("\(suggestion.title), \(suggestion.usualAmount.formattedCurrency(suggestion.currencyCode))"))
        .accessibilityHint(Text("ממלא את כל התנועה"))
    }
}

/// The amount a remembered title usually comes to, offered under the amount
/// rather than filled in: a wrong amount slid through is the costly mistake.
struct UsualAmountChip: View {
    let amount: Decimal
    let currencyCode: String
    let onApply: () -> Void

    var body: some View {
        Button(action: onApply) {
            HStack(spacing: Theme.Spacing.xs) {
                Image(systemName: "arrow.uturn.backward.circle")
                    .accessibilityHidden(true)
                Text("\(amount.formattedCurrency(currencyCode)) כמו בדרך כלל")
            }
            .font(Theme.Typography.bodySmall)
            .foregroundStyle(Theme.Colors.accent)
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, Theme.Spacing.xs)
            .background(Theme.Colors.accent.opacity(0.1), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A category glyph in its own colour, as the category menus draw it.
private struct SuggestionGlyph: View {
    let look: EntrySuggestionLook

    var body: some View {
        let color = look.colorHex.map { Color(hex: $0) } ?? Theme.Colors.textSecondary
        Image(systemName: look.symbolName)
            .font(Theme.Typography.caption)
            .foregroundStyle(color)
            .frame(width: 20)
            .accessibilityHidden(true)
    }
}
