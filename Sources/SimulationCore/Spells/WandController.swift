import Foundation

/// Controls wand state: cooldown tick-down, mana management, cast starting,
/// slot-order cast sequence state machine with castDelay/recharge, and modifier chaining.
public struct WandController: Equatable, Sendable {
    public var wand: Wand
    public var manaPool: ManaPool
    /// Per-wand deterministic RNG for modifier spread (multicast, divide_by) and cast spread.
    /// Seeded from run seed + wand index; never touches Simulation.randomState.
    public var rng: SplitMix64

    /// Perk effects on mana cost and recharge. Not part of `WandRuntimeState`:
    /// the owner sets it after building or restoring a controller.
    public var perkValues: WandPerkValues = .none

    /// Per-tick cast events for consumers (recoil, HUD). Drained each tick like pendingAimOffsets.
    /// Core-internal only: not part of the snapshot digest; consumed by recoil in a later goal.
    public var castEvents: [CastEvent] = []

    /// Next slot to fire in current sequence.
    public var nextSlotIndex: Int = 0

    /// Pending modifiers to apply to next non-modifier spell.
    public var modifierQueue: [ProjectileBlueprint] = []

    /// Cast state machine: idle → casting → recharging → idle.
    public var castState: CastState = .idle

    /// True when no cast sequence is active (idle or between sequences).
    public var isIdle: Bool {
        if case .idle = castState { return true }
        return false
    }

    /// Cast state machine: idle → casting → recharging → idle.
    public enum CastState: Equatable, Sendable {
        case idle
        case casting(spellIndex: Int, delayRemaining: Int)   // mid-sequence, waiting castDelay before next slot
        case recharging(remaining: Int)                      // after last occupied slot, before next sequence
    }

    // MARK: - WandRuntimeState (v4 save/restore)

    /// Captures the full mutable runtime state of a wand controller for serialization.
    /// Includes mana, cooldowns, cast state machine, RNG, modifier queue, and pending aim offsets.
    public struct WandRuntimeState: Equatable, Sendable {
        public let manaCurrent: UInt8
        public let cooldowns: [UInt16]              // per-slot cooldownRemaining, parallel to wand.slots
        public let castState: CastState
        public let nextSlotIndex: Int
        public let rngState: UInt64                 // SplitMix64.state
        public let modifierQueue: [String]          // blueprint IDs
        public let pendingAimOffsets: [CellPosition]

        public init(
            manaCurrent: UInt8,
            cooldowns: [UInt16],
            castState: CastState,
            nextSlotIndex: Int,
            rngState: UInt64,
            modifierQueue: [String],
            pendingAimOffsets: [CellPosition]
        ) {
            self.manaCurrent = manaCurrent
            self.cooldowns = cooldowns
            self.castState = castState
            self.nextSlotIndex = nextSlotIndex
            self.rngState = rngState
            self.modifierQueue = modifierQueue
            self.pendingAimOffsets = pendingAimOffsets
        }
    }

    /// Returns a snapshot of the current runtime state for serialization.
    public func saveRuntimeState() -> WandRuntimeState {
        // Capture per-slot cooldowns in wand slot order
        let cooldowns = wand.slots.map { $0?.cooldownRemaining ?? 0 }
        // Capture modifier queue as blueprint IDs
        let modifierQueue = modifierQueue.map { $0.id }
        return WandRuntimeState(
            manaCurrent: manaPool.current,
            cooldowns: cooldowns,
            castState: castState,
            nextSlotIndex: nextSlotIndex,
            rngState: rng.stateValue,
            modifierQueue: modifierQueue,
            pendingAimOffsets: pendingAimOffsets
        )
    }

