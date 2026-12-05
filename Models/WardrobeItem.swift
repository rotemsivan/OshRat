import Foundation

/// Where an item sits on the rat. The exact stacking lives in `AvatarLayers`;
/// roughly, back to front: background, shoes and pants (on the legs, behind
/// the body), the top, neckwear, then glasses and hat on the head, and a prop
/// in the right paw.
enum WardrobeSlot: String, CaseIterable, Identifiable {
    case background, shoes, pants, outfit, neck, glasses, hat, prop

    var id: String { rawValue }

    /// The wardrobe's tab label.
    var hebrewLabel: String {
        switch self {
        case .background: return "רקעים"
        case .shoes:      return "נעליים"
        case .pants:      return "מכנסיים"
        case .outfit:     return "חולצות"
        case .neck:       return "לצוואר"
        case .glasses:    return "משקפיים"
        case .hat:        return "כובעים"
        case .prop:       return "ביד"
        }
    }

    /// Whether the slot has anything to draw on `canvas`. The bust stops at
    /// the waist, so pants and shoes only exist on the full body.
    func isDrawn(on canvas: AvatarCanvas) -> Bool {
        switch self {
        case .pants, .shoes: return canvas == .full
        default:             return true
        }
    }

    /// The order the wardrobe's tabs appear in — what a user reaches for
    /// first, head to toe, then what they hold and what's behind them.
    static let tabOrder: [WardrobeSlot] = [.hat, .glasses, .outfit, .neck, .pants, .shoes, .prop, .background]
}

/// The two canvases every piece of art is cut for, named as the asset-name
/// suffix: the bust (400×520) and the full body (360×660).
enum AvatarCanvas: String {
    case bust, full
}

/// Which of a pair of limbs — the rat's own left and right as the art draws
/// them (its left is the canvas's left; the art is never mirrored, RTL or not).
enum LimbSide: String, CaseIterable {
    case left, right
}

/// The tinted channels a piece of art is drawn in (see `Scripts/ratart/kit.py`):
/// `main` and `trim` are drawn in neutral greys and multiplied by the colours
/// the user picked; `ink` is final colour and never tinted.
enum WardrobeChannel: String {
    case main, trim, ink
}

/// One colour a garment can take. `unlockLevel` 1 means
/// it's there from the start.
struct WardrobeColor: Identifiable, Hashable {
    /// Persisted in `MascotConfig.colorsRaw` — **never rename**.
    let id: String
    /// Final Hebrew text.
    let name: String
    /// 0xRRGGBB.
    let hex: UInt32
    var unlockLevel = 1
    /// Silver and gold: the rare colourways.
    var isMetal = false
}

/// The garment colours. Curated rather than a free colour picker: every
/// colour here is chosen to sit well with the others and with the app's
/// palette, and the two metals are rewards.
enum WardrobePalette {
    static let clothing: [WardrobeColor] = [
        WardrobeColor(id: "white", name: "לבן", hex: 0xF4F2EC),
        WardrobeColor(id: "cream", name: "שמנת", hex: 0xEFE4CC),
        WardrobeColor(id: "beige", name: "בז׳", hex: 0xD9C7A6),
        WardrobeColor(id: "sand", name: "חול", hex: 0xD8BF8A),
        WardrobeColor(id: "khaki", name: "חאקי", hex: 0xA89C6A),
        WardrobeColor(id: "camel", name: "קאמל", hex: 0xC08A52),
        WardrobeColor(id: "tan", name: "חום בהיר", hex: 0xA87650),
        WardrobeColor(id: "brown", name: "חום", hex: 0x7A5238),
        WardrobeColor(id: "red", name: "אדום", hex: 0xD9433C),
        WardrobeColor(id: "coral", name: "אלמוג", hex: 0xEF7E62),
        WardrobeColor(id: "orange", name: "כתום", hex: 0xE8833A),
        WardrobeColor(id: "mustard", name: "חרדל", hex: 0xD9A63A),
        WardrobeColor(id: "pink", name: "ורוד", hex: 0xEE9DB5),
        WardrobeColor(id: "lilac", name: "לילך", hex: 0xB9A3D9),
        WardrobeColor(id: "purple", name: "סגול", hex: 0x7E54A8),
        WardrobeColor(id: "sky", name: "תכלת", hex: 0x8EC3E8),
        WardrobeColor(id: "blue", name: "כחול", hex: 0x3F74C4),
        WardrobeColor(id: "navy", name: "כחול כהה", hex: 0x2C3E6B),
        WardrobeColor(id: "teal", name: "טורקיז", hex: 0x2E8C8A),
        WardrobeColor(id: "green", name: "ירוק", hex: 0x3C8A50),
        WardrobeColor(id: "olive", name: "זית", hex: 0x6E7440),
        WardrobeColor(id: "grey", name: "אפור", hex: 0x9A9AA2),
        WardrobeColor(id: "charcoal", name: "אפור כהה", hex: 0x4A4A52),
        WardrobeColor(id: "black", name: "שחור", hex: 0x2A2830),
        WardrobeColor(id: "silver", name: "כסף", hex: 0xC9CED6, unlockLevel: 7, isMetal: true),
        WardrobeColor(id: "gold", name: "זהב", hex: 0xE0B84A, unlockLevel: 15, isMetal: true),
    ]

