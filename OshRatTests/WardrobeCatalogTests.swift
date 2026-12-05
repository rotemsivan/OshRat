import Testing
@testable import OshRat

/// The wardrobe catalogue, its colours and its level-based unlocks. Ids are
/// persisted in `MascotConfig` and double as asset-name stems, so their shape
/// is pinned — and so is the way 1.2's colour items read today.
struct WardrobeCatalogTests {

    @Test func idsAreUnique() {
        let ids = WardrobeItem.catalogue.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    /// Ids name their slot (`item-<slot>-…`), which is also how the art is
    /// filed — a hat filed as a top would draw on the wrong layer.
    @Test func idsNameTheirSlot() {
        for item in WardrobeItem.catalogue {
            #expect(item.id.hasPrefix("item-\(item.slot.rawValue)-"), "\(item.id)")
        }
    }

    /// Every design has generated art, and every piece of art a design.
    @Test func theCatalogueAndTheArtAgree() {
        #expect(Set(WardrobeItem.catalogue.map(\.id)) == Set(WardrobeArt.layers.keys))
        for item in WardrobeItem.catalogue {
            #expect(!item.art.isEmpty, "\(item.id)")
        }
    }

    /// Layers are named `<id>[-<part>]-<channel>-<canvas>`.
    @Test func assetNamesFollowTheID() {
        let tee = WardrobeItem.withID("item-outfit-tee")!
        #expect(tee.assetName("torso", .main, on: .bust) == "item-outfit-tee-torso-main-bust")
        #expect(tee.channels("sleeve-left") == [.main])
        let cap = WardrobeItem.withID("item-hat-cap")!
        #expect(cap.assetName("", .trim, on: .full) == "item-hat-cap-trim-full")
    }

    /// A top with sleeves has one on each arm; vests and the tank top don't.
    @Test func sleevesComeInPairs() {
        for item in WardrobeItem.items(in: .outfit) {
            #expect(item.art["sleeve-left"] == item.art["sleeve-right"], "\(item.id)")
        }
        #expect(WardrobeItem.withID("item-outfit-puffer")!.art["sleeve-left"] == nil)
        #expect(WardrobeItem.withID("item-outfit-hoodie")!.art["sleeve-left"] != nil)
    }

    /// Pants and shoes only exist on the full body.
    @Test func pantsAndShoesAreFullBodyOnly() {
        #expect(WardrobeSlot.pants.isDrawn(on: .full))
        #expect(!WardrobeSlot.pants.isDrawn(on: .bust))
        #expect(!WardrobeSlot.shoes.isDrawn(on: .bust))
        #expect(WardrobeSlot.neck.isDrawn(on: .bust))
    }

    /// A design's default colours exist, and a design that can be recoloured
    /// has one; one drawn in its own colours (the crown) has none.
    @Test func defaultColoursAreInThePalette() {
        for item in WardrobeItem.catalogue {
            if item.hasMain {
                #expect(WardrobePalette.clothing(item.defaultMain) != nil, "\(item.id)")
            } else {
                #expect(item.defaultMain == nil, "\(item.id)")
            }
            if let trim = item.defaultTrim {
                #expect(WardrobePalette.clothing(trim) != nil, "\(item.id)")
            }
        }
    }

    @Test func paletteIDsAreUnique() {
        let ids = WardrobePalette.clothing.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    /// Gold is the rare colourway — except on glasses frames, where metal is
    /// ordinary.
    @Test func goldIsRareExceptOnFrames() {
        let gold = WardrobePalette.clothing("gold")!
        #expect(WardrobeItem.withID("item-hat-cap")!.unlockLevel(of: gold) == 15)
        #expect(WardrobeItem.withID("item-glasses-reading")!.unlockLevel(of: gold) == 3)
        let red = WardrobePalette.clothing("red")!
        #expect(WardrobeItem.withID("item-hat-tophat")!.unlockLevel(of: red) == 16)
    }

    /// Every 1.2 colour item resolves to a design and a palette colour, and
    /// the design unlocks no later than the item did — so an update never
    /// takes anything off a rat.
    @Test func everyLegacyItemStillResolves() {
        for (old, (design, color)) in WardrobeItem.legacy {
            let resolved = WardrobeItem.resolve(old)
            #expect(resolved?.item.id == design, "\(old)")
            #expect(resolved?.legacyColor == color, "\(old)")
            if let color { #expect(WardrobePalette.clothing(color) != nil, "\(old)") }
        }
        #expect(WardrobeItem.legacy.count == 86)
    }

    @Test func legacyItemsKeepTheirLevelAndColour() {
        // (old id, the level it unlocked at in 1.2, its colour)
        let pinned: [(String, Int, String?)] = [
            ("item-hat-cap-red", 2, "red"), ("item-hat-cap-gold", 15, "gold"),
            ("item-glasses-reading-gold", 3, "gold"), ("item-glasses-aviator-silver", 7, "silver"),
            ("item-glasses-wayfarer-tortoise", 9, "brown"), ("item-shoes-sneakers-gold", 22, "gold"),
            ("item-hat-propeller-gold", 20, "gold"), ("item-hat-crown-gold", 23, nil),
            ("item-hat-classic-navy", 25, "navy"),
        ]
        for (old, level, color) in pinned {
            guard let (item, legacyColor) = WardrobeItem.resolve(old) else {
                Issue.record("\(old) didn't resolve"); continue
            }
            #expect(item.isUnlocked(atLevel: level), "\(old)")
            #expect(legacyColor == color, "\(old)")
            if let c = WardrobePalette.clothing(color) {
                #expect(level >= item.unlockLevel(of: c), "\(old) in \(c.id)")
            }
        }
        // Designs that kept their 1.2 id resolve as themselves.
        #expect(WardrobeItem.resolve("item-glasses-party-star")?.item.id == "item-glasses-party-star")
        #expect(WardrobeItem.resolve("item-nonsense") == nil)
    }

    @Test func colourChoicesRoundTrip() {
        let colors: [WardrobeSlot: ItemColors] = [
            .hat: ItemColors(main: "navy", trim: "mustard"),
            .outfit: ItemColors(main: "teal"),
            .shoes: ItemColors(trim: "red"),
        ]
        let raw = ItemColors.format(colors)
        #expect(ItemColors.parse(raw) == colors)
        #expect(ItemColors.format([:]) == nil)
        #expect(ItemColors.parse("junk;hat=;=red;bogus=red").isEmpty)
        #expect(ItemColors.parse(nil).isEmpty)
    }

    @Test func anItemUnlocksAtItsLevelAndStaysUnlocked() {
        let beanie = WardrobeItem.withID("item-hat-beanie")!
        #expect(!beanie.isUnlocked(atLevel: beanie.unlockLevel - 1))
        #expect(beanie.isUnlocked(atLevel: beanie.unlockLevel))
        #expect(beanie.isUnlocked(atLevel: 99))
    }

    /// Level 2 comes with onboarding, so the first hat is a day-one reward.
    @Test func theFirstRewardsAreReachableOnDayOne() {
        #expect(WardrobeItem.catalogue.map(\.unlockLevel).min() == 2)
        #expect(WardrobeItem.items(in: .hat).contains { $0.unlockLevel == 2 })
    }

    @Test func everyUnlockIsWithinTheLevelCap() {
        for item in WardrobeItem.catalogue {
            #expect(item.unlockLevel >= 1 && item.unlockLevel <= XPRules.maxLevel)
        }
        for color in WardrobePalette.clothing {
            #expect(color.unlockLevel <= XPRules.maxLevel)
        }
    }

    /// Rarity follows the level: bronze through 6, silver 7–14, gold from 15.
    @Test func tiersFollowTheLevel() {
        #expect(WardrobeItem.withID("item-hat-cap")!.tier == .bronze)
        #expect(WardrobeItem.withID("item-hat-beret")!.tier == .silver)
        #expect(WardrobeItem.withID("item-hat-crown")!.tier == .gold)
    }

    @Test func levelUpsAnnounceExactlyWhatTheyUnlock() {
        #expect(Set(WardrobeItem.unlocked(exactlyAt: 23).map(\.id)) == ["item-hat-crown"])
        #expect(WardrobeItem.unlocked(exactlyAt: 20).isEmpty)
    }

    /// Every slot the wardrobe has a tab for has something in it.
    @Test func everyTabHasItems() {
        for slot in WardrobeSlot.tabOrder {
            #expect(!WardrobeItem.items(in: slot).isEmpty, "\(slot)")
        }
        #expect(Set(WardrobeSlot.tabOrder) == Set(WardrobeSlot.allCases))
    }
}