    /// Restores runtime state from a snapshot. Does not modify the wand loadout.
    public mutating func restoreRuntimeState(_ state: WandRuntimeState) {
        manaPool.setCurrent(state.manaCurrent)
        // Restore per-slot cooldowns
        for (index, cooldown) in state.cooldowns.enumerated() where index < wand.capacity {
            if var spell = wand.slots[index] {
                spell.cooldownRemaining = cooldown
                wand.slots[index] = spell
            }
        }
        castState = state.castState
        nextSlotIndex = state.nextSlotIndex
        rng = SplitMix64(restoreState: state.rngState)
        // Restore modifier queue by blueprint ID via the recipe catalog.
        modifierQueue = state.modifierQueue.compactMap { RecipeRegistry.blueprintById[$0] }
        pendingAimOffsets = state.pendingAimOffsets
    }

    /// A projectile pending spawn: blueprint + source slot index.
    public struct PendingCast: Equatable, Sendable {
        public let blueprint: ProjectileBlueprint
        public let slotIndex: Int
        /// Deterministic aim offset applied by the host before spawnProjectile.
        /// Multicast uses this to fan copies symmetrically around the aim.
        public let aimOffset: CellPosition

        public init(blueprint: ProjectileBlueprint, slotIndex: Int, aimOffset: CellPosition = CellPosition(x: 0, y: 0)) {
            self.blueprint = blueprint
            self.slotIndex = slotIndex
            self.aimOffset = aimOffset
        }
    }

    /// Default init for backward compatibility with existing code/tests.
    /// startCaveRun reassigns wandController from run.activeWand.
    public init(wand: Wand = Wand(), manaPool: ManaPool = ManaPool()) {
        self.wand = wand
        self.manaPool = manaPool
        self.rng = SplitMix64(seed: 0)
        // Sync mana pool to wand stats at construction
        self.manaPool.maximum = wand.manaMax
        self.manaPool.regenerationPerTick = wand.manaRegenPerTick
    }

    /// Seeded init: per-wand RNG derived from run seed + wand index.
    /// Never touches Simulation.randomState so replay determinism is preserved.
    public init(wand: Wand, manaPool: ManaPool, seed: UInt64, wandIndex: Int) {
        self.wand = wand
        self.manaPool = manaPool
        // Combine run seed and wand index into a distinct per-wand stream.
        let combined = seed &+ UInt64(wandIndex) &* 0x9e3779b97f4a7c15
        self.rng = SplitMix64(seed: combined)
        // Sync mana pool to wand stats at construction
        self.manaPool.maximum = wand.manaMax
        self.manaPool.regenerationPerTick = wand.manaRegenPerTick
    }

    /// The wand a new streamed run starts with: the seed's starting wand
    /// (`WandFactory.startingWand(seed:)`) with a full mana pool, as wand 0.
    public static func streamedRunStart(seed: UInt64) -> WandController {
        let wand = WandFactory.startingWand(seed: seed)
        return WandController(
            wand: wand,
            manaPool: ManaPool(
                maximum: wand.manaMax,
                regenerationPerTick: wand.manaRegenPerTick,
                startingMana: wand.manaMax
            ),
            seed: seed,
            wandIndex: 0
        )
    }

    /// Attempts to start casting. Only validates + starts sequence if idle.
    /// Does NOT deduct mana or spawn projectiles. Returns reason if cannot start.
    ///
    /// Cooldown/recharge between sequences is enforced by the existing state machine:
    /// - `.casting`/` .recharging` states block via the `guard castState == .idle` check
    /// - per-slot `cooldownRemaining` blocks individual slots (checked at fire time in `tick`)
    /// - `castDelayTicks` delays between slots (set in `advanceToNextSlot`)
    /// - `rechargeTimeTicks` after last slot (set in `endSequence`)
    public mutating func tryStartCast() -> CastStartResult {
        guard castState == .idle else {
            // Return actual remaining ticks from current state
            switch castState {
            case .idle:
                return .onCooldown(ticksRemaining: 0)  // unreachable
            case .casting(_, let delay):
                return .onCooldown(ticksRemaining: delay)
            case .recharging(let remaining):
                return .onCooldown(ticksRemaining: remaining)
            }
        }

        // Find first non-empty slot from nextSlotIndex (wrap)
        let cap = wand.capacity
        var slotIndex = nextSlotIndex
        var found = false
        for _ in 0..<cap {
            if wand.slots[slotIndex] != nil {
                found = true
                break
            }
            slotIndex = (slotIndex + 1) % cap
        }
        guard found else { return .noActiveSpell }

        let spell = wand.slots[slotIndex]!
        // Check cooldown on the found spell
        if spell.cooldownRemaining > 0 {
            return .onCooldown(ticksRemaining: Int(spell.cooldownRemaining))
        }
        // Check mana availability (do NOT deduct yet; deducted at fire time in tick)
        let cost = castingCost(spell.blueprint.manaCost)
        if !manaPool.canAfford(cost) {
            return .insufficientMana(required: cost, available: manaPool.current)
        }

        // Start sequence
        castState = .casting(spellIndex: slotIndex, delayRemaining: 0)  // 0 = fire immediately on next tick
        nextSlotIndex = slotIndex + 1
        return .started
    }

