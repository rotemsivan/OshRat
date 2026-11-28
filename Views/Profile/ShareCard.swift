import SwiftUI
import SwiftData

/// What the share card shows. Plain values, gathered by the sheet from the
/// store, because the card is drawn by `ImageRenderer`, which has no store in
/// its environment.
///
/// **Game data only, never money**: level, streak, patches and the rat. That
/// is the roadmap's rule for anything social — progress is shared, finances
/// are not — so no balance, amount or category ever reaches this type.
struct ShareCardContent {
    var level: Int
    var levelFraction: Double
    var streak: Int
    var achievementCount: Int
    var equipped: [WardrobeSlot: String]
}

/// The image people post: their rat, their level, and two stats, in the app's
/// colours. Sized for Stories (9:16) and rendered at 3× → 1080 × 1920 px,
/// which WhatsApp and Messages show just as well.
///
/// Drawn with **fixed** colours and type sizes rather than the theme's
/// adaptive ones: an image is a single file that has to look the same
/// whatever the sender's dark-mode or text-size setting, and wherever it
/// lands.
struct ShareCardView: View {
    let content: ShareCardContent

    static let size = CGSize(width: 360, height: 640)

    private static let navy = Color(hex: "1A2440")
    private static let deepBlue = Color(hex: "0B4F78")
    private static let gold = Color(hex: "E3B84A")

    var body: some View {
        VStack(spacing: 0) {
            Text("עכבר עו״ש")
                .font(.custom(Theme.Fonts.bold, fixedSize: 18))
                .foregroundStyle(.white.opacity(0.75))
                .padding(.top, 36)

            Spacer(minLength: 12)

            rat

            Spacer(minLength: 12)

            Text("רמה \(content.level)")
                .font(.custom(Theme.Fonts.bold, fixedSize: 56))
                .foregroundStyle(.white)
            levelBar
                .padding(.top, 10)

            stats
                .padding(.top, 28)

            Spacer(minLength: 20)

            Text("ניהול כסף פרטי, בלי חיבור לבנק")
                .font(.custom(Theme.Fonts.regular, fixedSize: 13))
                .foregroundStyle(.white.opacity(0.6))
                .padding(.bottom, 28)
        }
        .padding(.horizontal, 28)
        .frame(width: Self.size.width, height: Self.size.height)
        .background {
            LinearGradient(colors: [Self.deepBlue, Self.navy], startPoint: .top, endPoint: .bottom)
        }
    }

    /// The full-body rat cheering on a soft spotlight. Its canvas runs well
    /// below the feet (they rest at y 568 of 660, see the wardrobe), so the
    /// floor ellipse sits at that height rather than the frame's bottom.
    private var rat: some View {
        let height: CGFloat = 300
        let feetY = height * 568 / 660
        return ZStack(alignment: .top) {
            Ellipse()
                .fill(.white.opacity(0.10))
                .frame(width: 170, height: 26)
                .offset(y: feetY - 13)
            AvatarLayers(crop: .fullBody, pose: .cheer, equipped: content.equipped)
                .frame(height: height)
        }
        .frame(height: feetY + 16, alignment: .top)
    }

    private var levelBar: some View {
        Capsule()
            .fill(.white.opacity(0.18))
            .frame(width: 180, height: 8)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(Self.gold)
                    .frame(width: max(8, 180 * min(max(content.levelFraction, 0), 1)), height: 8)
            }
    }

    private var stats: some View {
        HStack(spacing: 0) {
            stat(symbol: "flame.fill", value: content.streak, label: streakLabel)
            Rectangle()
                .fill(.white.opacity(0.2))
                .frame(width: 1, height: 44)
            stat(symbol: "rosette", value: content.achievementCount, label: achievementsLabel)
        }
        .padding(.vertical, 14)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func stat(symbol: String, value: Int, label: LocalizedStringKey) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Self.gold)
                Text(value, format: .number)
                    .font(.custom(Theme.Fonts.bold, fixedSize: 24))
                    .foregroundStyle(.white)
            }
            Text(label)
                .font(.custom(Theme.Fonts.regular, fixedSize: 14))
                .foregroundStyle(.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity)
    }

    private var streakLabel: LocalizedStringKey {
        content.streak == 1 ? "יום ברצף" : "ימים ברצף"
    }

    private var achievementsLabel: LocalizedStringKey {
        content.achievementCount == 1 ? "הישג" : "הישגים"
    }
}

/// The share sheet's front end, from the profile tab's toolbar: a preview of
/// the card and a button that hands the image to the system share sheet.
///
/// The image is rendered once, when the sheet opens. `ShareLink` needs the
/// item up front, so it can't be produced lazily on tap — and rendering is
/// only a few milliseconds.
struct ShareCardSheet: View {
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \UserProgress.createdAt, order: .forward)
    private var progressRows: [UserProgress]
    @Query(sort: \MascotConfig.createdAt, order: .forward)
    private var configs: [MascotConfig]

    @State private var rendered: Image?

    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.Spacing.lg) {
                ShareCardView(content: content)
                    // A preview, scaled to whatever the sheet leaves for it.
                    .scaleEffect(previewScale, anchor: .center)
                    .frame(width: ShareCardView.size.width * previewScale,
                           height: ShareCardView.size.height * previewScale)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                    .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(accessibilitySummary))

                Text("בלי סכומים ובלי פרטים — רק העכבר וההתקדמות שלך.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .multilineTextAlignment(.center)

                if let rendered {
                    ShareLink(
                        item: rendered,
                        preview: SharePreview(Text("העכבר שלי ברמה \(content.level)"), image: rendered)
                    ) {
                        Label("שיתוף", systemImage: "square.and.arrow.up")
                            .font(Theme.Typography.amount)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .tint(Theme.Colors.accent)
                } else {
                    ProgressView()
                }
            }
            .padding(Theme.Spacing.lg)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Theme.Colors.background.ignoresSafeArea())
            .navigationTitle(Text("שיתוף העכבר"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("סגירה") { dismiss() }
                }
            }
        }
        .task { render() }
    }

    private var previewScale: CGFloat { 0.72 }

    private var content: ShareCardContent {
        let progress = progressRows.first
        let level = progress?.level ?? 1
        return ShareCardContent(
            level: level,
            levelFraction: progress?.levelProgress.fraction ?? 0,
            streak: progress?.currentStreak ?? 0,
            achievementCount: progress?.unlockedAchievements.count ?? 0,
            equipped: UserAvatar.visibleEquipment(config: configs.first, level: level)
        )
    }

    private var accessibilitySummary: String {
        let c = content
        return String(localized: "כרטיס שיתוף: העכבר שלך, רמה \(c.level), \(c.streak) ימים ברצף, \(c.achievementCount) הישגים")
    }

    private func render() {
        // `ImageRenderer` inherits nothing from the screen, so the card's
        // right-to-left layout and Hebrew locale are set here.
        let renderer = ImageRenderer(content:
            ShareCardView(content: content)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "he"))
        )
        renderer.scale = 3
        renderer.isOpaque = true
        if let image = renderer.uiImage {
            rendered = Image(uiImage: image)
        }
    }
}

#Preview("Card") {
    ShareCardView(content: ShareCardContent(level: 12, levelFraction: 0.4, streak: 9,
                                            achievementCount: 7, equipped: [:]))
        .environment(\.layoutDirection, .rightToLeft)
}

#Preview("Sheet") {
    ShareCardSheet()
        .modelContainer(for: OshRatSchema.models, inMemory: true)
}