    static func clothing(_ id: String?) -> WardrobeColor? {
        id.flatMap { id in clothing.first { $0.id == id } }
    }
}

/// The colours picked for one item: palette ids (`WardrobePalette.clothing`),
/// `nil` for the design's default.
struct ItemColors: Equatable, Hashable {
    var main: String?
    var trim: String?

    var isEmpty: Bool { main == nil && trim == nil }

    // MARK: Stored form — `slot=main,trim;slot=main` (`MascotConfig.colorsRaw`)

    static func parse(_ raw: String?) -> [WardrobeSlot: ItemColors] {
        var out: [WardrobeSlot: ItemColors] = [:]
        for entry in (raw ?? "").split(separator: ";") {
            let pair = entry.split(separator: "=", maxSplits: 1).map(String.init)
            guard pair.count == 2, let slot = WardrobeSlot(rawValue: pair[0]) else { continue }
            let ids = pair[1].split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            out[slot] = ItemColors(main: ids.first.flatMap { $0.isEmpty ? nil : $0 },
                                   trim: ids.count > 1 && !ids[1].isEmpty ? ids[1] : nil)
        }
        return out
    }

    static func format(_ colors: [WardrobeSlot: ItemColors]) -> String? {
        let parts = WardrobeSlot.allCases.compactMap { slot -> String? in
            guard let c = colors[slot], !c.isEmpty else { return nil }
            return "\(slot.rawValue)=\(c.main ?? ""),\(c.trim ?? "")"
        }
        return parts.isEmpty ? nil : parts.joined(separator: ";")
    }
}

/// One wardrobe design — "the hoodie", worn in any colour of the palette.
///
/// The catalogue is **code, not data**, like `Achievement`: only what's
/// equipped and in which colours is persisted (`MascotConfig`), so adding or
/// rebalancing designs is an edit, never a migration. Unlocks aren't stored:
/// they derive from the level, which never goes down.
///
/// The art is generated by `Scripts/make_wardrobe_art.py` into
/// `Wardrobe/<Slot>/`, fitted onto the Bare rat's two canvases, and
/// `WardrobeArt.layers` (generated beside it) lists which parts and channels
/// each design has. A design with a `main` channel can be recoloured; one
/// with a `trim` channel has a second, accent colour.
struct WardrobeItem: Identifiable, Hashable {
    /// Persisted in `MascotConfig` and the asset-name stem — **never rename**.
    let id: String
    /// Final Hebrew text.
    let name: String
    let slot: WardrobeSlot
    /// The level that unlocks it — every colour of it at once.
    let unlockLevel: Int
    /// The colour it comes in until the user picks another. `nil` for a
    /// design drawn in its own colours (the crown, the coin).
    var defaultMain: String? = nil
    var defaultTrim: String? = nil
    /// Frames come in metal as a matter of course: for glasses, silver and
    /// gold aren't the rare colourway, so they open with the design.
    var metalIsBasic = false

