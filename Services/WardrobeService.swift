import Foundation
import SwiftData

/// Reads and changes what the user's rat is wearing.
enum WardrobeService {

    /// The config row, created on first use. Resolves to the oldest row if
    /// several exist, matching `ProgressService.progress(in:)`.
    static func config(in context: ModelContext) -> MascotConfig {
        var descriptor = FetchDescriptor<MascotConfig>(
            sortBy: [SortDescriptor(\.createdAt, order: .forward)]
        )
        descriptor.fetchLimit = 1
        if let existing = try? context.fetch(descriptor).first {
            return existing
        }
        let created = MascotConfig()
        context.insert(created)
        return created
    }

    /// Put `item` on, replacing whatever was in its slot. Refuses an item the
    /// user's level hasn't unlocked — the wardrobe never offers one, but the
    /// rule belongs here rather than in a view.
    ///
    /// A different design starts in its own default colours: the navy picked
    /// for a hoodie says nothing about the tee that replaces it. Putting the
    /// same design back on keeps what was picked.
    static func equip(_ item: WardrobeItem, atLevel level: Int, in context: ModelContext) {
        guard item.isUnlocked(atLevel: level) else { return }
        let config = config(in: context)
        let current = config.equippedID(for: item.slot).flatMap { WardrobeItem.resolve($0) }
        if current?.item.id != item.id {
            config.setColors(ItemColors(), for: item.slot)
        }
        config.setEquippedID(item.id, for: item.slot)
        try? context.save()
    }

    /// Take off whatever is in `slot`.
    static func unequip(_ slot: WardrobeSlot, in context: ModelContext) {
        let config = config(in: context)
        config.setEquippedID(nil, for: slot)
        config.setColors(ItemColors(), for: slot)
        try? context.save()
    }

    /// Recolour what's worn in `slot`: the main colour, or the trim with
    /// `trim: true`. Refuses a colour the level hasn't unlocked on that item.
    static func setColor(_ color: WardrobeColor, trim: Bool = false, for slot: WardrobeSlot, atLevel level: Int, in context: ModelContext) {
        let config = config(in: context)
        guard let stored = config.equippedID(for: slot),
              let (item, legacyColor) = WardrobeItem.resolve(stored),
              level >= item.unlockLevel(of: color)
        else { return }
        var colors = config.colors(for: slot)
        // A 1.2 colour item moves to its design id, keeping its colour.
        if stored != item.id {
            config.setEquippedID(item.id, for: slot)
            if colors.main == nil { colors.main = legacyColor }
        }
        if trim { colors.trim = color.id } else { colors.main = color.id }
        config.setColors(colors, for: slot)
        try? context.save()
    }
}