    /// Sets a spell in wand slot `slot`, replacing any existing entry.
    /// Clears cooldown and modifier state on the replaced slot.
    public mutating func setSpell(_ spell: Spell, at slot: Int) {
        guard slot >= 0, slot < wand.capacity else { return }
        var entry = spell
        entry.cooldownRemaining = 0
        entry.modifierApplied = false
        wand.slots[slot] = entry
    }

    /// Clears the spell at wand slot `slot` (sets it to nil).
    public mutating func clearSlot(_ slot: Int) {
        guard slot >= 0, slot < wand.capacity else { return }
        wand.slots[slot] = nil
    }

    /// Stops a cast sequence when cast is released. The remaining slots do
    /// not fire, but the sequence ends like one that ran out of slots: mana
    /// already spent stays spent and the wand enters its recharge. Releasing
    /// while recharging or idle changes nothing, so a release never skips the
    /// recharge.
    public mutating func cancelCast() {
        guard case .casting = castState else { return }
        endSequence()
    }

    /// Cycles the active wand slot by `delta` (±1 wraps around capacity).
    public mutating func cycleActiveSlot(_ delta: Int) {
        guard wand.capacity > 0 else { return }
        wand.activeSlotIndex = (wand.activeSlotIndex + delta + wand.capacity) % wand.capacity
    }

    /// Drains and returns accumulated cast events for this tick.
    public mutating func drainCastEvents() -> [CastEvent] {
        defer { castEvents.removeAll(keepingCapacity: true) }
        return castEvents
    }

    /// Ends the current cast sequence (entering recharge) and drops queued
    /// modifiers that found no spell to modify.
    private mutating func endSequence() {
        modifierQueue.removeAll()
        castState = .recharging(remaining: perkValues.rechargeTicks(wand.rechargeTimeTicks))
    }

    /// Advances cooldowns by one tick.
    public mutating func tickCooldowns() {
        for i in 0..<wand.capacity {
            if var spell = wand.slots[i], spell.cooldownRemaining > 0 {
                spell.cooldownRemaining -= 1
                wand.slots[i] = spell
            }
        }
    }

    /// Regenerates mana using wand-specific rate and cap.
    public mutating func tickMana() {
        manaPool.regenerate(amount: wand.manaRegenPerTick, cap: wand.manaMax)
    }

    /// Blueprint id of the draw_many modifier: when the sequence reaches it,
    /// the same step also resolves the next `drawManyWindowSize` occupied slots.
    private static let drawManyId = "draw_many"
    private static let drawManyWindowSize = 2

    /// What resolving one slot did; the caller advances the cast state from it.
    private enum SlotOutcome: Equatable {
        case skipped                        // slot on cooldown: consumed, nothing spent
        case drawMany                       // draw_many slot: nothing spent, no cast
        case queuedModifier                 // modifier queued for the next spell
        case fired(lastConsumed: Int)       // spell fired; last slot consumed (payload or itself)
        case aborted                        // unaffordable or empty slot: sequence ends
    }

