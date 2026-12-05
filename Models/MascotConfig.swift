import Foundation
import SwiftData

/// What the user's rat is wearing: one equipped item id per slot, `nil` for
/// "nothing" — which is how everyone starts, as the Bare rat.
///
/// Only the *choice* is stored. The items themselves are the code catalogue
/// (`WardrobeItem`), and what's unlocked derives from the level, so nothing
/// here can drift out of step with a rebalance (GAMIFICATION.md §4).
///
/// CloudKit rules as everywhere else: every property optional or defaulted,
/// no unique constraints. Like `UserProgress`, there's one row per user and
/// `WardrobeService.config(in:)` resolves to the oldest if two ever exist.
@Model
final class MascotConfig {
    var backgroundID: String?
    var outfitID: String?
    /// Added after the first three slots shipped. Optional with no default,
    /// so existing rows migrate to "no glasses" without a migration plan.
    var glassesID: String?
    var hatID: String?
    var propID: String?
    /// Added with the leg rig, the same way as `glassesID`.
    var pantsID: String?
    var shoesID: String?
    /// Added with the recolourable wardrobe (1.3): neckwear and the picked
    /// colours. Optional, so older rows read as "nothing round the neck,
    /// every item in its default colour".
    var neckID: String?
    /// The colours picked per slot, as `slot=main,trim;slot=main` — one
    /// string rather than fourteen columns, so a new slot needs no new
    /// stored property. Read and written through `colors(for:)`.
    var colorsRaw: String?

    var createdAt: Date = Date.now

    init() {
        self.createdAt = .now
    }

    func equippedID(for slot: WardrobeSlot) -> String? {
        switch slot {
        case .background: return backgroundID
        case .shoes:      return shoesID
        case .pants:      return pantsID
        case .outfit:     return outfitID
        case .glasses:    return glassesID
        case .hat:        return hatID
        case .prop:       return propID
        case .neck:       return neckID
        }
    }

    func setEquippedID(_ id: String?, for slot: WardrobeSlot) {
        switch slot {
        case .background: backgroundID = id
        case .shoes:      shoesID = id
        case .pants:      pantsID = id
        case .outfit:     outfitID = id
        case .glasses:    glassesID = id
        case .hat:        hatID = id
        case .prop:       propID = id
        case .neck:       neckID = id
        }
    }

    /// The colours picked for `slot`'s item, if any.
    func colors(for slot: WardrobeSlot) -> ItemColors {
        ItemColors.parse(colorsRaw)[slot] ?? ItemColors()
    }

    func setColors(_ colors: ItemColors, for slot: WardrobeSlot) {
        var all = ItemColors.parse(colorsRaw)
        all[slot] = colors.isEmpty ? nil : colors
        colorsRaw = ItemColors.format(all)
    }
}
