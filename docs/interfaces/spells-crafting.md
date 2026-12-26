# Spell/Wand Crafting System

## Overview

The spell/wand crafting system allows players to combine materials in a 3×3 crafting grid to craft spells, which are assigned to wand slots and cast as ray-cast projectiles that deposit material footprints via the existing `SimulationCommand` pipeline. Crafting is reached in a Cave Run or a streamed run, under the rule in [Crafting Gating](#crafting-gating).

## Core Types (SimulationCore)

### `CraftingSlot`
A single slot in the 3×3 crafting grid.
```swift
public struct CraftingSlot: Equatable, Sendable {
    public let material: Material
    public let count: UInt8
    public var isEmpty: Bool { material == .empty }
    public static let empty = CraftingSlot(material: .empty, count: 0)
    public init(material: Material, count: UInt8)
}
```

### `Recipe`
A craftable spell recipe with a 3×3 ingredient shape.
```swift
public struct Recipe: Equatable, Sendable {
    public let id: String
    public let pattern: [Material?]   // 9 elements, row-major; nil = empty cell
    public let output: ProjectileBlueprint
    public let consumesInput: Bool = true
    public init(id: String, pattern: [Material?], output: ProjectileBlueprint)
}
```
- Pattern length must be exactly 9 (precondition).
- The non-`nil` cells are the shape. It matches translated (never rotated or mirrored) to any offset that keeps it inside the 3×3, each shape cell holding its material and every other cell of the grid empty.

### `ProjectileBlueprint`
Defines a spell projectile's behavior and footprint.
```swift
public struct ProjectileBlueprint: Equatable, Sendable {
    public let id: String                    // stable key, matches recipe id
    public let name: String                  // display name
    public let primaryMaterial: Material     // material placed along the wand ray
    public let secondaryMaterial: Material?  // optional trailing material (e.g. steam after fire)
    public var maxRange: Int?                // flight distance in cells before expiry; nil (default) = no range
    public let budgetPerTick: Int            // cells placed per simulation tick (1…8)
    public let cooldownTicks: UInt16         // ticks before spell can be cast again (0 = no cooldown)
    public let manaCost: UInt8               // 0…255 mana points (0 = free)
    public let flags: Flags                  // behavior modifiers
    public let footprint: SpellFootprint     // deterministic impact footprint
    public let explosionRadius: Int          // blast radius in cells (0 = no explosion), max 16
    public let explosionPower: Int           // blast power vs hardness (0 = none), max 500
    public var payloadTrigger: PayloadTrigger?   // when this projectile releases its payload; nil = none
    public var payloadBlueprintId: String?       // registry id of the payload spell, attached by the wand at fire
    public var payloadModifiers: [StatModifier]  // stat modifiers of the hop-1 payload, attached with it
    public var nestedPayloads: [PayloadLink]     // links after hop 1: the trigger each payload flies with and its payload

    public static let maxPayloadDepth: UInt8 = 2 // most payload hops a chain releases

    public init(id: String,
                name: String,
                primaryMaterial: Material,
                secondaryMaterial: Material? = nil,
                maxRange: Int? = nil,
                budgetPerTick: Int = 3,
                cooldownTicks: UInt16 = 0,
                manaCost: UInt8 = 0,
                flags: Flags = [],
                footprint: SpellFootprint,
                gravityFactor: GravityFactor = 0,
                speed: ProjectileSpeed = 0,
                explosionRadius: Int = 0,
                explosionPower: Int = 0,
                payloadTrigger: PayloadTrigger? = nil,
                payloadBlueprintId: String? = nil,
                payloadModifiers: [StatModifier] = [],
                nestedPayloads: [PayloadLink] = [])
}

// Modifiers that only change stats; raw values are their recipe ids.
public enum StatModifier: String, CaseIterable, Equatable, Sendable {
    case damagePlus = "damage_plus"   // +5 damageBonus
    case heavyShot = "heavy_shot"     // +10 damageBonus, speed * 3 / 4 (min 1), +8 recoil
    case speedUp = "speed_up"         // speed * 2 (clamped to UInt16.max), a set maxRange - 2 (min 1)

    public func apply(to blueprint: ProjectileBlueprint) -> ProjectileBlueprint
}

public enum PayloadTrigger: Equatable, Sendable {
    case onImpact              // release at the impact cell; a bounce counts as an impact
    case afterTicks(UInt16)    // release at the carrier's cell once its age reaches the given ticks
    case onDeath               // release where the carrier ends: impact, lifetime expiry, or range expiry
}

public struct PayloadLink: Equatable, Sendable {
    public let trigger: PayloadTrigger   // the trigger a payload flies with
    public let blueprintId: String       // registry id of the spell that payload releases
    public let modifiers: [StatModifier] // stat modifiers of the released spell, applied in order

    public init(trigger: PayloadTrigger, blueprintId: String, modifiers: [StatModifier] = [])
}

public struct Flags: OptionSet, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let piercing      = Flags(rawValue: 1 << 0)  // passes through non-solid
    public static let explosive     = Flags(rawValue: 1 << 1)  // triggers explosion on impact
    public static let leavesTrail   = Flags(rawValue: 1 << 2)  // places secondaryMaterial along path
    public static let homing        = Flags(rawValue: 1 << 3)  // future: adjusts ray toward nearest target
    public static let digging       = Flags(rawValue: 1 << 4)  // removes soft materials along path, stops at rock
}
```

### `SpellFootprint` / `SpellFootprintCell`
Static shape of a spell's material deposition pattern (max 37 cells).
```swift
public struct SpellFootprint: Equatable, Sendable {
    public let id: String                    // stable key, e.g. "firebolt_impact"
    public let cells: [SpellFootprintCell]   // relative offsets + materials from impact center
    public let maxCells: Int                 // ≤ SpellFootprint.maxFootprintCells (37)

    public init(id: String, cells: [SpellFootprintCell])

    /// Single source of truth for max footprint cells across the system.
    public static let maxFootprintCells: Int = 37

    /// Returns absolute cells for a given impact position.
    /// Rejects any cell overlapping the character body (consistent with `CaveRun.paint` rejection).
    public func resolve(impact: CellPosition, characterBody: Set<CellPosition>?) -> [ResolvedFootprintCell]
}

public struct SpellFootprintCell: Equatable, Sendable {
    public let offset: CellPosition     // relative to impact cell (0,0) = impact center
    public let material: Material
    public let isPrimary: Bool          // true = primaryMaterial, false = secondary/trail

    public init(offset: CellPosition, material: Material, isPrimary: Bool = true)
}

public struct ResolvedFootprintCell: Equatable, Sendable {
    public let cell: CellPosition
    public let material: Material
    public let isPrimary: Bool
}
```
- Footprint cells with `isPrimary = true` are skipped if they overlap the character body (consistent with `CaveRun.paint` rejection).
- Max 37 cells enforced by `SpellFootprint.maxFootprintCells`.

### `Spell`
Runtime instance of a crafted spell, bound to a wand slot.
```swift
public struct Spell: Equatable, Sendable {
    public let blueprint: ProjectileBlueprint
    public var cooldownRemaining: UInt16   // ticks until ready

    public init(blueprint: ProjectileBlueprint)
}
```

### `Wand`
Container for up to 4 spell slots with per-slot cooldown/mana tracking.
```swift
public struct Wand: Equatable, Sendable {
    public var slots: [Spell?] = Array(repeating: nil, count: 4)
    public var activeSlotIndex: Int = 0
    public init()
}
```

### `CraftingGrid`
3×3 grid of `CraftingSlot` with recipe matching and crafting.
```swift
public struct CraftingGrid: Equatable, Sendable {
    public var slots: [CraftingSlot] = Array(repeating: .empty, count: 9)
    public init()
    public func slot(at index: Int) -> CraftingSlot?
    public mutating func setSlot(_ index: Int, material: Material, count: UInt8) -> Bool
    public mutating func clearSlot(_ index: Int)
    public mutating func tryCraft(registry: RecipeRegistry) -> (Recipe, ProjectileBlueprint)?
}
```

### `RecipeRegistry`
Immutable registry of all recipes.
```swift
public struct RecipeRegistry: Sendable {
    public let recipes: [Recipe]
    public init(recipes: [Recipe])
    public static let standard: RecipeRegistry
    public func match(_ grid: CraftingGrid) -> Recipe?
    public func placement(in grid: CraftingGrid) -> RecipePlacement?
}

public struct RecipePlacement: Equatable, Sendable {
    public let recipe: Recipe
    public let cells: [Int]   // grid indices the shape occupies, ascending
}
```
- `RecipeRegistry.standard` contains 22 recipes (see table below). Their shapes allow 65 placements, and no grid matches two recipes.
- `tryCraft` consumes the cells of the matched placement.

### `ManaPool`
Mana resource for spell casting (0…255, regenerates 1/tick).
```swift
public struct ManaPool: Equatable, Sendable {
    public private(set) var current: UInt8
    public let maximum: UInt8 = 255
    public let regenerationPerTick: UInt8 = 1
    public init(startingMana: UInt8 = 100)
    @discardableResult public mutating func spend(_ amount: UInt8) -> Bool
    public mutating func refund(_ amount: UInt8)
    public mutating func regenerate()
    public func canAfford(_ amount: UInt8) -> Bool
}
```

### `WandController`
Manages wand casting: cooldowns, mana, cast initiation, per-tick updates.
```swift
public struct WandController: Equatable, Sendable {
    public var wand: Wand
    public var manaPool: ManaPool
    public var perkValues: WandPerkValues   // defaults to .none

    public init(wand: Wand = Wand(), manaPool: ManaPool = ManaPool())
    public init(wand: Wand, manaPool: ManaPool, seed: UInt64, wandIndex: Int)
    public mutating func setSpell(_ spell: Spell, at index: Int)
    public mutating func clearSlot(_ index: Int)
    public mutating func cycleActiveSlot(_ direction: Int)
    public mutating func tryStartCast() -> CastStartResult
    public mutating func cancelCast()
    public mutating func tick() -> [PendingCast]
    public mutating func tickCooldowns()
    public mutating func tickMana()
}
```

The seeded four-argument init derives the controller's own random stream from the run seed and the wand index (`seed &+ UInt64(wandIndex) &* 0x9e3779b97f4a7c15`), so it never draws from `Simulation.randomState`; the two-argument init seeds that stream with 0. Both sync the mana pool's maximum and regeneration to the wand's `manaMax` and `manaRegenPerTick`.

`perkValues` (`WandPerkValues`: `spellEfficiency`, `quickHands`) is what the run's perks change about casting. It is not part of `WandRuntimeState`. The controller's owner sets it from `CaveRun.wandPerkValues` whenever the run changes: the host's worker assigns it each time it installs a run (every run start, load, level change, sanctuary exit, perk take and sanctuary purchase), and the sandbox scenario runner assigns it once.

`WandPerkValues.init(activePerks:)` derives the values from a perk set: `spellEfficiency` is true exactly when the set holds `PerkType.spellEfficiency`, `quickHands` exactly when it holds `PerkType.quickHands`. `CaveRun.wandPerkValues` is that init applied to `activePerks`; the HUD applies it to `DisplayListState.activePerks`, so the displayed costs and the recharge in the inventory, the wand edit panel (`RC:`) and the wand assembly table include the perk reduction. HUD and panel readouts show the composed wand values and do not reflect the wand's [part flags](#wand-part-flags): `manaFree` still shows costs and `noSpread` still shows the spread (no play path produces a flagged wand). `manaCost(_:)` maps a cost `c` to `c - c / 4` with `spellEfficiency` (10 -> 8, 1 -> 1) and leaves it unchanged without; `rechargeTicks(_:)` maps `t > 0` to `t - t / 4` with `quickHands` and leaves `0` and every other value unchanged.
- `spellEfficiency`: each spell's mana cost, payload spells included, is a quarter less, rounded up. This reduced cost is what the controller checks, spends and reports (`insufficientMana(required:)`, `CastEvent.manaCost`). A wand with the `manaFree` flag checks, spends and reports 0 instead.
- `quickHands`: the recharge that ends a cast sequence takes a quarter fewer ticks, rounded up. Cast delay and per-slot cooldowns are unchanged.

### `CastStartResult`
Result of attempting to start a cast.
```swift
public enum CastStartResult: Equatable, Sendable {
    case started
    case noActiveSpell
    case onCooldown(remaining: Int)
    case insufficientMana(required: UInt8, available: UInt8)
}
```

## Host Types (GamePresentation)

### `CraftingPanelComponent` (InGameComponents.swift, CraftingLayout.swift)
Draws the 3×3 crafting grid and its controls in the Metal HUD (`GameUI.standard`, see [hud.md](hud.md)). A tap or click on a slot places the selected material there, or clears an occupied slot; `GameModel.handleActionTag` applies the crafting tags.

### `WandEditPanelComponent` (InGameComponents.swift, WandEditLayout.swift)
Draws the wand edit grid. The picked source slot is outlined; picking a second slot or dragging onto it moves the spell. `[`/`]` cycle wand slots.

### `SpellCasting` (SpellCasting.swift)
Manages in-flight spell casts, advances them each tick via `WandCastProgress`, resolves footprints into `SimulationCommand`s. Enforces caps:
- `maxSpellCommandsPerTick = 148` (in `SimulationCore`, spell commands sorted before paint commands)

## Constants & Caps

| Constant | Value | Enforcement |
|----------|-------|-------------|
| `maxSpellCommandsPerTick` | 148 | `SimulationCore.Simulation` (spell commands sorted before paint) |
| `maxFootprintCells` | 37 | `SpellFootprint.maxFootprintCells` |
| `wandSlotCount` | 4 | `Wand.slots` capacity |
| `craftingGridSize` | 9 | `CraftingGrid.slots` count |

## Recipe Registry (Standard — 22 Recipes)

| ID | Name | Shape (row-major, nil=empty) | Primary | Secondary | Range | Budget | Cooldown | Mana | Flags |
|----|------|-----------------------------------|---------|-----------|-------|--------|----------|------|-------|
| firebolt | Firebolt | [fire, fire, fire, nil, magicLiquid, nil, nil, nil, nil] | fire | — | — | 3 | 30 | 10 | — |
| waterjet | Water Jet | [water, water, water, nil, gold, nil, nil, nil, nil] | water | — | — | 4 | 20 | 8 | piercing |
| lava_lob | Lava Lob | [lava, nil, nil, nil, pitch, nil, nil, nil, gunpowder] | lava | fire | — | 2 | 60 | 20 | leavesTrail |
| acid_spray | Acid Spray | [acid, acid, nil, acid, slime, nil, nil, nil, nil] | acid | — | — | 3 | 40 | 12 | piercing |
| blood_boil | Blood Boil | [blood, blood, blood, nil, oil, nil, nil, nil, nil] | blood | fire | — | 3 | 45 | 15 | leavesTrail |
| ice_shard | Ice Shard | [ice, ice, ice, nil, water, nil, nil, nil, nil] | ice | — | — | 3 | 25 | 10 | piercing |
| bomb | Bomb | [gunpowder, gunpowder, gunpowder, nil, fire, nil, nil, nil, pitch] | empty | — | — | 1 | 90 | 30 | explosive |
| gunpowder_blast | Gunpowder Blast | [gunpowder, gunpowder, gunpowder, nil, fire, nil, nil, nil, nil] | empty | — | — | 2 | 80 | 25 | explosive |
| golden_touch | Golden Touch | [gold, gold, gold, nil, magicLiquid, nil, nil, nil, nil] | gold | — | — | 2 | 50 | 18 | — |
| steam_cloud | Steam Cloud | [steam, steam, nil, steam, water, nil, nil, nil, nil] | steam | water | — | 4 | 30 | 8 | leavesTrail |
| magic_missile | Magic Missile | [magicLiquid, magicLiquid, magicLiquid, nil, gold, nil, nil, nil, nil] | magicLiquid | — | — | 3 | 40 | 22 | homing |
| dig_bolt | Digging Bolt | [sand, sand, sand, nil, ice, nil, nil, nil, gunpowder] | empty | — | — | 2 | 60 | 20 | digging |

Modifier spells (no footprint, no mana cost, no cooldown):

| ID | Shape (row-major, nil=empty) |
|----|------------------------------|
| double_cast | [magicLiquid, magicLiquid, nil, nil, magicLiquid, nil, nil, nil, nil] |
| speed_up | [magicLiquid, nil, magicLiquid, nil, magicLiquid, nil, nil, nil, nil] |
| heavy_shot | [nil, magicLiquid, magicLiquid, nil, magicLiquid, nil, nil, nil, nil] |
| damage_plus | [magicLiquid, nil, nil, nil, magicLiquid, nil, nil, nil, nil] |
| multicast | [magicLiquid, magicLiquid, magicLiquid, nil, nil, nil, nil, nil, nil] |
| divide_by | [magicLiquid, nil, nil, nil, magicLiquid, nil, nil, nil, magicLiquid] |
| trigger | [magicLiquid, nil, nil, gunpowder, nil, nil, nil, nil, nil] |
| timer | [magicLiquid, nil, nil, sand, nil, nil, nil, nil, nil] |
| death ("Death Trigger") | [magicLiquid, nil, nil, blood, nil, nil, nil, nil, nil] |
| draw_many ("Draw Many") | [magicLiquid, nil, nil, magicLiquid, magicLiquid, nil, nil, nil, nil] |

- Every shape cell consumes 1 count per craft.
- `draw_many` is an L-shape of magicLiquid on grid cells {0, 3, 4}, costs 0 mana and sets no cooldown. Its effect: the next 2 occupied wand slots resolve in the same tick (see [Draw many](#draw-many)).

### Payload modifiers

`trigger`, `timer` and `death` turn the next spell on the wand into a payload that the modified projectile (the carrier) releases later in flight. Like every modifier they apply to the next non-modifier spell that fires.

| Modifier | `PayloadTrigger` | The payload is released |
|----------|------------------|--------------------------|
| trigger | `.onImpact` | on impact; a bounce counts as an impact |
| timer | `.afterTicks(60)` | when the carrier's age reaches 60 ticks, only if it is still alive then |
| death | `.onDeath` | on any end of life: impact, lifetime expiry, or range expiry |

The timer delay is a fixed 60 ticks. When several payload modifiers precede one carrier, the last one applied wins.

**Choosing the payload.** When the carrier fires, `WandController.tick()` scans the slots after the carrier's slot in ascending order, with no wrap past the last slot, and builds up to `ProjectileBlueprint.maxPayloadDepth` (2) hops. Each hop takes the first non-modifier slot after the previous one. A payload modifier in the gap before a payload is that payload's own trigger, and the last one in a gap wins; the carrier's own trigger is the one applied from the sequence's modifier queue. Every `StatModifier` (`damage_plus`, `heavy_shot`, `speed_up`) in the gap applies to that payload, in slot order. `multicast`, `double_cast`, `divide_by` and `draw_many` in a gap are inert: no copies, cost, cooldown or RNG draw, and nothing is queued. A modifier slot on cooldown is ignored and the hop continues, so a cooling payload modifier sets no trigger. A payload with no ready payload modifier in the gap before the next payload flies plain and ends the chain.

**Cost of a hop.** A hop attaches only when its payload slot is ready and the mana covers the gap's applied payload and stat modifiers plus the payload. Their mana and cooldown are then spent once, in slot order, at the carrier's fire (0 mana with the `manaFree` flag); a gap payload modifier is paid even when nothing follows its payload. The sequence continues after the chain's last slot. The first hop is the carrier's `payloadBlueprintId` with `payloadModifiers`; later hops are its `nestedPayloads`, each link pairing the trigger a payload flies with, the spell it releases and that spell's modifiers. Every carrier copy of a `multicast`, `double_cast` or `divide_by` cast carries the chain, so each copy releases its own; `CastEvent.manaCost` stays the carrier's cost. A payload slot that is on cooldown or missing, or a hop the mana does not cover, truncates the chain before it: that hop and its gap spend nothing, and the hops already attached keep their spend with no rollback. When the first hop truncates, the carrier fires as a plain spell and the slots after it are reached under the normal rules: a slot on cooldown is skipped without firing and the sequence continues after it, and an unaffordable slot ends the sequence into recharge. A payload modifier with no payload after it is dropped.

**Release.**
- A carrier releases at most once. The payload spawns at the carrier's cell at release and flies along the carrier's velocity direction at its own speed, with the carrier's owner. It is the registry blueprint with its gap's stat modifiers applied in slot order; the carrier's modifiers do not carry over, and the recoil `heavy_shot` adds has no effect on a payload. The released payload takes the carrier's first `nestedPayloads` link as its own trigger and payload, and the rest as its own links. It spawns with `ProjectileEntity.payloadDepth` one lower than the carrier's: a carrier spawned through `spawnProjectile` starts at depth 2, and a projectile at depth 0 never releases. A release that cannot spawn ends the chain.
- Releases collect during `Simulation.advanceProjectiles` and spawn after the projectile loop, in carrier order. The payload starts at age 0 and first moves on the next tick, so a payload released into a blocking cell usually impacts on its first advance.
- Nothing spawns when the carrier's velocity is zero (for example at the apex of a gravity arc), when the release cell is outside the world (an impact or expiry at the world edge), or when the payload id is unknown. A release that cannot spawn still counts as the carrier's one release.
- A creature hit is not an impact: `CaveRun` reads `lastProjectilePaths` only to apply creature damage, and the carrier keeps flying, so only terrain impact, the world edge, a bounce, or expiry trigger a release.
- The payload spawns through `Simulation.spawnProjectile`, which emits the normal spell-cast audio event for the payload spell.
- The payload spell draws no RNG; the wand's spread draw is taken once per fired non-modifier spell, so a carrier with a payload draws once. No spread draw is taken at spread 0 or with the `noSpread` flag.
- `payloadTrigger`, `payloadBlueprintId`, `payloadModifiers`, `nestedPayloads`, `ProjectileEntity.payloadDepth` and the carrier's release state (`ProjectileEntity.payloadFired`, the last bounce cell) are session-only: they are neither saved nor part of `ProjectileSnapshot`.

### Draw many

`draw_many` makes the sequence resolve a window of the next 2 occupied slots in one tick. `WandController` implements it (`fireSlot` resolves a single slot, `resolveDrawMany` the window). Multi-slot multicast, which consumes several slots per cast, is a separate follow-up (`spell-multicast-consume-slots`).

**Window.** The window is the next 2 occupied slots after the `draw_many` slot, in ascending order with no wrap; empty slots do not count. The whole window resolves inside one tick: no `castDelay` separates the drawn slots. Afterwards the sequence advances past the highest consumed slot, which is the window's last slot or a payload slot beyond it, and slots beyond the window fire as ordinary steps one `castDelay` later. Without any occupied slot after it, `draw_many` ends the sequence into recharge.

**Per-slot rules.** Each window slot is resolved as it would be in an ordinary step, with these cases:
- A slot on cooldown is skipped without firing but still counts toward the window.
- A spell whose mana cost is unaffordable aborts the sequence: casts of earlier window slots stay fired, queued modifiers are dropped, and the wand enters its recharge. When the window's first spell is unaffordable, the sequence ends with no cast from the window.
- A modifier queued before the `draw_many` slot or inside the window applies to the next spell that fires. A modifier that trails the window stays queued for the next step.
- A nested `draw_many` inside the window is inert, with no cast and no cost, but counts toward the window.
- A window slot at or before the payload index of an earlier carrier in the window is not resolved again but counts; a stat modifier there applies to the payload. A payload slot beyond the window is consumed by its carrier, and the sequence continues after it. A payload chain reaching past the window is consumed by its carrier the same way, and the sequence continues after the chain's last slot.

**Cost and RNG.** `draw_many` spends no mana and sets no cooldown, and draws no RNG. Each window spell, payload and applied gap modifier pays its `perkValues`-adjusted cost, as in an ordinary step (0 with the `manaFree` flag). Fired spells draw in slot order: a spell's modifier draws (one per copy) first, then its spread draw, which is not taken at spread 0 or with `noSpread`. A window never chains (`chainCast`); `alwaysCast` follows each spell the window fires ([part flags](#wand-part-flags)).

**State.** The window is atomic within one tick, so `WandRuntimeState` and the save format carry no draw-many state.

## Crafting Delivery

`GameModel.tryCraft()` matches the grid and sends the crafted `Spell` with the worker command `.tryCraft(spell:request:)`. The spell goes into the wand's `Wand.slotIndexForNewSpell`: the first empty slot, else the selected slot (a sanctuary purchase uses the same rule). In a Cave Run, `CaveRun.wands[0]` owns the slots: `CaveRun.placeSpellInActiveWand(_:at:)` takes the spell first and the worker copies that one slot into its `WandController`, whose other slots keep their live cooldowns; level changes, the sanctuary and saves read the run. A streamed run has no `CaveRun`, so its controller takes the spell directly. The worker answers whether it delivered; ingredients leave the grid only then. It refuses when no run is loaded or [gating](#crafting-gating) fails. The grid takes no edits while a craft is waiting for its answer. Crafting and wand editing exclude each other: no craft starts during a wand edit, and no wand edit starts while a craft is waiting, since committing an edit replaces the wand's slots.

## Save Codec Impact

- `SaveCodec.rulesVersion` **7** (incremented for digging/explosive spells)
- `SimulationSnapshot.digestVersion` **8** (incremented for digging/explosive spells)
- **Not saved** (intentionally excluded):
  - In-flight spell casts (`SpellCasting.liveCasts`)
  - `CraftingGrid` contents
  - `WandController` cast sequence beyond the active wand's mana and cooldowns
  - `Wand.flags`: neither the run save nor the streamed run save holds it, so a restored wand has no flags (the run save's [wand parts block](save-format.md#wand-parts-block) keeps each installed part's flags, and restore does not rebuild `Wand.flags` from them)
- Wand loadouts are saved with the run (`CaveRun.wands`, each wand's slots and selected slot), so a crafted spell, a committed wand edit and the selected slot survive save and load. Beside them, only the active wand's mana and per-slot cooldowns are saved from its `WandController`.
- Perks are saved by their index in `PerkType.allCases`: new cases go at the end.

## Mode Availability

| Mode | Crafting |
|------|----------|
| Cave Run | In a sanctuary, or during play with `craftAnywhere` |
| Streamed run | With `craftAnywhere` |
| Sandbox playback | Never |

## Spell Cast Resolution (Projectile Model)

1. While cast is held and the wand is idle, the worker calls `WandController.tryStartCast()`, which checks the next occupied slot's cooldown and mana and starts the cast sequence.
2. Each tick `WandController.tick()` returns the `PendingCast`s that fire this tick (modifiers applied, mana spent, cast delay and recharge advanced).
3. The worker spawns each one with `CaveRun.castSpell(blueprint:origin:toward:)` from the character's center toward the aim cell (plus the cast's `aimOffset`). `Simulation.spawnProjectile` gives it the blueprint's `lifetimeTicks` and refuses a blueprint without speed.
4. Each simulation tick the projectile moves `speed` (Q8 cells per tick) along a Bresenham segment, with gravity applied after the move. It impacts on a solid cell, on a non-empty cell unless piercing, or at the world edge. A shot with an owner (player or creature, `ProjectileOwner`) passes through the player's body unless it has `friendlyFire`; a world-owned shot does not.
5. A projectile has no range unless its blueprint sets `maxRange`: it flies until it impacts. Its lifetime is then only a safety cap (`ProjectileBlueprint.unrangedLifetimeTicks`, 65,535 ticks) that ends one which never hits anything, such as a bomb thrown into open void. With a range it expires after that many cells. Lifetime expiry without impact detonates an explosive projectile and removes any other.
6. On impact an explosive projectile enqueues an explosion; any other applies its `footprint` at the impact cell.
6a. A carrier with a payload releases it as described under [Payload modifiers](#payload-modifiers): after the carrier's advance in the same tick, `Simulation.advanceProjectiles` collects the release, and the payload spawns after the projectile loop with the carrier's next link and depth - 1, and moves from the next tick.
7. Releasing cast calls `WandController.cancelCast()`: the remaining slots do not fire, spent mana stays spent, and the wand enters its recharge. A release while recharging or idle changes nothing.

## Cooldown & Mana Rules

- A spell's cooldown and mana cost apply when it fires in `tick()`, not when `tryStartCast()` starts the sequence.
- A wand with the `manaFree` flag pays 0 for every slot, so mana never refuses or aborts its casts; cooldowns, cast delay and recharge are unchanged.
- `WandController.cancelCast()` keeps spent mana and cooldowns and starts the recharge; it never refunds.
- Mana regenerates 1/tick via `WandController.tickMana()` (called from `tick()`).
- Insufficient mana returns `.insufficientMana` without consuming cooldown.
- Mana capped at 255.

## Command Budget & Precedence

- `Simulation.maxSpellCommandsPerTick = 148` (constant in SimulationCore)
- Each tick, commands are sorted: `isSpellCommand = true` first, then `false` (paint)
- Truncated to 148 commands; paint commands dropped first
- This ensures spell footprints always apply even under heavy paint load
- **Tick 1 is exempt**: world initialization (e.g. `CaveRun` spawning a 256×128 grid) legitimately enqueues far more than 148 commands; the budget applies from tick 2 (first gameplay tick) onward

## Digging Spell Behavior

Digging projectiles (`dig_bolt`) use `advanceDigging()` instead of standard `advance()`:

1. Advances along a Bresenham line from origin to target each tick.
2. Removes soft materials (`.sand`, `.ice`, `.slime`, `.gunpowder`) from cells along the path — they become `.empty`.
3. Passes through `.empty`, `.water`, `.fire`, `.lava`, `.steam`, `.oil`, `.blood`, `.acid`, `.pitch`, `.magicLiquid`, `.gold` unchanged.
4. Stops at `.solid` (rock) — rock is unchanged, projectile is removed, no footprint is applied.
5. Stops at world edge — projectile is removed, no footprint is applied.
6. Leaves no footprint at impact — digging only removes cells, never places material.
7. Expires silently when lifetimeTicks reaches 0 without impact — no footprint, no explosion.

Explosive projectiles (`bomb`, `gunpowder_blast`):

1. Detonates on impact — enqueues `ExplosionInput` to `pendingExplosions` at impact cell; a hit on an indestructible cell spreads the blast from the cell in front of it ([Explosions](materials-reactions.md#explosions)).
2. Detonates on fuse expiry — when `lifetimeTicks == 0` without prior impact, enqueues `ExplosionInput` at current position.
3. Explosions drain `pendingExplosions` within the same tick, chained bounded by `maxChainDepth = 8` — gunpowder cells trigger chain explosions.
4. Gunpowder cells destroyed by explosion trigger further explosions (chaining).
5. `ExplosionInput` carries `radius` and `power` from the blueprint: 4 and 140 for both `bomb` and `gunpowder_blast`.

## Crafting Gating

### `CraftingGating`

Pure rules shared by the UI and the worker.

```swift
public enum CraftingGating {
    /// A playing run that is in a sanctuary or holds `.craftAnywhere`.
    public static func isAllowed(outcome: CaveRun.Outcome?,
                                 sanctuaryState: SanctuaryState,
                                 perks: some Sequence<PerkType>) -> Bool

    /// True iff `sanctuaryState` is `.inSanctuary(...)`; gates wand editing.
    public static func isAllowedInSanctuary(_ sanctuaryState: SanctuaryState) -> Bool
}
```

The `craftAnywhere` perk has no other effect and is never offered by a sanctuary. The launch argument `--craft-anywhere` grants it to every run of that launch.

## Testing Coverage

- `CraftingTests` — Grid operations, recipe matching at every placement, crafting
- `SpellFootprintTests` — Footprint bounds, primary cell logic, max cells
- `WandControllerTests` — Cooldown, mana, cast start/cancel, slot cycling, multi-slot independence
- `ManaPoolTests` — Spend, refund, regenerate, caps, equality, Sendable
- `CommandBudgetTests` — Spell command precedence over paint, budget cap (real pipeline)
- `DeterministicReplayTests` — Seeded reproducibility with spell commands
- `PayloadModifierTests` — trigger/timer/death recipes and modifier application, next-spell payload attachment and slot consumption, mana and cooldown spent once, fallbacks (nothing follows, cooldown, unaffordable), multicast copies, last modifier wins, release cell and tick per trigger (impact, age 60, range expiry, death, bounce once, digging carrier), no spawn for unknown id, zero velocity and world edge, owner inheritance, replay determinism
- `NestedPayloadTests` — two-hop chain, depth cap in wand and sim, truncation fallbacks, gap trigger kinds and last-wins, a gap stat modifier applied to its payload, bounce and copies release each level once, draw_many window, replay and RNG. The showcase scenario `nested-payload-chain` (`SandboxCatalog`) plays a two-hop chain.
- `PayloadStatModifierTests` — each `StatModifier` on a released payload beside an unchanged carrier, the modifier rules, second-hop and stacked modifiers in slot order, copies and a bouncing carrier, gap modifiers charged once (`manaFree`, spell efficiency), unattached hops spending nothing, cooling gap modifiers, inert copy modifiers and draw_many, chains inside a draw_many window and via `chainCast`. The showcase scenario `payload-speed-up` (`SandboxCatalog`) throws a payload farther than the same wand without `speed_up`.
- `DrawManyModifierTests` — window of the next 2 occupied slots in the first tick, each slot spawned once, slots beyond the window after one castDelay, empty slots not counted, lone and trailing draw_many as no-ops, modifiers before, inside and trailing the window, cooldown slot skipped but counted, unaffordable drawn and first spell, abort dropping queued modifiers, payload carriers inside and beyond the window, nested draw_many, cancel, RNG draw order, replay determinism, unchanged sequences without draw_many, runtime-state round trip, a second draw_many opening its own window, spell efficiency scaling window, payload and abort costs, quick hands recharge after the window. The showcase scenario `draw-many-volley` (`SandboxCatalog`) plays a draw_many volley.
- `WandPartFlagTests`: flags on the composed wand, through assembly and a level transition, and dropped by both save codecs; per flag, its casting rule beside an unflagged control; every `chainCast` branch; all flags together; same seed and parts replay identically.
- `ModifierChainingReplayTests` — parent-level combined chain: damage_plus and a trigger carrier with a two-hop payload chain at the maxPayloadDepth cap, without and with draw_many, replayed through Simulation; the carrier holds the damage bonus and the whole chain, each hop releases one level lower, no third hop spawns, the draw_many window fires the carrier in the draw_many tick; the same seeds give equal casts, projectile payload state, projectiles, digest and snapshot on every one of 200 ticks; another wand seed diverges; a two-hop chain with a stat modifier in each gap replays the same way and draws the RNG of the wand without them
- `DiggingSpellsTests` — Digging bolt path/removal, bomb fuse+impact detonation, gunpowder chain, digestVersion 8
- `ProjectileEntityTests` — digestVersion assertion updated to 8
- `SaveFormatValidationTests` — rulesVersion 7 / digestVersion 8 rejection tests

## Starting Wand Generation

Cave Run generates the active starting wand (`wands[0]`) from the run seed via `WandFactory.startingWand(seed:)`. This is a pure function of the seed — it creates its own `SplitMix64` RNG instance with domain-separated seed `seed ^ 0x5741_4E44` (ASCII "WAND") and never touches the simulation or world-gen RNG streams.

### Spell Pool

| Spell ID | Name | Mana Cost | Flags |
|----------|------|-----------|-------|
| `firebolt` | Firebolt | 10 | — |
| `waterjet` | Water Jet | 8 | piercing |
| `ice_shard` | Ice Shard | 10 | piercing |
| `steam_cloud` | Steam Cloud | 8 | leavesTrail |
| `acid_spray` | Acid Spray | 12 | piercing |

Excluded from starting pool: explosive (`bomb`, `gunpowder_blast`), digging (`dig_bolt`), homing (`magic_missile`), and all modifier spells.

### Generation Ranges

| Stat | Range | Notes |
|------|-------|-------|
| Spell count | 1–3 | Drawn without replacement from pool |
| Capacity | 3–6 | At least spellCount, max 8 |
| Cast delay | 2–8 ticks | |
| Recharge time | 10–30 ticks | |
| Mana max | cheapest spell cost + 10 … 120 | Guarantees at least one slotted spell is affordable |
| Mana regen | 1–2 per tick | |
| Spread | 0–2 degrees | Aim cone of fired spells, one RNG draw each when above 0 |

### Determinism Guarantees

- Same seed → bit-identical wand (spell IDs in slot order, all stats).
- Different seeds → different wands (across 64 seeds, not all identical).
- Wand preconditions always satisfied: `slots.count == capacity`, `capacity` in 1…8, `activeSlotIndex` in bounds.
- `manaMax ≥ manaCost` of at least one slotted spell.

### Save/Restore Compatibility

`CaveRun.restore(from:)` rebuilds wands from `RunSaveState.wands` — the factory is **only** used at `init`. Pre-change saves keep their original fixed wands. No `rulesVersion` bump.

## Wand Parts

`WandPart` (`partType` core/grip/emitter, `tier` 0...2, `statDeltas: WandStatDeltas`, `flags: WandPartFlags`, `partId`) plus `WandPart.SaveState` (raw mirror; `WandPart(saveState:)` clamps tier, keeps deltas verbatim). `WandComposer.composeWand(parts:baseSeed:) -> Wand` is a pure function in an enum (the one-type-per-file gate forbids a free function). Creature deaths drop parts as `LootDrop.wandPart` pickups ([Cave Run death outputs](cave-world-and-cave-run.md#creature-death-outputs)). A collected part is appended to `CaveRun.carriedParts`, at most `CaveRun.maxCarriedParts` = 24; run saves keep that list ([wand parts block](save-format.md#wand-parts-block)) and `sessionDigest` does not fold it. In a sanctuary the player assembles a new active wand from one carried core, grip and emitter ([wand assembly panel](hud.md#wand-assembly-panel)): `WandAssembly.plan` is the one pure planner for the preview and for the commit, `CaveRun.assembleWand(coreId:gripId:emitterId:)`. The assembled wand is composed with the sanctuary run's seed, replaces `wands[0]` with its spells kept, and consumes the three parts; spells that would not fit its capacity refuse the assembly. The wand records the three as `Wand.installedParts` (`InstalledWandParts`: core, grip, emitter). The record is part identity, not a way to derive the wand's stats, since leaving the sanctuary changes the run seed the composition used; spell edits, perks and level transitions keep it, a wand bought in a shop holds none, run saves keep it and `sessionDigest` folds it ([session digest](snapshots-digest.md#cave-run-session-digest-creatures-and-debris)). Part pickups on the ground round-trip in run saves ([save format](save-format.md)), where `WandPartFlags.allKnown` is the mask of accepted flag bits. The composed wand's `Wand.flags` is the union of its parts' [flags](#wand-part-flags).

Tier-0 deltas (negative castDelay, recharge, spread are improvements; unlisted deltas are 0):

| Part | Deltas |
|------|--------|
| core | capacity +2, manaMax +30 |
| grip | castDelay -3, recharge -10 |
| emitter | spread -2, manaRegen +1 |

Tier 1 scales each delta by 3/2, tier 2 by 2, rounded half away from zero (integer math only): core (capacity, manaMax) 2,30 / 3,45 / 4,60; grip (castDelay, recharge) -3,-10 / -5,-15 / -6,-20; emitter (spread, manaRegen) -2,1 / -3,2 / -4,2.

Variance: per part, `SplitMix64(seed: baseSeed ^ fnv1a64(partId))`, never the simulation RNG. Six draws in the order capacity, castDelay, recharge, manaMax, manaRegen, spread (drawn even for a zero delta), each `Int(next() % 201) - 100` permille, delta scaled by `1000 + permille` over 1000, rounded half away from zero. Identical `partId`s produce identical variance; parts with different ids are seeded independently (their rolls may still coincide).

Compose: start from `WandPartStats.baseStats` (capacity 1, castDelay 20, recharge 60, manaMax 30, manaRegen 1, spread 10), add each part's varied deltas (order independent), then clamp capacity 1...8, manaMax 1...255, manaRegen 0...255, spread 0...45, castDelay and recharge `>= 0` (no upper bound). Slots are `nil` x capacity, `activeSlotIndex` 0. Zero parts return `baseStats`.

### Wand part flags

Flags belong to the wand value, so they travel with it through assembly, slot edits and level changes. They change no composed stat and draw no RNG. `WandController` reads them while casting; a wand without them casts by the rules above. Saves do not hold them ([Save Codec Impact](#save-codec-impact)).

| Flag | Casting rule |
|------|--------------|
| `alwaysCast` | Each fired non-modifier spell is followed by one unmodified registry `firebolt` from the same slot, with no aim offset, mana, cooldown, RNG draw or `CastEvent`. One per fired slot, not per multicast copy. It follows ordinary steps, `draw_many` window slots, chained spells and a slotted `firebolt`, but no modifier, `draw_many`, skipped or aborted slot, or payload slot consumed by a carrier. |
| `manaFree` | Every slot, modifiers and payloads included, costs 0, and `CastEvent.manaCost` is 0. Mana never refuses or aborts a cast. Cooldowns, cast delay and recharge are unchanged. |
| `noSpread` | The wand casts as with spread 0: no spread draw, no spread offset, a zero `CastEvent.direction`. `multicast` and `divide_by` offsets and their jitter draws stay. `wand.spreadDegrees` keeps the composed value. |
| `chainCast` | An ordinary step that fired a spell also fires, in the same tick, the next spell after it, then one cast delay follows. There is no second hop, and a `draw_many` window does not chain. |

**Chain target.** The target is the first non-modifier spell after the last slot the step consumed, payload slots included, in ascending order with no wrap. Without one the sequence advances as without the flag. The slots up to and including the target resolve in order by the ordinary rules, so modifiers between the two spells apply to the target (`[A, double_cast, B]` fires A, then B twice), and a trigger carrier as the target consumes its payload.
- A `draw_many` before the target is consumed without opening its window.
- A target on cooldown is consumed without firing; queued modifiers stay for the next spell.
- An unaffordable slot ends the sequence in that tick, even though mana would regenerate during the cast delay. Earlier casts stay fired.

**Step order.**
1. Cooldown check, then the `draw_many` check.
2. Mana check and spend (0 with `manaFree`); the cooldown starts.
3. A modifier is queued and the slot ends here; a spell takes the queued modifiers (jitter draws).
4. Payload chain.
5. Spread draw (skipped with `noSpread`).
6. The spell spawns.
7. `alwaysCast` firebolt.
8. `CastEvent`.
9. In an ordinary step only, the `chainCast` hop, repeating steps 1-8 for each slot up to the target.
10. The cast index advances and one cast delay follows.

With all four flags, `[A, B]` fires A, firebolt, B, firebolt in one tick.