    /// The mana a cast of base cost `cost` spends: nothing with `manaFree`,
    /// else the perk-adjusted cost.
    private func castingCost(_ cost: UInt8) -> UInt8 {
        wand.flags.contains(.manaFree) ? 0 : perkValues.manaCost(cost)
    }

    /// The spread cone casting uses: none with `noSpread`.
    private var castingSpreadDegrees: Int {
        wand.flags.contains(.noSpread) ? 0 : wand.spreadDegrees
    }

    /// The spell `alwaysCast` adds after every fired spell.
    private static let alwaysCastBlueprint = RecipeRegistry.blueprintById["firebolt"]!

    /// Main per-tick update. Returns all projectiles to spawn this tick (origin/target supplied by host).
    /// Handles cast state machine: fires spells, applies castDelay/recharge, consumes modifiers.
    /// A carrier with a payload trigger (trigger/timer/death) takes the next
    /// non-modifier slots as its payload chain, up to
    /// `ProjectileBlueprint.maxPayloadDepth` hops (`resolvePayloadChain`): those
    /// slots' mana and cooldown, and those of the trigger and stat modifiers
    /// applied from their gaps, are spent at the carrier's fire, every carrier
    /// copy carries the whole chain, and the sequence continues after the last
    /// slot of the chain. A chain reaching beyond a draw_many window is consumed
    /// by its carrier and the sequence continues after it.
    /// `CastEvent.manaCost` stays the carrier's cost.
    ///
    /// A draw_many slot (cost 0, no cooldown, never queued, no cast event) also
    /// resolves the next two occupied slots in this same tick with no castDelay
    /// between them; slots beyond that window fire later as ordinary steps.
    /// `[draw_many, X, Y]` returns `.started` from `tryStartCast` and then ends
    /// the sequence with no cast if X is unaffordable, like a modifier-first
    /// sequence does.
    ///
    /// The wand's flags change casting:
    ///   - `manaFree`: every slot, modifiers and payloads included, costs 0.
    ///   - `noSpread`: the wand casts as with spread 0; multicast and divide_by
    ///     offsets stay.
    ///   - `alwaysCast`: each fired non-modifier spell is followed by one
    ///     unmodified `firebolt` with no mana, cooldown, draw or cast event.
    ///     Payload slots consumed by a carrier add none.
    ///   - `chainCast`: an ordinary step that fired also fires, in the same tick,
    ///     the next non-modifier spell (`resolveChainCast`). A draw_many window
    ///     does not chain.
    ///
    /// **RNG contract** (determinism): each wand owns exactly one `SplitMix64`.
    ///   - Spread: 1 draw per fired non-modifier spell (consumed before spawning),
    ///     none when the wand's spread is 0 or it has `noSpread`.
    ///   - Multicast: exactly 1 draw per copy (3 draws total for N=3).
    ///   - Divide By: exactly 1 draw per copy (3 draws total for N=3).
    ///   - Total per cast with multicast/divide_by: the spread draw, if any,
    ///     + 3×(modifier applications).
    ///   - Payload spells attached by trigger/timer/death draw nothing, as do
    ///     `alwaysCast` firebolts.
    ///   - draw_many draws nothing; the spells fired in its window draw in
    ///     ascending slot order, each its modifier draws then its spread draw.
    ///   - A `chainCast` hop draws as ordinary steps do, after the first spell.
    /// No other code path consumes from this stream.
    public mutating func tick() -> [PendingCast] {
        tickCooldowns()
        tickMana()

        var pending: [PendingCast] = []

        switch castState {
        case .idle:
            break

        case .casting(let spellIndex, var delayRemaining):
            if delayRemaining > 0 {
                delayRemaining -= 1
                castState = .casting(spellIndex: spellIndex, delayRemaining: delayRemaining)
                break
            }

            // Fire the spell at spellIndex
            guard spellIndex < wand.capacity, wand.slots[spellIndex] != nil else {
                // Slot became empty; go to recharge
                endSequence()
                break
            }

            switch fireSlot(at: spellIndex, into: &pending) {
            case .aborted:
                endSequence()
            case .skipped, .queuedModifier:
                advanceToNextSlot(after: spellIndex)
            case .fired(let lastConsumed):
                // Past a consumed payload slot
                resolveChainCast(after: lastConsumed, into: &pending)
            case .drawMany:
                resolveDrawMany(at: spellIndex, into: &pending)
            }

        case .recharging(var remaining):
            if remaining > 1 {
                remaining -= 1
                castState = .recharging(remaining: remaining)
            } else {
                // remaining == 1: this is the last recharge tick
                castState = .idle
                nextSlotIndex = 0
            }
        }

        return pending
    }

