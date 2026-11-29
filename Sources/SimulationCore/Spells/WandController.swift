/// Controls wand state: cooldown tick-down, mana management, cast starting,
/// slot-order cast sequence state machine with castDelay/recharge, and modifier chaining.
public struct WandController: Equatable, Sendable {
    public var wand: Wand
    public var manaPool: ManaPool
    public var castState: CastState = .idle
    public var nextSlotIndex: Int = 0                    // next slot to fire in current sequence
    public var modifierQueue: [ProjectileBlueprint] = []  // pending modifiers to apply to next non-modifier spell
    /// Per-wand deterministic RNG for modifier spread (multicast, divide_by).
    /// Seeded from run seed + wand index; never touches Simulation.randomState.
    public var rng: SplitMix64

    /// True when no cast sequence is active (idle or between sequences).
    public var isIdle: Bool {
        if case .idle = castState { return true }
        return false
    }

    /// Result of tryStartCast().
    public enum CastStartResult: Equatable {
        case started
        case noActiveSpell
        case onCooldown(ticksRemaining: Int)
        case insufficientMana(required: UInt8, available: UInt8)
    }

    /// Cast state machine: idle → casting → recharging → idle.
    public enum CastState: Equatable, Sendable {
        case idle
        case casting(spellIndex: Int, delayRemaining: Int)   // mid-sequence, waiting castDelay before next slot
        case recharging(remaining: Int)                      // after last occupied slot, before next sequence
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

    /// Attempts to start casting. Only validates + starts sequence if idle.
    /// Does NOT deduct mana or spawn projectiles. Returns reason if cannot start.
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
        let cost = spell.blueprint.manaCost
        if !manaPool.canAfford(cost) {
            return .insufficientMana(required: cost, available: manaPool.current)
        }

        // Start sequence
        castState = .casting(spellIndex: slotIndex, delayRemaining: 0)  // 0 = fire immediately on next tick
        nextSlotIndex = slotIndex + 1
        return .started
    }

    /// Cancels an in-progress cast sequence. Refunds manaReserved from any fired slots in the current sequence.
    public mutating func cancelCast() {
        // Refund manaReserved from all slots with reserved mana
        for i in 0..<wand.capacity {
            if var spell = wand.slots[i], spell.manaReserved > 0 {
                manaPool.refund(spell.manaReserved)
                spell.manaReserved = 0
                wand.slots[i] = spell
            }
        }
        castState = .idle
        nextSlotIndex = 0
        modifierQueue.removeAll()
    }

