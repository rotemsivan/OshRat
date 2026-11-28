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
    var streak: Int
    var achievementCount: Int
    var equipped: [WardrobeSlot: String]
    /// Printed as the month on the card, so a post says *when*.
    var date: Date = .now

    /// The figure the card is built around. A streak is the brag people
    /// actually post (Duolingo's whole share loop is the streak), so it leads
    /// once it's worth showing; before that, the level does.
    enum Headline { case streak, level }

    var headline: Headline {
        streak >= Self.streakHeadlineMinimum ? .streak : .level
    }

    static let streakHeadlineMinimum = 3
}

/// A share card colourway. Flat colours, no gradients: a poster reads at
/// thumbnail size in a feed, and a gradient behind a cut-out character is
/// what makes a card look generated. The user picks one in the sheet.
enum ShareCardTheme: String, CaseIterable, Identifiable {
    /// The app icon's navy and gold.
    case night
    /// Warm paper with navy ink — the quietest, and the best on a white feed.
    case paper
    /// Gold with navy ink — the loudest.
    case sun

    var id: String { rawValue }

    var background: Color {
        switch self {
        case .night: return Color(hex: "1A2440")
        case .paper: return Color(hex: "F3ECDF")
        case .sun:   return Color(hex: "F2BE3C")
        }
    }

    /// The disc behind the rat.
    var disc: Color {
        switch self {
        case .night: return Color(hex: "E3B84A")
        case .paper: return Color(hex: "C9DCE6")
        case .sun:   return Color(hex: "FFF4D6")
        }
    }

    var ink: Color {
        switch self {
        case .night: return Color(hex: "F6F0E1")
        case .paper, .sun: return Color(hex: "1A2440")
        }
    }

    /// The kicker over the big number, and the brand glyph.
    var accent: Color {
        switch self {
        case .night: return Color(hex: "E3B84A")
        case .paper: return Color(hex: "006699")
        case .sun:   return Color(hex: "1A2440")
        }
    }

    var name: LocalizedStringKey {
        switch self {
        case .night: return "לילה"
        case .paper: return "נייר"
        case .sun:   return "שמש"
        }
    }
}

/// The image people post, laid out as a poster rather than a dashboard: one
/// huge figure, the user's own rat standing on the bottom edge in front of a
/// solid disc, and everything else as small type. Sized for Stories (9:16)
/// and rendered at 3× → 1080 × 1920 px, which WhatsApp shows just as well.
///
/// Deliberately *not* a centred stack of logo / picture / number / stat
/// boxes / tagline, with icons on every figure: that template is what an
/// earlier version was, and it read as generated. The asymmetry, the
/// oversized Heebo Black and the character overlapping the type are the
/// design.
///
/// Drawn with **fixed** colours and sizes: an image is one file that has to
/// look the same whatever the sender's dark-mode or text-size setting. The
/// layout is pinned **left-to-right** so every position is plain screen
/// geometry (the rat on the left, the text block on the right); the Hebrew
/// runs are right-aligned explicitly and shape themselves right-to-left as
/// text always does.
struct ShareCardView: View {
    let content: ShareCardContent
    var theme: ShareCardTheme = .night

    static let size = CGSize(width: 360, height: 640)

    private static let ratHeight: CGFloat = 410
    /// The full-body canvas runs below the feet (they rest at y 568 of 660),
    /// so the rat is pushed down until the feet sit `floorGap` above the edge.
    private static let floorGap: CGFloat = 26