    /// Resolves one occupied slot of the sequence: the single-slot rules shared
    /// by an ordinary step and every slot of a draw_many window. Never advances
    /// the cast state; the caller does that from the outcome.
    private mutating func fireSlot(at slotIndex: Int, into pending: inout [PendingCast]) -> SlotOutcome {
        guard slotIndex < wand.capacity, var spell = wand.slots[slotIndex] else {
            return .aborted
        }

        // Skip if on cooldown
        if spell.cooldownRemaining > 0 {
            return .skipped
        }

        // draw_many is inert here: it costs nothing and sets no cooldown. The
        // caller decides what a draw_many slot means (window at top level,
        // counted but inert inside a window).
        if spell.blueprint.id == Self.drawManyId {
            return .drawMany
        }

        // Check mana at fire time
        let cost = castingCost(spell.blueprint.manaCost)
        if !manaPool.canAfford(cost) {
            // Insufficient mana: the caller aborts the sequence → recharge
            return .aborted
        }

        // Deduct mana and set cooldown
        _ = manaPool.spend(cost)
        spell.cooldownRemaining = spell.blueprint.cooldownTicks

        // Check if this spell is a modifier
        if spell.blueprint.flags.contains(.isModifier) {
            // Queue modifier, do not spawn projectile
            modifierQueue.append(spell.blueprint)
            spell.modifierApplied = false  // not a target spell
            wand.slots[slotIndex] = spell
            return .queuedModifier
        }

        // Apply queued modifiers to this spell (in order)
        var blueprintsToSpawn: [ProjectileBlueprint] = [spell.blueprint]
        let modifiersApplied = !modifierQueue.isEmpty
        for modifier in modifierQueue {
            blueprintsToSpawn = applyModifier(modifier, to: blueprintsToSpawn)
        }
        modifierQueue.removeAll()
        spell.modifierApplied = modifiersApplied
        wand.slots[slotIndex] = spell

        // Payload: a trigger/timer/death modifier attaches the following spell
        // slots as the carrier's payload chain (`resolvePayloadChain`). Those
        // slots are consumed now (mana, cooldown) and skipped by the sequence;
        // every copy carries the whole chain. Without an available payload the
        // carrier fires plain.
        var payloadIndex: Int?
        if blueprintsToSpawn.contains(where: { $0.payloadTrigger != nil }) {
            if let chain = resolvePayloadChain(after: slotIndex) {
                blueprintsToSpawn = blueprintsToSpawn.map { blueprint in
                    var copy = blueprint
                    copy.payloadBlueprintId = chain.blueprintId
                    copy.payloadModifiers = chain.modifiers
                    copy.nestedPayloads = chain.nested
                    return copy
                }
                payloadIndex = chain.lastSlot
            } else {
                blueprintsToSpawn = blueprintsToSpawn.map { blueprint in
                    var copy = blueprint
                    copy.payloadTrigger = nil
                    return copy
                }
            }
        }

        // Compute spread aim offset using per-wand RNG (one draw per spread spell).
        // Integer-only, aim-relative: one signed Q8 scalar in [-spread/2, +spread/2].
        let spreadDegrees = castingSpreadDegrees
        let spreadScalar: Int8
        if spreadDegrees > 0 {
            let raw = Int64(bitPattern: rng.next())
            let halfCone = spreadDegrees / 2
            let scalar = Int(raw % Int64(2 * halfCone + 1)) - halfCone  // -spread/2 ... +spread/2
            spreadScalar = Int8(clamping: scalar)
        } else {
            spreadScalar = 0
        }

        // Queue all resulting blueprints for spawn.
        // Apply aimOffsets: multicast offsets come from pendingAimOffsets (jittered),
        // spread offset applies only to the first spawn when the casting spread > 0.
        var offsetIndex = 0
        for (index, bp) in blueprintsToSpawn.enumerated() {
            let aimOffset: CellPosition
            if index == 0 && !pendingAimOffsets.isEmpty {
                // Consume multicast offset for first spawn
                aimOffset = pendingAimOffsets[offsetIndex]
                offsetIndex += 1
            } else if index > 0 && offsetIndex < pendingAimOffsets.count {
                // Consume remaining multicast offsets
                aimOffset = pendingAimOffsets[offsetIndex]
                offsetIndex += 1
            } else if spreadDegrees > 0 && index == 0 {
                aimOffset = CellPosition(x: Int(spreadScalar), y: 0)
            } else {
                aimOffset = CellPosition(x: 0, y: 0)
            }
            pending.append(PendingCast(blueprint: bp, slotIndex: slotIndex, aimOffset: aimOffset))
        }
        pendingAimOffsets.removeAll()

        if wand.flags.contains(.alwaysCast) {
            pending.append(PendingCast(blueprint: Self.alwaysCastBlueprint, slotIndex: slotIndex))
        }

        // Record cast event for the fired spell (recoil consumers take first spawn).
        // projectileId=0 is patched by host after spawn; recorded here with projectileId=0.
        castEvents.append(CastEvent(
            wandId: 0,         // patched by caller to actual wand index before emission
            tick: 0,           // patched by caller to actual tick before emission
            origin: CellPosition(x: 0, y: 0),
            direction: CellPosition(x: Int(spreadScalar), y: 0),
            projectileId: 0,
            spellId: spell.blueprint.id,
            manaCost: cost
        ))

        return .fired(lastConsumed: payloadIndex ?? slotIndex)
    }