    /// Rarity, from the level: the achievement metals, so a gold hat and a
    /// gold patch read as the same kind of rare. Bronze through 6, silver
    /// 7–14, gold from 15.
    var tier: AchievementTier {
        switch unlockLevel {
        case ..<7:  return .bronze
        case ..<15: return .silver
        default:    return .gold
        }
    }

    /// Part → channels, from the generated manifest.
    var art: [String: [WardrobeChannel]] { WardrobeArt.layers[id] ?? [:] }

    var hasMain: Bool { art.values.contains { $0.contains(.main) } }
    var hasTrim: Bool { art.values.contains { $0.contains(.trim) } }

    /// The channels to draw for `part` (`""` for a one-piece design), in
    /// order — empty if the design has nothing there.
    func channels(_ part: String = "") -> [WardrobeChannel] {
        art[part] ?? []
    }

    /// The asset for one part's channel on `canvas`.
    func assetName(_ part: String, _ channel: WardrobeChannel, on canvas: AvatarCanvas) -> String {
        let stem = part.isEmpty ? id : "\(id)-\(part)"
        return "\(stem)-\(channel.rawValue)-\(canvas.rawValue)"
    }

    func isUnlocked(atLevel level: Int) -> Bool {
        level >= unlockLevel
    }

    /// The level from which `color` can be worn on this design: the design's
    /// own level, or the colour's if that's later (gold is rare — except on
    /// glasses frames).
    func unlockLevel(of color: WardrobeColor) -> Int {
        if color.isMetal && metalIsBasic { return unlockLevel }
        return max(unlockLevel, color.unlockLevel)
    }
}

extension WardrobeItem {