    var body: some View {
        ZStack {
            theme.background

            disc
            rat
            VStack(alignment: .trailing, spacing: 0) {
                masthead
                headline
                    .padding(.top, 4)
                Spacer()
                secondaryStats
            }
            .padding(.horizontal, 26)
            .padding(.top, 30)
            .padding(.bottom, 34)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
        .environment(\.layoutDirection, .leftToRight)
    }

    // MARK: - Pieces

    /// The app's own rat glyph and name, with the month on the other side.
    private var masthead: some View {
        HStack(spacing: 0) {
            Text(content.date.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "he"))))
                .font(.custom("Heebo-Medium", fixedSize: 13))
                .foregroundStyle(theme.ink.opacity(0.6))
            Spacer()
            HStack(spacing: 7) {
                Text("עכבר עו״ש")
                    .font(.custom(Theme.Fonts.bold, fixedSize: 15))
                    .foregroundStyle(theme.ink)
                RatHeadShape()
                    .fill(theme.accent)
                    .frame(width: 22, height: 22)
            }
        }
    }

    private var headline: some View {
        // The label sits *under* the figure, the way it's said aloud:
        // "23 / ימים ברצף". The negative spacing pulls it into the big
        // numerals' tall line box (Heebo Black reserves deep descenders).
        VStack(alignment: .trailing, spacing: -70) {
            Text(headlineFigure, format: .number)
                .font(.custom("Heebo-Black", fixedSize: 176))
                .foregroundStyle(theme.ink)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text(headlineKicker)
                .font(.custom(Theme.Fonts.bold, fixedSize: 22))
                .foregroundStyle(theme.accent)
        }
    }

    /// The figures the headline didn't take, as two plain lines.
    private var secondaryStats: some View {
        VStack(alignment: .trailing, spacing: 2) {
            switch content.headline {
            case .streak:
                statLine(value: content.level, label: "רמה", valueFirst: false)
            case .level:
                if content.streak > 0 {
                    statLine(value: content.streak, label: content.streak == 1 ? "יום ברצף" : "ימים ברצף")
                }
            }
            statLine(value: content.achievementCount, label: content.achievementCount == 1 ? "הישג" : "הישגים")
        }
        .frame(maxWidth: 130, alignment: .trailing)
    }

    /// "12 הישגים" or "רמה 14" — the number in black weight, the word light.
    private func statLine(value: Int, label: LocalizedStringKey, valueFirst: Bool = true) -> some View {
        let number = Text(value, format: .number).font(.custom("Heebo-Black", fixedSize: 26))
        let word = Text(label).font(.custom("Heebo-Medium", fixedSize: 17))
        // One interpolated `Text` lays out as one Hebrew run, so "first"
        // means the right-hand side.
        return (valueFirst ? Text("\(number) \(word)") : Text("\(word) \(number)"))
            .foregroundStyle(theme.ink)
            .lineLimit(1)
    }

    /// A solid disc behind the rat, running off the left edge.
    private var disc: some View {
        Circle()
            .fill(theme.disc)
            .frame(width: 300, height: 300)
            .position(x: 96, y: Self.size.height - 190)
    }

    private var rat: some View {
        let feetY = Self.ratHeight * 568 / 660
        let width = Self.ratHeight * AvatarCrop.fullBody.aspectRatio
        return AvatarLayers(crop: .fullBody, pose: .cheer, equipped: content.equipped)
            .frame(width: width, height: Self.ratHeight)
            .position(x: 112, y: Self.size.height - Self.floorGap - feetY + Self.ratHeight / 2)
    }

    // MARK: - Words

    private var headlineFigure: Int {
        content.headline == .streak ? content.streak : content.level
    }

    private var headlineKicker: LocalizedStringKey {
        content.headline == .streak ? "ימים ברצף" : "הרמה שלי"
    }
}

/// The share sheet's front end, from the profile tab's toolbar: a preview of
/// the card, the colourway picker, and a button that hands the image to the
/// system share sheet.
///
/// The image is rendered when the sheet opens and again on each colourway
/// change. `ShareLink` needs the item up front, so it can't be produced
/// lazily on tap — and rendering takes a few milliseconds.
struct ShareCardSheet: View {
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \UserProgress.createdAt, order: .forward)
    private var progressRows: [UserProgress]
    @Query(sort: \MascotConfig.createdAt, order: .forward)
    private var configs: [MascotConfig]

    /// The last colourway picked, kept per device — a convenience only.
    @AppStorage("shareCardTheme") private var theme: ShareCardTheme = .night
    @State private var rendered: Image?

    private static let previewScale: CGFloat = 0.68

    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.Spacing.lg) {
                ShareCardView(content: content, theme: theme)
                    .scaleEffect(Self.previewScale)
                    .frame(width: ShareCardView.size.width * Self.previewScale,
                           height: ShareCardView.size.height * Self.previewScale)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                    .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(accessibilitySummary))

                themePicker

                if let rendered {
                    ShareLink(
                        item: rendered,
                        preview: SharePreview(Text("העכבר שלי"), image: rendered)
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

                Text("בלי סכומים ובלי פרטים, רק העכבר וההתקדמות שלך.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .multilineTextAlignment(.center)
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
        .task(id: theme) { render() }
    }

    /// Three swatches, each the colourway's background with its disc inside.
    private var themePicker: some View {
        HStack(spacing: Theme.Spacing.md) {
            ForEach(ShareCardTheme.allCases) { option in
                Button {
                    theme = option
                } label: {
                    ZStack {
                        Circle().fill(option.background)
                        Circle().fill(option.disc).padding(9)
                    }
                    .frame(width: 40, height: 40)
                    .overlay(Circle().stroke(Theme.Colors.separator, lineWidth: 1))
                    .padding(3)
                    .overlay(
                        Circle().stroke(Theme.Colors.accent, lineWidth: 2)
                            .opacity(option == theme ? 1 : 0)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(option.name))
                .accessibilityAddTraits(option == theme ? .isSelected : [])
            }
        }
    }

    private var content: ShareCardContent {
        let progress = progressRows.first
        let level = progress?.level ?? 1
        return ShareCardContent(
            level: level,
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
        // `ImageRenderer` inherits nothing from the screen, so the Hebrew
        // locale is set here (the card pins its own layout direction).
        let renderer = ImageRenderer(content:
            ShareCardView(content: content, theme: theme)
                .environment(\.locale, Locale(identifier: "he"))
        )
        renderer.scale = 3
        renderer.isOpaque = true
        if let image = renderer.uiImage {
            rendered = Image(uiImage: image)
        }
    }
}

#Preview("Cards") {
    HStack {
        ForEach(ShareCardTheme.allCases) { theme in
            ShareCardView(content: ShareCardContent(level: 14, streak: 23, achievementCount: 10, equipped: [:]),
                          theme: theme)
                .scaleEffect(0.3)
                .frame(width: 108, height: 192)
        }
    }
}

#Preview("Sheet") {
    ShareCardSheet()
        .modelContainer(for: OshRatSchema.models, inMemory: true)
}