    /// Resolves a draw_many slot at `drawIndex`: the next `drawManyWindowSize`
    /// occupied slots (ascending, no wrap) fire within this step with no
    /// castDelay between them, then the sequence advances past the highest
    /// slot consumed (window end or a payload slot beyond it). Window slots at
    /// or before an earlier carrier's payload index are skipped but still
    /// count; a nested draw_many is inert but counts; an empty window ends the
    /// sequence.
    private mutating func resolveDrawMany(at drawIndex: Int, into pending: inout [PendingCast]) {
        var window: [Int] = []
        var candidate = drawIndex + 1
        while candidate < wand.capacity, window.count < Self.drawManyWindowSize {
            if wand.slots[candidate] != nil {
                window.append(candidate)
            }
            candidate += 1
        }

        var highestConsumed = drawIndex
        var skipThrough = drawIndex
        for index in window {
            highestConsumed = max(highestConsumed, index)
            if index <= skipThrough { continue }
            switch fireSlot(at: index, into: &pending) {
            case .aborted:
                endSequence()
                return
            case .fired(let lastConsumed):
                skipThrough = max(skipThrough, lastConsumed)
                highestConsumed = max(highestConsumed, lastConsumed)
            case .skipped, .drawMany, .queuedModifier:
                break
            }
        }
        advanceToNextSlot(after: highestConsumed)
    }

    /// Ends an ordinary step that fired and consumed through `fired`. With
    /// `chainCast`, the next non-modifier spell after it (ascending, no wrap)
    /// also fires in this tick, after the modifiers before it: a draw_many
    /// there is consumed without opening a window, a slot on cooldown is
    /// consumed without firing, and an unaffordable one ends the sequence with
    /// the earlier casts standing. There is no second hop.
    private mutating func resolveChainCast(after fired: Int, into pending: inout [PendingCast]) {
        guard wand.flags.contains(.chainCast),
              let target = ((fired + 1)..<wand.capacity).first(where: { index in
                  wand.slots[index].map { !$0.blueprint.flags.contains(.isModifier) } ?? false
              }) else {
            advanceToNextSlot(after: fired)
            return
        }

        var lastConsumed = target
        for index in (fired + 1)...target where wand.slots[index] != nil {
            switch fireSlot(at: index, into: &pending) {
            case .aborted:
                endSequence()
                return
            case .fired(let consumed):
                lastConsumed = consumed
            case .skipped, .drawMany, .queuedModifier:
                break
            }
        }
        advanceToNextSlot(after: lastConsumed)
    }

