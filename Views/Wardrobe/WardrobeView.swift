import SwiftUI
import SwiftData

/// The wardrobe: the user's rat, large, and everything it can wear.
///
/// A screen of its own, owned by `HomeView` and presented full-screen with a
/// zoom transition out of the rat that was tapped — the dashboard's greeting
/// or the profile picture — so the little rat appears to grow into this one.
/// A swipe down shrinks it back. A tap puts an item on immediately and
/// saves it: there's no "save" step, because the preview *is* the result and
/// a changed mind is one more tap.
///
/// Under the slot tabs, whatever is worn in the current slot can be
/// recoloured — its main colour and, for designs with one, an accent.
///
/// Designs and colours unlock by level. Locked ones are shown, dimmed, with
/// the level that opens them — a collection the user can see the shape of is
/// the point, as with the achievements shelf.
struct WardrobeView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Query(sort: \MascotConfig.createdAt, order: .forward)
    private var configs: [MascotConfig]
    @Query(sort: \UserProgress.createdAt, order: .forward)
    private var progressRows: [UserProgress]

    @State private var slot: WardrobeSlot = .hat
    /// Bumped by a tap on the big rat (or a new item) to replay its wave.
    @State private var waveCount = 0

    private var level: Int { progressRows.first?.level ?? 1 }
    private var look: AvatarLook { UserAvatar.visibleLook(config: configs.first, level: level) }

    private static let previewHeight: CGFloat = 380
    /// Where the feet rest on the full-body canvas, as a fraction of its height.
    private static let feetY: CGFloat = 568 / 660

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.lg) {
                    preview
                    tabs
                    tabContent
                }
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.bottom, Theme.Spacing.xl)
            }
            .background(Theme.Colors.background)
            .navigationTitle(Text("המלתחה"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("סיום") { dismiss() }
                }
            }
        }
        // A light tap whenever the look changes, so it's felt as well as seen.
        // Keyed to the whole look, not the current tab's item — switching
        // tabs would otherwise tap for nothing.
        .sensoryFeedback(.impact(weight: .light), trigger: look)
    }

    // MARK: - Preview

    /// The rat, large, on a soft spotlight — or in front of the background it
    /// wears. Taps make it wave.
    private var preview: some View {
        Button {
            wave()
        } label: {
            idlingRat
                .frame(height: Self.previewHeight)
                // A soft floor shadow under the feet. Placed from the
                // canvas's own coordinates, not by eye: the feet rest at
                // y≈568 of 660, well above the canvas's bottom edge, so
                // aligning to the frame's bottom left the rat floating.
                .background(alignment: .top) {
                    Ellipse()
                        .fill(Theme.Colors.accent.opacity(0.08))
                        .frame(width: 150, height: 22)
                        .offset(y: Self.previewHeight * Self.feetY - 11)
                }
                // The canvas runs on well below the feet (they rest at 568 of
                // 660); take that empty band back out of the layout, keeping
                // just enough for the shadow, so the tabs sit under the rat.
                .padding(.bottom, -Self.previewHeight * (1 - Self.feetY) + Theme.Spacing.md)
                .frame(maxWidth: .infinity)
                // A worn background fills the whole canvas; keep it to a card
                // the size of the preview rather than running under the tabs.
                .clipShape(RoundedRectangle(cornerRadius: look.items[.background] == nil ? 0 : 28, style: .continuous))
                .padding(.top, Theme.Spacing.sm)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("הקש כדי שהעכבר ינופף"))
    }

    /// One chip per slot, scrolling sideways — eight don't fit a segmented
    /// control at phone width. The filter-chip look from the transactions
    /// list.
    private var tabs: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Spacing.sm) {
                ForEach(WardrobeSlot.tabOrder) { tab in
                    let isSelected = tab == slot
                    Button {
                        slot = tab
                    } label: {
                        Text(tab.hebrewLabel)
                            .font(Theme.Typography.bodySmall)
                            .fontWeight(isSelected ? .semibold : .regular)
                            .foregroundStyle(isSelected ? Theme.Colors.accent : Theme.Colors.textSecondary)
                            .padding(.horizontal, Theme.Spacing.sm + Theme.Spacing.xs)
                            .padding(.vertical, Theme.Spacing.sm)
                            .background(
                                isSelected ? Theme.Colors.accent.opacity(0.12) : Theme.Colors.surface,
                                in: .capsule
                            )
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
        // Bleed to the screen edges so chips scroll off them rather than
        // vanishing at the gutter, and put the gutter back as a margin.
        .padding(.horizontal, -Theme.Spacing.lg)
        .contentMargins(.horizontal, Theme.Spacing.lg, for: .scrollContent)
    }

    /// The rat, alive: a slow breath (a slight vertical stretch) and a gentle
    /// sway, looping. Both pivot on the feet, so it moves without sliding off
    /// its shadow. The two tracks share one 4.8 s period so the loop has no
    /// seam. Under Reduce Motion it stands still.
    @ViewBuilder
    private var idlingRat: some View {
        let rat = wavingRat
        if reduceMotion {
            rat
        } else {
            let feet = UnitPoint(x: 0.5, y: Self.feetY)
            KeyframeAnimator(initialValue: IdleMotion(), repeating: true) { motion in
                rat
                    .scaleEffect(x: 1, y: motion.breath, anchor: feet)
                    .rotationEffect(.degrees(motion.sway), anchor: feet)
            } keyframes: { _ in
                KeyframeTrack(\.breath) {
                    CubicKeyframe(1.012, duration: 1.2)
                    CubicKeyframe(1.0, duration: 1.2)
                    CubicKeyframe(1.012, duration: 1.2)
                    CubicKeyframe(1.0, duration: 1.2)
                }
                KeyframeTrack(\.sway) {
                    CubicKeyframe(1.2, duration: 1.2)
                    CubicKeyframe(0, duration: 1.2)
                    CubicKeyframe(-1.2, duration: 1.2)
                    CubicKeyframe(0, duration: 1.2)
                }
            }
        }
    }

    /// The rat's wave: the right arm swings up and waves about its
    /// shoulder while the left foot kicks out — every layer riding its limb,
    /// so a sleeve, a pant leg and a shoe move with it in any outfit.
    ///
    /// Under Reduce Motion the arm steps to the wave pose and back, with no
    /// swing and no kick.
    private var wavingRat: some View {
        KeyframeAnimator(initialValue: AvatarRig.rest, trigger: waveCount) { rig in
            UserAvatar(crop: .fullBody, rig: reduceMotion ? rig.steppedToWave : rig, showsBackground: true)
        } keyframes: { _ in
            KeyframeTrack(\.rightArm) {
                CubicKeyframe(-135, duration: 0.3)
                CubicKeyframe(-115, duration: 0.18)
                CubicKeyframe(-150, duration: 0.18)
                CubicKeyframe(-120, duration: 0.18)
                CubicKeyframe(-140, duration: 0.18)
                CubicKeyframe(-135, duration: 0.12)
                CubicKeyframe(0, duration: 0.35)
            }
            KeyframeTrack(\.leftLeg) {
                LinearKeyframe(0, duration: 0.15)
                CubicKeyframe(15, duration: 0.2)
                LinearKeyframe(15, duration: 0.8)
                CubicKeyframe(0, duration: 0.3)
            }
        }
    }

    private func wave() {
        waveCount += 1
    }

    // MARK: - Content

    private var tabContent: some View {
        VStack(spacing: Theme.Spacing.lg) {
            colorRows(for: slot)
            itemGrid(for: slot)
        }
    }

    /// The colour rows for what's worn in `slot`, if it can be recoloured.
    @ViewBuilder
    private func colorRows(for slot: WardrobeSlot) -> some View {
        if let item = look.items[slot], item.hasMain {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                ColorSwatchRow(title: item.hasTrim ? "צבע ראשי" : "צבע", colors: WardrobePalette.clothing,
                               selected: look.color(slot, .main)?.id,
                               unlockLevel: { item.unlockLevel(of: $0) }, level: level) { color in
                    WardrobeService.setColor(color, for: slot, atLevel: level, in: modelContext)
                }
                if item.hasTrim {
                    ColorSwatchRow(title: "צבע משני", colors: WardrobePalette.clothing,
                                   selected: look.color(slot, .trim)?.id,
                                   unlockLevel: { item.unlockLevel(of: $0) }, level: level) { color in
                        WardrobeService.setColor(color, trim: true, for: slot, atLevel: level, in: modelContext)
                    }
                }
            }
            .padding(Theme.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.Colors.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        }
    }

    private func itemGrid(for slot: WardrobeSlot) -> some View {
        // Three to a row, always: at phone width that makes each tile about
        // a third of the screen, big enough to read the item on the rat.
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Spacing.md, alignment: .top), count: 3),
            spacing: Theme.Spacing.md
        ) {
            // "Nothing" first: the way to take the current item off.
            WardrobeItemTile(slot: slot, item: nil, look: look, level: level, isEquipped: look.items[slot] == nil) {
                WardrobeService.unequip(slot, in: modelContext)
            }

            ForEach(WardrobeItem.items(in: slot)) { item in
                let isEquipped = look.items[slot]?.id == item.id
                WardrobeItemTile(slot: slot, item: item, look: look, level: level, isEquipped: isEquipped) {
                    // Tapping what's already on takes it off again.
                    if isEquipped {
                        WardrobeService.unequip(slot, in: modelContext)
                    } else {
                        WardrobeService.equip(item, atLevel: level, in: modelContext)
                        waveCount += 1
                    }
                }
            }
        }
    }
}

