import SandboxScenarios
import XCTest

/// The scenarios the app's sandbox screen lists, in order. A change to the
/// catalog that adds, removes or reorders a Cave Run scenario updates this list.
final class SandboxCatalogOrderTests: XCTestCase {
    func testAppPlayableIsTheCaveRunListInOrder() {
        XCTAssertEqual(SandboxCatalog.appPlayable.map(\.id), [
            "lava-meets-water", "firebolt-oil-pool", "creatures-lava-trench", "lava-through-fire",
            "explosion-flash", "explosion-blast-shape", "braked-fall", "creature-palette-lineup",
            "level-transition-showcase", "corpse-burn-loot", "wand-part-salvage", "timer-payload-bomb",
            "light-through-liquids", "explosion-brush-craters", "turretmoth-bolt-hits-player",
            "hazard-damage-ticks", "painted-blast-creature-reach", "player-hazard-statuses",
            "level-exit-band", "water-glint", "perk-glass-cannon-melee-immunity", "emissive-self-light",
            "bomb-crater", "creature-underpass-chase", "explosion-propagation", "player-status-effects",
            "jump-buffer-landing", "liquid-current-carry", "draw-many-volley",
            "wand-part-flags", "nested-payload-chain", "payload-speed-up", "creature-faction-brawl",
            "hexmage-volley", "liquid-impact-splash", "audio-engine-foundation", "boss-facet-regent",
            "creature-species-gallery", "summoner-calls-minions", "player-body-splash",
            "witch-walk-step-jump", "witch-hat-blown-off", "witch-loose-parts", "material-terrain-tiers",
            "witch-death-collapse",
            "wand-light-dark-cave", "generated-shaft-descent", "generated-water-basin-wade",
            "thermal-lava-crust", "thermal-ice-on-lava", "thermal-ice-in-water", "thermal-fire-and-water",
            "thermal-frozen-vault", "thermal-ember-shafts",
        ])
    }
}