    /// Every design, by unlock level.
    ///
    /// The ladder front-loads the first rewards (level 2 is reached during
    /// onboarding) and spaces the rest along the XP curve: level 5 is about a
    /// month of logging, 12 about four months, 20 about eleven.
    ///
    /// A design may move **earlier** but never later — later would take it
    /// off a rat already wearing it (see `UserAvatar.visibleLook`). Every
    /// design that replaced a set of colour items from 1.2 unlocks no later
    /// than the earliest of them (`legacy`).
    ///
    /// Names are final Hebrew text; a geresh is U+05F3 (׳), not an apostrophe.
    static let catalogue: [WardrobeItem] = [
        // MARK: Bronze — levels 2–6
        WardrobeItem(id: "item-hat-cap", name: "כובע מצחייה", slot: .hat, unlockLevel: 2, defaultMain: "red", defaultTrim: "red"),
        WardrobeItem(id: "item-outfit-tee", name: "חולצת טי", slot: .outfit, unlockLevel: 2, defaultMain: "white", defaultTrim: "white"),
        WardrobeItem(id: "item-pants-jeans", name: "ג׳ינס", slot: .pants, unlockLevel: 2, defaultMain: "blue"),
        WardrobeItem(id: "item-prop-coin", name: "מטבע", slot: .prop, unlockLevel: 2),
        WardrobeItem(id: "item-background-spotlight", name: "זרקור", slot: .background, unlockLevel: 2, defaultMain: "sky"),

        WardrobeItem(id: "item-glasses-reading", name: "משקפי קריאה", slot: .glasses, unlockLevel: 3, defaultMain: "black", metalIsBasic: true),
        WardrobeItem(id: "item-shoes-sneakers", name: "סניקרס", slot: .shoes, unlockLevel: 3, defaultMain: "white", defaultTrim: "red"),
        WardrobeItem(id: "item-hat-party", name: "כובע מסיבה", slot: .hat, unlockLevel: 3, defaultMain: "blue", defaultTrim: "pink"),
        WardrobeItem(id: "item-outfit-tank", name: "גופייה", slot: .outfit, unlockLevel: 3, defaultMain: "white", defaultTrim: "white"),
        WardrobeItem(id: "item-neck-scarf", name: "צעיף", slot: .neck, unlockLevel: 3, defaultMain: "red", defaultTrim: "white"),
        WardrobeItem(id: "item-background-sunburst", name: "שמש", slot: .background, unlockLevel: 3, defaultMain: "cream", defaultTrim: "mustard"),

        WardrobeItem(id: "item-hat-beanie", name: "כובע גרב", slot: .hat, unlockLevel: 4, defaultMain: "red", defaultTrim: "red"),
        WardrobeItem(id: "item-hat-propeller", name: "כובע פרופלור", slot: .hat, unlockLevel: 4, defaultMain: "red", defaultTrim: "white"),
        WardrobeItem(id: "item-pants-shorts", name: "מכנסיים קצרים", slot: .pants, unlockLevel: 4, defaultMain: "khaki"),
        WardrobeItem(id: "item-outfit-polo", name: "חולצת פולו", slot: .outfit, unlockLevel: 4, defaultMain: "green", defaultTrim: "white"),
        WardrobeItem(id: "item-prop-coffee", name: "קפה הפוך", slot: .prop, unlockLevel: 4, defaultMain: "tan"),

        WardrobeItem(id: "item-glasses-round", name: "משקפיים עגולים", slot: .glasses, unlockLevel: 5, defaultMain: "gold", metalIsBasic: true),
        WardrobeItem(id: "item-outfit-vtee", name: "חולצת וי", slot: .outfit, unlockLevel: 5, defaultMain: "pink", defaultTrim: "pink"),
        WardrobeItem(id: "item-pants-sweats", name: "מכנסי טרנינג", slot: .pants, unlockLevel: 5, defaultMain: "grey", defaultTrim: "white"),
        WardrobeItem(id: "item-shoes-slippers", name: "נעלי בית", slot: .shoes, unlockLevel: 5, defaultMain: "pink", defaultTrim: "white"),
        WardrobeItem(id: "item-neck-bandana", name: "בנדנה", slot: .neck, unlockLevel: 5, defaultMain: "red"),

        WardrobeItem(id: "item-hat-bucket", name: "כובע טמבל", slot: .hat, unlockLevel: 6, defaultMain: "sand", defaultTrim: "brown"),
        WardrobeItem(id: "item-outfit-hoodie", name: "קפוצ׳ון", slot: .outfit, unlockLevel: 6, defaultMain: "grey", defaultTrim: "grey"),
        WardrobeItem(id: "item-shoes-flats", name: "בלרינות", slot: .shoes, unlockLevel: 6, defaultMain: "beige", defaultTrim: "black"),
        WardrobeItem(id: "item-neck-tie", name: "עניבה", slot: .neck, unlockLevel: 6, defaultMain: "navy", defaultTrim: "red"),
        WardrobeItem(id: "item-prop-bag", name: "שקית קניות", slot: .prop, unlockLevel: 6, defaultMain: "coral", defaultTrim: "white"),

        // MARK: Silver — levels 7–14
        WardrobeItem(id: "item-glasses-aviator", name: "משקפי טייסים", slot: .glasses, unlockLevel: 7, defaultMain: "gold", metalIsBasic: true),
        WardrobeItem(id: "item-outfit-sweater", name: "סוודר פסים", slot: .outfit, unlockLevel: 7, defaultMain: "navy", defaultTrim: "white"),
        WardrobeItem(id: "item-hat-headphones", name: "אוזניות", slot: .hat, unlockLevel: 7, defaultMain: "black", defaultTrim: "red"),
        WardrobeItem(id: "item-background-beach", name: "חוף", slot: .background, unlockLevel: 7, defaultMain: "sky", defaultTrim: "teal"),

        WardrobeItem(id: "item-hat-beret", name: "ברט", slot: .hat, unlockLevel: 8, defaultMain: "black"),
        WardrobeItem(id: "item-outfit-denim", name: "ז׳קט ג׳ינס", slot: .outfit, unlockLevel: 8, defaultMain: "blue"),
        WardrobeItem(id: "item-pants-trousers", name: "מכנסיים מחויטים", slot: .pants, unlockLevel: 8, defaultMain: "beige"),
        WardrobeItem(id: "item-shoes-rainboots", name: "מגפי גשם", slot: .shoes, unlockLevel: 8, defaultMain: "mustard", defaultTrim: "white"),
        WardrobeItem(id: "item-prop-piggy", name: "קופת חיסכון", slot: .prop, unlockLevel: 8, defaultMain: "pink"),

        WardrobeItem(id: "item-glasses-wayfarer", name: "משקפי שמש", slot: .glasses, unlockLevel: 9, defaultMain: "black"),
        WardrobeItem(id: "item-outfit-cardigan", name: "קרדיגן", slot: .outfit, unlockLevel: 9, defaultMain: "beige", defaultTrim: "beige"),
        WardrobeItem(id: "item-outfit-jersey", name: "חולצת ספורט", slot: .outfit, unlockLevel: 9, defaultMain: "blue", defaultTrim: "white"),
        WardrobeItem(id: "item-shoes-oxfords", name: "נעלי אוקספורד", slot: .shoes, unlockLevel: 9, defaultMain: "brown"),
        WardrobeItem(id: "item-hat-chef", name: "כובע שף", slot: .hat, unlockLevel: 9, defaultMain: "white"),
        WardrobeItem(id: "item-background-city", name: "עיר", slot: .background, unlockLevel: 9, defaultMain: "sky", defaultTrim: "charcoal"),

        WardrobeItem(id: "item-hat-fedora", name: "פדורה", slot: .hat, unlockLevel: 10, defaultMain: "tan", defaultTrim: "black"),
        WardrobeItem(id: "item-outfit-bomber", name: "מעיל בומבר", slot: .outfit, unlockLevel: 10, defaultMain: "olive", defaultTrim: "black"),
        WardrobeItem(id: "item-pants-skirt", name: "חצאית", slot: .pants, unlockLevel: 10, defaultMain: "navy", defaultTrim: "navy"),
        WardrobeItem(id: "item-neck-bowtie", name: "פפיון", slot: .neck, unlockLevel: 10, defaultMain: "red", defaultTrim: "red"),
        WardrobeItem(id: "item-prop-donut", name: "סופגנייה", slot: .prop, unlockLevel: 10, defaultMain: "pink"),

        WardrobeItem(id: "item-glasses-cateye", name: "משקפי חתול", slot: .glasses, unlockLevel: 11, defaultMain: "red"),
        WardrobeItem(id: "item-outfit-puffer", name: "וסט פוך", slot: .outfit, unlockLevel: 11, defaultMain: "red"),
        WardrobeItem(id: "item-outfit-blazer", name: "בלייזר", slot: .outfit, unlockLevel: 11, defaultMain: "navy"),
        WardrobeItem(id: "item-shoes-boots", name: "מגפונים", slot: .shoes, unlockLevel: 11, defaultMain: "brown"),
        WardrobeItem(id: "item-prop-wallet", name: "ארנק", slot: .prop, unlockLevel: 11, defaultMain: "brown"),

        WardrobeItem(id: "item-glasses-oversized", name: "משקפיים גדולים", slot: .glasses, unlockLevel: 12, defaultMain: "pink"),
        WardrobeItem(id: "item-outfit-blazerw", name: "ז׳קט מחויט", slot: .outfit, unlockLevel: 12, defaultMain: "cream"),
        WardrobeItem(id: "item-shoes-heels", name: "נעלי עקב", slot: .shoes, unlockLevel: 12, defaultMain: "red", defaultTrim: "red"),
        WardrobeItem(id: "item-pants-overalls", name: "אוברול", slot: .pants, unlockLevel: 12, defaultMain: "blue"),
        WardrobeItem(id: "item-background-stars", name: "לילה", slot: .background, unlockLevel: 12, defaultMain: "navy"),

        WardrobeItem(id: "item-hat-cowboy", name: "כובע בוקרים", slot: .hat, unlockLevel: 13, defaultMain: "brown", defaultTrim: "black"),
        WardrobeItem(id: "item-outfit-waistcoat", name: "וסט", slot: .outfit, unlockLevel: 13, defaultMain: "charcoal"),
        WardrobeItem(id: "item-outfit-trench", name: "מעיל טרנץ׳", slot: .outfit, unlockLevel: 13, defaultMain: "beige", defaultTrim: "beige"),
        WardrobeItem(id: "item-glasses-goggles", name: "משקפי סקי", slot: .glasses, unlockLevel: 13, defaultMain: "white", defaultTrim: "black"),

        WardrobeItem(id: "item-hat-graduation", name: "כובע בוגרים", slot: .hat, unlockLevel: 14, defaultMain: "black", defaultTrim: "mustard"),
        WardrobeItem(id: "item-outfit-overcoat", name: "מעיל צמר", slot: .outfit, unlockLevel: 14, defaultMain: "camel"),
        WardrobeItem(id: "item-shoes-hightops", name: "סניקרס גבוהות", slot: .shoes, unlockLevel: 14, defaultMain: "black", defaultTrim: "white"),

        // MARK: Gold — level 15 on, where every level costs the same
        WardrobeItem(id: "item-glasses-party-star", name: "משקפי כוכבים", slot: .glasses, unlockLevel: 15, defaultMain: "gold", metalIsBasic: true),
        WardrobeItem(id: "item-hat-tophat", name: "צילינדר", slot: .hat, unlockLevel: 16, defaultMain: "black", defaultTrim: "red"),
        WardrobeItem(id: "item-background-vault", name: "הכספת", slot: .background, unlockLevel: 16, defaultMain: "charcoal", defaultTrim: "grey"),
        WardrobeItem(id: "item-outfit-tuxedo", name: "טוקסידו", slot: .outfit, unlockLevel: 17, defaultMain: "black", defaultTrim: "black"),
        WardrobeItem(id: "item-pants-tuxedo", name: "מכנסי טוקסידו", slot: .pants, unlockLevel: 17, defaultMain: "black", defaultTrim: "charcoal"),
        WardrobeItem(id: "item-glasses-party-heart", name: "משקפי לבבות", slot: .glasses, unlockLevel: 18, defaultMain: "red"),
        WardrobeItem(id: "item-neck-medal", name: "מדליה", slot: .neck, unlockLevel: 18, defaultMain: "blue"),
        WardrobeItem(id: "item-hat-wizard", name: "כובע קוסם", slot: .hat, unlockLevel: 19, defaultMain: "purple", defaultTrim: "mustard"),
        WardrobeItem(id: "item-glasses-monocle", name: "מונוקל", slot: .glasses, unlockLevel: 21, defaultMain: "gold", metalIsBasic: true),
        WardrobeItem(id: "item-hat-crown", name: "כתר", slot: .hat, unlockLevel: 23),
        WardrobeItem(id: "item-prop-trophy", name: "גביע", slot: .prop, unlockLevel: 24),
        // The capstone: together these dress the rat as the Classic mascot
        // from the onboarding screen — the user earns the brand.
        WardrobeItem(id: "item-outfit-suit-classic", name: "החליפה הקלאסית", slot: .outfit, unlockLevel: 25, defaultMain: "navy", defaultTrim: "navy"),
        WardrobeItem(id: "item-hat-classic", name: "הכובע הקלאסי", slot: .hat, unlockLevel: 25, defaultMain: "navy", defaultTrim: "mustard"),
        WardrobeItem(id: "item-pants-suit-classic", name: "מכנסי החליפה הקלאסית", slot: .pants, unlockLevel: 25, defaultMain: "navy"),
    ]