/// A row of colour swatches with its title: the picked one ringed and
/// checked, locked ones dimmed with a lock. A locked swatch says when it
/// opens rather than doing nothing.
struct ColorSwatchRow: View {
    let title: LocalizedStringKey
    let colors: [WardrobeColor]
    let selected: String?
    let unlockLevel: (WardrobeColor) -> Int
    let level: Int
    let onPick: (WardrobeColor) -> Void

    @State private var lockedNote: WardrobeColor?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Text(title)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                if let name = colors.first(where: { $0.id == selected })?.name {
                    Text(verbatim: name)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.textPrimary)
                }
            }
            // Opens on the picked colour, which may be far along the row.
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: Theme.Spacing.sm) {
                        ForEach(colors) { color in
                            swatch(color).id(color.id)
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 2)
                }
                .scrollIndicators(.hidden)
                .onAppear {
                    if let selected { proxy.scrollTo(selected, anchor: .center) }
                }
            }
        }
    }

    private func swatch(_ color: WardrobeColor) -> some View {
        let opens = unlockLevel(color)
        let isLocked = level < opens
        let isSelected = color.id == selected
        return Button {
            if isLocked { lockedNote = color } else { onPick(color) }
        } label: {
            ZStack {
                Circle().fill(Color(avatarHex: color.hex))
                if color.isMetal {
                    // A sheen, so silver and gold read as metal, not grey and mustard.
                    Circle().fill(LinearGradient(colors: [.white.opacity(0.7), .clear, .black.opacity(0.2)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                Circle().strokeBorder(Theme.Colors.separator, lineWidth: 1)
                if isSelected {
                    Circle().strokeBorder(Theme.Colors.accent, lineWidth: 3).padding(-4)
                }
                if isLocked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .shadow(radius: 1)
                }
            }
            .frame(width: 32, height: 32)
            .opacity(isLocked ? 0.45 : 1)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: color.name))
        .accessibilityValue(Text(isSelected ? String(localized: "נבחר") : isLocked ? String(localized: "נעול, נפתח ברמה \(opens)") : ""))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .popover(isPresented: Binding(get: { lockedNote == color }, set: { if !$0 { lockedNote = nil } })) {
            Label("נפתח ברמה \(opens)", systemImage: "lock.fill")
                .font(Theme.Typography.caption)
                .padding(Theme.Spacing.md)
                .presentationCompactAdaptation(.popover)
        }
    }
}

#Preview {
    WardrobeView()
        .modelContainer(for: OshRatSchema.models, inMemory: true)
}

/// The wardrobe rat's idle loop, as the values `KeyframeAnimator` interpolates.
private struct IdleMotion {
    /// Vertical scale around the feet; 1 is at rest.
    var breath: CGFloat = 1
    /// Degrees around the feet.
    var sway: Double = 0
}
