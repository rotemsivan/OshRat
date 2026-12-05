import SwiftUI
import SwiftData

/// Which canvas the avatar is drawn on — the bust (400×520) for spot art, or
/// the full body (360×660) for the wardrobe.
enum AvatarCrop {
    case bust, fullBody

    /// Width ÷ height of the canvas, for callers sizing a frame.
    var aspectRatio: CGFloat {
        switch self {
        case .bust:     return 400 / 520
        case .fullBody: return 360 / 660
        }
    }
}

/// The avatar drawn from an explicit outfit, as a rig: the Bare rat cut into
/// parts, each limb a group turned about its joint with whatever it wears
/// drawn *inside* the group, so a sleeve, a pant leg or a shoe takes exactly
/// its limb's rotation. Back to front:
///
///     background (only with `showsBackground`)
///     → tail → left leg (leg, pant leg, shoe) → right leg   full body only
///     → body → pants' hips → top's torso → top's collar → neckwear
///     → left arm (arm, sleeve) → right arm (arm, sleeve, prop)
///     → head → hat's shadow → glasses → hat
///
/// The legs sit behind the body so the hips hide their tops at any angle;
/// glasses sit under the hat so a brim can overlap the frames; the prop is
/// in the right paw, so it swings with a wave.
///
/// Every layer is on the same canvas and scaled to fit the same frame, which
/// is all it takes for them to register. The wardrobe's tiles use this
/// directly to preview an item on the rat; everything else uses `UserAvatar`.
struct AvatarLayers: View {
    let crop: AvatarCrop
    let rig: AvatarRig
    /// What's worn, in which colours.
    let look: AvatarLook
    /// The face. Only the bust has mood faces (`Scripts/make_mood_faces.py`);
    /// the full body always wears the calm one.
    var mood: MascotMood = .calm
    /// Draw the worn background behind the rat — only where the rat has room
    /// around it (the wardrobe, the profile picture).
    var showsBackground = false

    init(crop: AvatarCrop, pose: AvatarPose = .base, look: AvatarLook, mood: MascotMood = .calm, showsBackground: Bool = false) {
        self.init(crop: crop, rig: pose.rig, look: look, mood: mood, showsBackground: showsBackground)
    }

    init(crop: AvatarCrop, rig: AvatarRig, look: AvatarLook, mood: MascotMood = .calm, showsBackground: Bool = false) {
        self.crop = crop
        self.rig = rig
        self.look = look
        self.mood = mood
        self.showsBackground = showsBackground
    }

    var body: some View {
        ZStack {
            if showsBackground {
                item(.background)
            }
            if crop == .fullBody {
                part("tail")
                leg(.left)
                leg(.right)
            }
            part("body")
            item(.pants, "hips")
            item(.outfit, "torso")
            item(.outfit, "collar")
            item(.neck)
            arm(.left)
            arm(.right)
            part(crop == .bust ? "head\(mood.headSuffix)" : "head")
            item(.hat, "shadow")
            item(.glasses)
            item(.hat)
        }
        .aspectRatio(crop.aspectRatio, contentMode: .fit)
        // The pivots are canvas coordinates measured from the left, and the
        // art is never mirrored. Under the app's RTL layout a rotation's
        // anchor would be measured from the right instead, turning each arm
        // about the other shoulder. Nothing in here is text, so pin it.
        .environment(\.layoutDirection, .leftToRight)
    }

    // MARK: - Limbs

    /// An arm with its sleeve — and, in the right paw, the prop, so it
    /// swings with a wave.
    private func arm(_ side: LimbSide) -> some View {
        ZStack {
            part("arm-\(side.rawValue)")
            item(.outfit, "sleeve-\(side.rawValue)")
            if side == .right {
                item(.prop)
            }
        }
        .rotationEffect(rig.arm(side), anchor: crop.armPivot(side))
    }

    private func leg(_ side: LimbSide) -> some View {
        ZStack {
            part("leg-\(side.rawValue)")
            item(.pants, "leg-\(side.rawValue)")
            item(.shoes, side.rawValue)
        }
        .rotationEffect(rig.leg(side), anchor: crop.legPivot(side))
    }

    // MARK: - Layers

    private func part(_ name: String) -> some View {
        layer(named: "\(crop.rigPrefix)-\(name)")
    }

    /// Every channel the worn item has for `part`, tinted: the `main` and
    /// `trim` layers are drawn in greys and multiplied by the picked colours
    /// (`Scripts/wardrobe_art/kit.py`); `ink` is final colour.
    @ViewBuilder
    private func item(_ slot: WardrobeSlot, _ part: String = "") -> some View {
        if let item = look.items[slot], slot.isDrawn(on: crop.canvas) {
            ForEach(item.channels(part), id: \.self) { channel in
                let image = layer(named: item.assetName(part, channel, on: crop.canvas))
                if let color = look.color(slot, channel) {
                    image.colorMultiply(Color(avatarHex: color.hex))
                } else {
                    image
                }
            }
        }
    }

    private func layer(named name: String) -> some View {
        Image(name)
            .resizable()
            .scaledToFit()
    }
}

