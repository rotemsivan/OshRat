import SwiftUI
import SwiftData

/// "מה חדש" — one release's notes, shown once after an update (`HomeView`)
/// and on demand from Settings → אודות.
///
/// Laid out like Apple's own what's-new screens: a title, a short column of
/// symbol + title + sentence, and one button at the bottom. The rat waves at
/// the top so it reads as the app talking, not a system notice. The list
/// scrolls on its own so large text sizes never push the button off-screen.
struct WhatsNewSheet: View {
    let release: WhatsNewRelease
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: Theme.Spacing.lg) {
                    header
                    VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                        ForEach(release.items) { item in
                            row(item)
                        }
                    }
                }
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.top, Theme.Spacing.xl)
                .padding(.bottom, Theme.Spacing.lg)
            }
            .scrollBounceBehavior(.basedOnSize)

            Button {
                dismiss()
            } label: {
                Text("המשך")
                    .font(Theme.Typography.amount)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(Theme.Colors.accent)
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.bottom, Theme.Spacing.md)
        }
        .background(Theme.Colors.background.ignoresSafeArea())
    }

    private var header: some View {
        VStack(spacing: Theme.Spacing.sm) {
            UserAvatar(crop: .bust, pose: .wave)
                .frame(height: 120)
                .accessibilityHidden(true)
            Text("מה חדש בגרסה \(release.version)")
                .font(Theme.Typography.screenTitle)
                .foregroundStyle(Theme.Colors.textPrimary)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func row(_ item: WhatsNewItem) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            Image(systemName: item.symbol)
                .font(.title2)
                .foregroundStyle(Theme.Colors.accent)
                .frame(width: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(item.title)
                    .font(Theme.Typography.amount)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text(item.detail)
                    .font(Theme.Typography.bodySmall)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    WhatsNewSheet(release: WhatsNew.releases[0])
        .modelContainer(for: OshRatSchema.models, inMemory: true)
}