    /// Ends the current cast sequence normally (entering recharge).
    /// Clears manaReserved (mana was legitimately spent) and modifierQueue.
    private mutating func endSequence() {
        // Clear manaReserved for all slots — sequence committed, no refund on cancel
        for i in 0..<wand.capacity {
            if var spell = wand.slots[i], spell.manaReserved > 0 {
                spell.manaReserved = 0
                wand.slots[i] = spell
            }
        }
        modifierQueue.removeAll()
        castState = .recharging(remaining: wand.rechargeTimeTicks)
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

    /// Main per-tick update. Returns all projectiles to spawn this tick (origin/target supplied by host).
    /// Handles cast state machine: fires spells, applies castDelay/recharge, consumes modifiers.
    public mutating func tick() -> [PendingCast] {
        tickCooldowns()
        tickMana()

        var pending: [PendingCast] = []

        switch castState {
        case .idle:
            break

        case .casting(var spellIndex, var delayRemaining):
            if delayRemaining > 0 {
                delayRemaining -= 1
                castState = .casting(spellIndex: spellIndex, delayRemaining: delayRemaining)
                break
            }

            // Fire the spell at spellIndex
            guard spellIndex < wand.capacity, var spell = wand.slots[spellIndex] else {
                // Slot became empty; go to recharge
                endSequence()
                break
            }

            // Skip if on cooldown
            if spell.cooldownRemaining > 0 {
                advanceToNextSlot(after: spellIndex)
                break
            }

            // Check mana at fire time
            let cost = spell.blueprint.manaCost
            if !manaPool.canAfford(cost) {
                // Insufficient mana: abort sequence → recharge
                endSequence()
                break
            }

            // Deduct mana, set cooldown, reserve mana
            _ = manaPool.spend(cost)
            spell.cooldownRemaining = spell.blueprint.cooldownTicks
            spell.manaReserved = cost

            // Check if this spell is a modifier
            if spell.blueprint.flags.contains(.isModifier) {
                // Queue modifier, do not spawn projectile
                modifierQueue.append(spell.blueprint)
                spell.modifierApplied = false  // not a target spell
                wand.slots[spellIndex] = spell
                advanceToNextSlot(after: spellIndex)
                break
            }

            // Apply queued modifiers to this spell (in order)
            var blueprintsToSpawn: [ProjectileBlueprint] = [spell.blueprint]
            let modifiersApplied = !modifierQueue.isEmpty
            for modifier in modifierQueue {
                blueprintsToSpawn = applyModifier(modifier, to: blueprintsToSpawn)
            }
            modifierQueue.removeAll()
            spell.modifierApplied = modifiersApplied
            wand.slots[spellIndex] = spell

            // Queue all resulting blueprints for spawn
            // Note: If a copy-multiplying modifier (e.g., double_cast) is queued AFTER multicast,
            // blueprintsToSpawn may exceed pendingAimOffsets; indices >= pendingAimOffsets.count
            // get a zero offset. Future chaining (divide_by) will address this properly.
            for (index, bp) in blueprintsToSpawn.enumerated() {
                let offset = pendingAimOffsets.indices.contains(index) ? pendingAimOffsets[index] : CellPosition(x: 0, y: 0)
                pending.append(PendingCast(blueprint: bp, slotIndex: spellIndex, aimOffset: offset))
            }
            pendingAimOffsets.removeAll()

            // Advance to next slot
            advanceToNextSlot(after: spellIndex)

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

    /// Pending aimOffsets produced by a multicast modifier, consumed by tick()
    /// when wrapping blueprints into PendingCast entries.
    public var pendingAimOffsets: [CellPosition] = []

    /// Applies a single modifier to a list of blueprints, returning the modified list.
    /// Effects:
    ///   - double_cast: duplicates each blueprint (regression-tested).
    ///   - speed_up: doubles speed, reduces maxRange by 2 (min 1).
    ///   - heavy_shot: adds +10 damageBonus, reduces speed to 3/4, adds +8 recoil.
    ///   - damage_plus: adds +5 damageBonus.
    ///   - multicast: returns N copies (N=3) with deterministic symmetric aim offsets;
    ///     consumes rng.next() for jitter; stores aimOffsets in pendingAimOffsets.
    ///   - unknown modifiers: passed through unchanged.
    private mutating func applyModifier(_ modifier: ProjectileBlueprint, to blueprints: [ProjectileBlueprint]) -> [ProjectileBlueprint] {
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

        case "speed_up":
            return blueprints.map { bp in
                var copy = bp
                // speed is UInt16; use Int math to avoid overflow, then clamp.
                copy.speed = ProjectileSpeed(min(Int(UInt16.max), Int(bp.speed) * 2))
                copy.maxRange = max(1, bp.maxRange - 2)
                return copy
            }

        case "heavy_shot":
            return blueprints.map { bp in
                var copy = bp
                copy.damageBonus += 10
                copy.speed = ProjectileSpeed(max(1, Int(bp.speed) * 3 / 4))
                copy.recoil += 8
                return copy
            }

        case "damage_plus":
            return blueprints.map { bp in
                var copy = bp
                copy.damageBonus += 5
                return copy
            }

        default:
            return blueprints
        }
    }

    // Test helper: exposes applyModifier for unit tests without making it public API.
    mutating func applyModifierForTest(_ modifier: ProjectileBlueprint, to blueprints: [ProjectileBlueprint]) -> [ProjectileBlueprint] {
        applyModifier(modifier, to: blueprints)
    }

    // Existing slot management (capacity-driven)
    public mutating func setSpell(_ spell: Spell, at index: Int) {
        guard index >= 0 && index < wand.capacity else { return }
        wand.slots[index] = spell
    }

    public mutating func clearSlot(_ index: Int) {
        guard index >= 0 && index < wand.capacity else { return }
        wand.slots[index] = nil
    }

    public mutating func cycleActiveSlot(_ direction: Int) {
        wand.cycleActiveSlot(direction)
    }
}