    static func withID(_ id: String) -> WardrobeItem? {
        byID[id]
    }

    private static let byID: [String: WardrobeItem] =
        Dictionary(uniqueKeysWithValues: catalogue.map { ($0.id, $0) })

    static func items(in slot: WardrobeSlot) -> [WardrobeItem] {
        catalogue.filter { $0.slot == slot }
    }

    /// What reaching exactly `level` unlocks — what the level-up toast
    /// announces.
    static func unlocked(exactlyAt level: Int) -> [WardrobeItem] {
        catalogue.filter { $0.unlockLevel == level }
    }

    /// A stored id, read: today's design ids as they are, and the 1.2 colour
    /// items ("item-hat-cap-red") as their design plus the colour they named,
    /// so an update keeps the rat dressed exactly as it was.
    static func resolve(_ storedID: String) -> (item: WardrobeItem, legacyColor: String?)? {
        if let item = withID(storedID) { return (item, nil) }
        guard let (design, color) = legacy[storedID], let item = withID(design) else { return nil }
        return (item, color)
    }

    /// 1.2's colour items → (design, colour). Generated once from that
    /// catalogue; a tortoiseshell frame is brown now, and the gold crown is
    /// the crown.
    static let legacy: [String: (String, String?)] = [
        "item-hat-cap-red": ("item-hat-cap", "red"),
        "item-outfit-tee-white": ("item-outfit-tee", "white"),
        "item-outfit-tee-black": ("item-outfit-tee", "black"),
        "item-outfit-tee-red": ("item-outfit-tee", "red"),
        "item-outfit-tee-green": ("item-outfit-tee", "green"),
        "item-outfit-tee-navy": ("item-outfit-tee", "navy"),
        "item-pants-jeans-blue": ("item-pants-jeans", "blue"),
        "item-pants-jeans-black": ("item-pants-jeans", "black"),
        "item-hat-cap-green": ("item-hat-cap", "green"),
        "item-glasses-reading-black": ("item-glasses-reading", "black"),
        "item-glasses-reading-gold": ("item-glasses-reading", "gold"),
        "item-shoes-sneakers-white": ("item-shoes-sneakers", "white"),
        "item-shoes-sneakers-black": ("item-shoes-sneakers", "black"),
        "item-shoes-sneakers-red": ("item-shoes-sneakers", "red"),
        "item-hat-beanie-red": ("item-hat-beanie", "red"),
        "item-hat-beanie-navy": ("item-hat-beanie", "navy"),
        "item-hat-beanie-mustard": ("item-hat-beanie", "mustard"),
        "item-hat-propeller-red": ("item-hat-propeller", "red"),
        "item-pants-shorts-khaki": ("item-pants-shorts", "khaki"),
        "item-pants-shorts-red": ("item-pants-shorts", "red"),
        "item-hat-cap-navy": ("item-hat-cap", "navy"),
        "item-hat-propeller-green": ("item-hat-propeller", "green"),
        "item-outfit-vtee-white": ("item-outfit-vtee", "white"),
        "item-outfit-vtee-pink": ("item-outfit-vtee", "pink"),
        "item-outfit-vtee-lilac": ("item-outfit-vtee", "lilac"),
        "item-pants-sweats-grey": ("item-pants-sweats", "grey"),
        "item-pants-sweats-navy": ("item-pants-sweats", "navy"),
        "item-hat-bucket-green": ("item-hat-bucket", "green"),
        "item-hat-bucket-sand": ("item-hat-bucket", "sand"),
        "item-hat-propeller-navy": ("item-hat-propeller", "navy"),
        "item-outfit-hoodie-grey": ("item-outfit-hoodie", "grey"),
        "item-outfit-hoodie-navy": ("item-outfit-hoodie", "navy"),
        "item-outfit-hoodie-mustard": ("item-outfit-hoodie", "mustard"),
        "item-shoes-flats-beige": ("item-shoes-flats", "beige"),
        "item-shoes-flats-pink": ("item-shoes-flats", "pink"),
        "item-glasses-aviator-gold": ("item-glasses-aviator", "gold"),
        "item-glasses-aviator-silver": ("item-glasses-aviator", "silver"),
        "item-hat-beret-black": ("item-hat-beret", "black"),
        "item-hat-beret-red": ("item-hat-beret", "red"),
        "item-outfit-denim-blue": ("item-outfit-denim", "blue"),
        "item-outfit-denim-black": ("item-outfit-denim", "black"),
        "item-pants-trousers-beige": ("item-pants-trousers", "beige"),
        "item-pants-trousers-charcoal": ("item-pants-trousers", "charcoal"),
        "item-glasses-wayfarer-black": ("item-glasses-wayfarer", "black"),
        "item-glasses-wayfarer-tortoise": ("item-glasses-wayfarer", "brown"),
        "item-outfit-cardigan-beige": ("item-outfit-cardigan", "beige"),
        "item-outfit-cardigan-lilac": ("item-outfit-cardigan", "lilac"),
        "item-shoes-oxfords-black": ("item-shoes-oxfords", "black"),
        "item-shoes-oxfords-brown": ("item-shoes-oxfords", "brown"),
        "item-hat-fedora-charcoal": ("item-hat-fedora", "charcoal"),
        "item-hat-fedora-tan": ("item-hat-fedora", "tan"),
        "item-outfit-bomber-black": ("item-outfit-bomber", "black"),
        "item-outfit-bomber-olive": ("item-outfit-bomber", "olive"),
        "item-pants-skirt-navy": ("item-pants-skirt", "navy"),
        "item-pants-skirt-pink": ("item-pants-skirt", "pink"),
        "item-glasses-cateye-red": ("item-glasses-cateye", "red"),
        "item-glasses-cateye-tortoise": ("item-glasses-cateye", "brown"),
        "item-outfit-puffer-red": ("item-outfit-puffer", "red"),
        "item-outfit-puffer-navy": ("item-outfit-puffer", "navy"),
        "item-outfit-blazer-navy": ("item-outfit-blazer", "navy"),
        "item-outfit-blazer-charcoal": ("item-outfit-blazer", "charcoal"),
        "item-shoes-boots-black": ("item-shoes-boots", "black"),
        "item-shoes-boots-brown": ("item-shoes-boots", "brown"),
        "item-glasses-oversized-pink": ("item-glasses-oversized", "pink"),
        "item-glasses-oversized-white": ("item-glasses-oversized", "white"),
        "item-outfit-blazerw-cream": ("item-outfit-blazerw", "cream"),
        "item-outfit-blazerw-red": ("item-outfit-blazerw", "red"),
        "item-shoes-heels-black": ("item-shoes-heels", "black"),
        "item-shoes-heels-red": ("item-shoes-heels", "red"),
        "item-hat-cowboy-brown": ("item-hat-cowboy", "brown"),
        "item-hat-cowboy-sand": ("item-hat-cowboy", "sand"),
        "item-outfit-waistcoat-brown": ("item-outfit-waistcoat", "brown"),
        "item-outfit-waistcoat-charcoal": ("item-outfit-waistcoat", "charcoal"),
        "item-outfit-trench-beige": ("item-outfit-trench", "beige"),
        "item-outfit-trench-black": ("item-outfit-trench", "black"),
        "item-hat-graduation-black": ("item-hat-graduation", "black"),
        "item-outfit-overcoat-camel": ("item-outfit-overcoat", "camel"),
        "item-outfit-overcoat-charcoal": ("item-outfit-overcoat", "charcoal"),
        "item-hat-cap-gold": ("item-hat-cap", "gold"),
        "item-hat-tophat-black": ("item-hat-tophat", "black"),
        "item-outfit-tuxedo-black": ("item-outfit-tuxedo", "black"),
        "item-pants-tuxedo-black": ("item-pants-tuxedo", "black"),
        "item-hat-propeller-gold": ("item-hat-propeller", "gold"),
        "item-hat-crown-gold": ("item-hat-crown", nil),
        "item-shoes-sneakers-gold": ("item-shoes-sneakers", "gold"),
        "item-hat-classic-navy": ("item-hat-classic", "navy"),
    ]
}