    /// Helper: advance to next occupied slot after `index` (no wrap) or enter recharge.
    private mutating func advanceToNextSlot(after index: Int) {
        let cap = wand.capacity
        var next = index + 1
        while next < cap {
            if wand.slots[next] != nil {
                castState = .casting(spellIndex: next, delayRemaining: wand.castDelayTicks)
                nextSlotIndex = next + 1
                return
            }
            next += 1
        }
        // No more spells in sequence → recharge
        endSequence()
    }

    /// The trigger a payload modifier sets, or nil for any other spell id.
    private static func payloadTrigger(ofModifier id: String) -> PayloadTrigger? {
        switch id {
        case "trigger": return .onImpact
        case "timer": return .afterTicks(60)
        case "death": return .onDeath
        default: return nil
        }
    }

    /// Builds the payload chain of a carrier fired from slot `carrierIndex`,
    /// up to `ProjectileBlueprint.maxPayloadDepth` hops. Each hop is the first
    /// occupied non-modifier slot after the previous one (ascending, no wrap).
    /// In the gap before a payload, the payload modifier (the last ready one
    /// wins) is that payload's own trigger and every ready `StatModifier`
    /// applies to that payload in slot order; a cooling modifier slot is
    /// ignored, and other modifiers are inert. A hop attaches only when its
    /// payload is ready and the mana covers the gap's applied modifiers plus
    /// the payload; their mana and cooldown are then spent, in slot order. A
    /// hop that does not attach spends nothing and ends the chain (earlier
    /// spends stay), and a payload without a trigger after it ends the chain.
    /// Returns nil when the first hop cannot attach, so the carrier fires
    /// plain; `lastSlot` is the last slot consumed.
    private mutating func resolvePayloadChain(
        after carrierIndex: Int
    ) -> (blueprintId: String, modifiers: [StatModifier], nested: [PayloadLink], lastSlot: Int)? {
        var head: (blueprintId: String, modifiers: [StatModifier])?
        var nested: [PayloadLink] = []
        var lastSlot = carrierIndex
        var carrierTrigger: PayloadTrigger?
        for hop in 1...Int(ProjectileBlueprint.maxPayloadDepth) {
            var gapTrigger: PayloadTrigger?
            var modifiers: [StatModifier] = []
            var charged: [Int] = []
            var found: Int?
            for slot in (lastSlot + 1)..<wand.capacity {
                guard let spell = wand.slots[slot] else { continue }
                guard spell.blueprint.flags.contains(.isModifier) else {
                    found = slot
                    break
                }
                guard spell.cooldownRemaining == 0 else { continue }
                if let trigger = Self.payloadTrigger(ofModifier: spell.blueprint.id) {
                    gapTrigger = trigger
                    charged.append(slot)
                } else if let stat = StatModifier(rawValue: spell.blueprint.id) {
                    modifiers.append(stat)
                    charged.append(slot)
                }
            }
            guard let found, let payload = wand.slots[found], payload.cooldownRemaining == 0 else { break }
            charged.append(found)
            // Summed as Int: the slots of one hop can cost more than a UInt8 holds.
            let cost = charged.reduce(0) { total, slot in
                total + Int(castingCost(wand.slots[slot]?.blueprint.manaCost ?? 0))
            }
            guard cost <= Int(manaPool.current) else { break }
            for slot in charged {
                guard var spell = wand.slots[slot] else { continue }
                _ = manaPool.spend(castingCost(spell.blueprint.manaCost))
                spell.cooldownRemaining = spell.blueprint.cooldownTicks
                spell.modifierApplied = false
                wand.slots[slot] = spell
            }
            if hop == 1 {
                head = (payload.blueprint.id, modifiers)
            } else if let carrierTrigger {
                nested.append(PayloadLink(trigger: carrierTrigger, blueprintId: payload.blueprint.id,
                                          modifiers: modifiers))
            }
            lastSlot = found
            guard let gapTrigger else { break }
            carrierTrigger = gapTrigger
        }
        return head.map {
            (blueprintId: $0.blueprintId, modifiers: $0.modifiers, nested: nested, lastSlot: lastSlot)
        }
    }