/// What the rat wears and in which colours, resolved to catalogue values.
/// Plain data, so `ImageRenderer` (the widget, the share card) can draw it
/// with no store at hand. Game data only: nothing here could carry an amount.
struct AvatarLook: Equatable {
    var items: [WardrobeSlot: WardrobeItem] = [:]
    /// Picked colours per slot; `nil` parts fall back to the item's defaults.
    var colors: [WardrobeSlot: ItemColors] = [:]

    static let bare = AvatarLook()

    /// The bare rat in `item` — a wardrobe tile's preview.
    static func trying(_ item: WardrobeItem?, colors: ItemColors = ItemColors()) -> AvatarLook {
        var look = AvatarLook()
        if let item {
            look.items[item.slot] = item
            look.colors[item.slot] = colors
        }
        return look
    }

    /// The palette colour an item's channel is drawn in; `nil` for ink.
    func color(_ slot: WardrobeSlot, _ channel: WardrobeChannel) -> WardrobeColor? {
        guard let item = items[slot] else { return nil }
        let picked = colors[slot] ?? ItemColors()
        let main = WardrobePalette.clothing(picked.main ?? item.defaultMain)
        switch channel {
        case .main: return main
        case .trim: return WardrobePalette.clothing(picked.trim ?? item.defaultTrim) ?? main
        case .ink:  return nil
        }
    }

    /// A string that changes whenever the drawing would — the widget digest
    /// compares it to decide whether the rat needs redrawing.
    var key: String {
        WardrobeSlot.allCases.compactMap { slot -> String? in
            guard let item = items[slot] else { return nil }
            let c = colors[slot] ?? ItemColors()
            return "\(item.id):\(c.main ?? ""):\(c.trim ?? "")"
        }
        .joined(separator: ",")
    }
}

extension Color {
    /// A palette colour (0xRRGGBB, sRGB).
    init(avatarHex hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

/// The user's own rat, wearing whatever they picked in the wardrobe — the
/// one view every appearance of the mascot goes through (the greeting, the
/// profile picture, the celebration toasts, the wardrobe itself), so a change
/// in the wardrobe shows everywhere at once.
///
/// Reads the store itself rather than taking the outfit as a parameter, so a
/// call site can't forget to pass it along and show a stale rat.
struct UserAvatar: View {
    var crop: AvatarCrop = .bust
    var rig: AvatarRig = .rest
    /// Only the greeting and the profile picture pass one (`MascotMood`).
    var mood: MascotMood = .calm
    var showsBackground = false

    @Query(sort: \MascotConfig.createdAt, order: .forward)
    private var configs: [MascotConfig]
    @Query(sort: \UserProgress.createdAt, order: .forward)
    private var progressRows: [UserProgress]

    init(crop: AvatarCrop = .bust, pose: AvatarPose = .base, mood: MascotMood = .calm, showsBackground: Bool = false) {
        self.init(crop: crop, rig: pose.rig, mood: mood, showsBackground: showsBackground)
    }

    /// For a caller animating the limbs itself.
    init(crop: AvatarCrop = .bust, rig: AvatarRig, mood: MascotMood = .calm, showsBackground: Bool = false) {
        self.crop = crop
        self.rig = rig
        self.mood = mood
        self.showsBackground = showsBackground
    }

    var body: some View {
        let look = Self.visibleLook(config: configs.first, level: progressRows.first?.level ?? 1)
        AvatarLayers(crop: crop, rig: rig, look: look, mood: mood, showsBackground: showsBackground)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(accessibilityLabel(for: look)))
    }

    /// The config, resolved: 1.2's colour items read as their design and
    /// colour, and anything the current level doesn't unlock — an item or a
    /// colour — quietly left off, which can only happen if the ladder is
    /// rebalanced upward. For callers with no store in their environment
    /// (`ImageRenderer`), too.
    static func visibleLook(config: MascotConfig?, level: Int) -> AvatarLook {
        var look = AvatarLook()
        guard let config else { return look }
        for slot in WardrobeSlot.allCases {
            guard let stored = config.equippedID(for: slot),
                  let (item, legacyColor) = WardrobeItem.resolve(stored),
                  item.isUnlocked(atLevel: level)
            else { continue }
            look.items[slot] = item
            var colors = config.colors(for: slot)
            if colors.main == nil { colors.main = legacyColor }
            colors.main = allowed(colors.main, on: item, level: level)
            colors.trim = allowed(colors.trim, on: item, level: level)
            look.colors[slot] = colors
        }
        return look
    }

    private static func allowed(_ id: String?, on item: WardrobeItem, level: Int) -> String? {
        guard let color = WardrobePalette.clothing(id), level >= item.unlockLevel(of: color) else { return nil }
        return color.id
    }

    /// Names only what this crop shows — a bust can't be wearing shoes.
    private func accessibilityLabel(for look: AvatarLook) -> String {
        let names = WardrobeSlot.tabOrder
            .filter { $0 != .background && $0.isDrawn(on: crop.canvas) }
            .compactMap { slot -> String? in
                guard let item = look.items[slot] else { return nil }
                if item.hasMain, let color = look.color(slot, .main) {
                    return "\(item.name) בצבע \(color.name)"
                }
                return item.name
            }
        guard !names.isEmpty else { return String(localized: "העכבר שלך") }
        return String(localized: "העכבר שלך, עם \(names.formatted(.list(type: .and)))")
    }
}