    /// Pending aimOffsets produced by a multicast modifier, consumed by tick()
    /// when wrapping blueprints into PendingCast entries.
    public var pendingAimOffsets: [CellPosition] = []

    /// Applies a single modifier to a list of blueprints, returning the modified list.
    /// Effects:
    ///   - damage_plus, heavy_shot, speed_up: `StatModifier.apply(to:)`.
    ///   - double_cast: duplicates each blueprint (regression-tested).
    ///   - multicast: returns N copies (N=3) with deterministic symmetric aim offsets;
    ///     consumes rng.next() for jitter; stores aimOffsets in pendingAimOffsets.
    ///   - divide_by: returns N copies (N=3) with symmetric perpendicular aim offsets
    ///     {-1, 0, +1} on the y-axis relative to aim direction plus deterministic jitter;
    ///     consumes rng.next() for jitter; stores aimOffsets in pendingAimOffsets.
    ///   - trigger / timer / death: set `payloadTrigger` to `.onImpact`,
    ///     `.afterTicks(60)`, or `.onDeath` on every blueprint; the last one
    ///     applied wins. `tick()` attaches the payload chain (`payloadBlueprintId`,
    ///     `payloadModifiers` and `nestedPayloads`) when the carrier fires.
    ///   - unknown modifiers: passed through unchanged.
    private mutating func applyModifier(_ modifier: ProjectileBlueprint, to blueprints: [ProjectileBlueprint]) -> [ProjectileBlueprint] {
        if let stat = StatModifier(rawValue: modifier.id) {
            return blueprints.map(stat.apply(to:))
        }
        switch modifier.id {
        case "double_cast":
            // Duplicate each blueprint — regression-tested behavior.
            return blueprints.flatMap { [$0, $0] }

        case "multicast":
            // N = 3 copies, symmetric around aim: base offsets [-2, 0, 2] on x-axis,
            // plus deterministic jitter from per-wand RNG.
            pendingAimOffsets = (0..<3).map { i in
                let baseOffset = i * 2 - 2  // -2, 0, 2
                let jitter = Int(Int64(bitPattern: rng.next()) % 3) - 1  // -1, 0, or 1
                return CellPosition(x: baseOffset + jitter, y: 0)
            }
            return blueprints.flatMap { Array(repeating: $0, count: 3) }

        case "divide_by":
            // N = 3 copies, symmetric perpendicular around aim: base offsets [-1, 0, 1] on y-axis,
            // plus deterministic jitter from per-wand RNG.
            pendingAimOffsets = (0..<3).map { i in
                let baseOffset = i - 1  // -1, 0, 1
                let jitter = Int(Int64(bitPattern: rng.next()) % 3) - 1  // -1, 0, or 1
                return CellPosition(x: 0, y: baseOffset + jitter)
            }
            return blueprints.flatMap { Array(repeating: $0, count: 3) }

        case "trigger", "timer", "death":
            let trigger = Self.payloadTrigger(ofModifier: modifier.id)
            return blueprints.map { bp in
                var copy = bp
                copy.payloadTrigger = trigger
                return copy
            }

        default:
            return blueprints
        }
    }

    /// Public test-only wrapper around `applyModifier`.
    public mutating func applyModifierForTest(_ modifier: ProjectileBlueprint, to blueprints: [ProjectileBlueprint]) -> [ProjectileBlueprint] {
        applyModifier(modifier, to: blueprints)
    }
}
