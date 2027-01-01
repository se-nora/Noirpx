/// The limits of a streamed run save. The decoder checks parsed values with
/// them, the encoder checks the live run with them before writing, so a run
/// that encodes always decodes.
enum StreamedRunSaveLimits {
    static func validateStart(_ start: StreamedRun.Start, generator: StreamedWorldGenerator) throws {
        do {
            _ = try StreamedRun.startPosition(start, generator: generator)
        } catch {
            throw StreamedRunSaveError.invalidStart
        }
    }

    static func validateFocusInWorld(_ focus: CellPosition) throws {
        let cells = StreamedWorld.worldCells
        guard (cells.minX...cells.maxX).contains(focus.x), (cells.minY...cells.maxY).contains(focus.y) else {
            throw StreamedRunSaveError.focusOutsideWorld
        }
    }

    /// The focus is the character's clamped camera center, as every step sets it.
    static func validateFocus(_ focus: CellPosition, character: FixtureCharacter) throws {
        guard focus == StreamedRun.focus(forCameraCenter: character.cameraCenter) else {
            throw StreamedRunSaveError.focusMismatch
        }
    }

    /// Every body cell lies within `Simulation.coordinateBounds` (what the
    /// character's collision enforces), every saved field within its live
    /// range, and the unsaved id and perks hold the defaults a restore gives.
    /// The jump buffer and the liquid carry are not saved, so the comparison
    /// clears them: a restore starts them empty and at 0.
    static func validateCharacter(_ character: FixtureCharacter) throws {
        let bounds = Simulation.coordinateBounds
        let position = character.position
        guard bounds.contains(position.x), bounds.contains(position.x + FixtureCharacter.width - 1),
              bounds.contains(position.y), bounds.contains(position.y + FixtureCharacter.height - 1) else {
            throw StreamedRunSaveError.characterOutOfBounds
        }
        let checks: [(Bool, StreamedRunCharacterField)] = [
            ((-12...12).contains(character.verticalVelocity), .verticalVelocity),
            ((-3...3).contains(character.verticalRemainder), .verticalRemainder),
            ((0...12).contains(character.lastLandingImpactVelocity), .landingImpactVelocity),
            ((0...2 * SimulationGrid.coordinateLimit).contains(character.lastLandingFallDistance),
             .landingFallDistance),
            ((0...FixtureCharacter.maxLevitationEnergy).contains(character.levitationEnergy), .levitationEnergy),
            (character.fallStartY.map { !character.grounded && bounds.contains($0) } ?? true, .fallStart),
        ]
        for (valid, field) in checks where !valid {
            throw StreamedRunSaveError.invalidCharacterField(field)
        }
        guard character.id == 1 else { throw StreamedRunSaveError.invalidCharacterField(.id) }
        let restored = FixtureCharacter(position: position, grounded: character.grounded,
                                        verticalVelocity: character.verticalVelocity,
                                        verticalRemainder: character.verticalRemainder,
                                        lastLandingImpactVelocity: character.lastLandingImpactVelocity,
                                        levitationEnergy: character.levitationEnergy,
                                        fallStartY: character.fallStartY,
                                        landedThisTick: character.landedThisTick,
                                        lastLandingFallDistance: character.lastLandingFallDistance)
        var unsaved = character
        unsaved.clearJumpBuffer()
        unsaved.clearLiquidRemainders()
        guard restored == unsaved else { throw StreamedRunSaveError.invalidCharacterField(.perks) }
    }

    /// Vitals a streamed run reaches: health within `0...baseMaxHealth`
    /// (thousandths); both causes among `StreamedRun.damageCauses`; dead
    /// exactly at 0 health; no cause of death while playing; once dead, the
    /// cause of death set and equal to the last damage cause; a last damage
    /// cause exactly when health is below the maximum.
    static func validateVitals(_ vitals: PlayerVitals) throws {
        let maximum = PlayerVitals.baseMaxHealth * 1000
        let health = vitals.healthThousandths
        let causes = StreamedRun.damageCauses
        let died = vitals.outcome == .died
        let checks: [(Bool, StreamedRunVitalsField)] = [
            ((0...maximum).contains(health), .health),
            (vitals.causeOfDeath.map(causes.contains) ?? true, .causeOfDeath),
            (vitals.lastDamageCause.map(causes.contains) ?? true, .lastDamageCause),
            (died == (health == 0), .outcome),
            (died || vitals.causeOfDeath == nil, .causeOfDeath),
            (!died || (vitals.causeOfDeath != nil && vitals.causeOfDeath == vitals.lastDamageCause), .causeOfDeath),
            ((vitals.lastDamageCause == nil) == (health == maximum), .lastDamageCause),
        ]
        for (valid, field) in checks where !valid {
            throw StreamedRunSaveError.invalidVitals(field)
        }
    }

    /// Used sanctuary bits a run sets: one per room, so none at or above the
    /// room count.
    static func validateUsedSanctuaries(_ bits: UInt8) throws {
        let roomCount = StreamedWorldGenerator.bandCount - 1
        guard Int(bits) >> roomCount == 0 else {
            throw StreamedRunSaveError.invalidVitals(.usedSanctuaries)
        }
    }

    /// A wand's shape: capacity within `1...SaveCodec.maximumSpellSlots`, one
    /// slot per unit of capacity and the active slot among them. Checked
    /// before a `Wand` is built, whose initializer traps on anything else.
    static func validateWandShape(capacity: Int, activeSlotIndex: Int, slotCount: Int) throws {
        guard (1...SaveCodec.maximumSpellSlots).contains(capacity) else {
            throw StreamedRunSaveError.invalidWand(.capacity)
        }
        guard slotCount == capacity else { throw StreamedRunSaveError.invalidWand(.slotCount) }
        guard (0..<capacity).contains(activeSlotIndex) else { throw StreamedRunSaveError.invalidWand(.activeSlot) }
    }

    /// Cast delay, recharge time and spread fit the format's non-negative i32.
    static func validateWandStats(castDelayTicks: Int, rechargeTimeTicks: Int, spreadDegrees: Int) throws {
        let range = 0...Int(Int32.max)
        guard range.contains(castDelayTicks), range.contains(rechargeTimeTicks), range.contains(spreadDegrees) else {
            throw StreamedRunSaveError.invalidWand(.stats)
        }
    }

    /// Every filled slot names a `RecipeRegistry` blueprint, and its
    /// remaining cooldown is at most the blueprint's, as casting sets it.
    static func validateWandSlots(_ slots: [SpellSaveState?]) throws {
        for slot in slots {
            guard let slot else { continue }
            guard let blueprint = RecipeRegistry.blueprintById[slot.blueprintId] else {
                throw StreamedRunSaveError.unknownBlueprintId(slot.blueprintId)
            }
            guard slot.cooldownRemaining <= blueprint.cooldownTicks else {
                throw StreamedRunSaveError.invalidWand(.cooldown)
            }
        }
    }

    /// The saved mana is within the wand's ceiling.
    static func validateWandMana(current: UInt8, maximum: UInt8) throws {
        guard current <= maximum else { throw StreamedRunSaveError.invalidWand(.manaCurrent) }
    }

    /// A dead run's writers refuse every write, so it holds no queued
    /// command, stroke, blast or material throw.
    static func validateQueuedWrites(outcome: PlayerVitals.Outcome, hasQueuedWrites: Bool) throws {
        guard outcome == .playing || !hasQueuedWrites else {
            throw StreamedRunSaveError.invalidVitals(.queuedWrites)
        }
    }

    static func validateCommandCount(_ count: Int) throws {
        guard count <= StreamedRunCodec.maximumCommandCount else {
            throw StreamedRunSaveError.commandCountAboveLimit(count)
        }
    }

    /// At most `maximumCommandCount` commands, all for the next tick, each at
    /// a resident cell.
    static func validateCommands(_ commands: [SimulationCommand], tick: UInt64,
                                 resident: Set<ChunkPosition>) throws {
        try validateCommandCount(commands.count)
        for command in commands {
            guard tick != .max, command.tick == tick + 1 else { throw StreamedRunSaveError.invalidCommand }
            guard resident.contains(ChunkPosition(cell: command.position)) else {
                throw StreamedRunSaveError.commandNotResident(command.position)
            }
        }
    }

    /// Most queued strokes a save holds.
    static let maximumPaintStrokeCount = 65_536
    /// Widest stroke span, per axis, a save holds.
    static let maximumBrushStrokeSpan = 4_096
    /// Most summed `brushCost` of the queued strokes a save holds (2^21).
    static let maximumBrushCost = 2_097_152

    static func validateBrushCount(_ count: Int) throws {
        guard count <= maximumPaintStrokeCount else {
            throw StreamedRunSaveError.paintStrokeCountAboveLimit(count)
        }
    }

    /// The cells of the stroke's row box (`BrushShape.strokeRows`): rows
    /// times cells per row. Callers check the span first, so it cannot
    /// overflow.
    static func brushCost(_ stroke: PaintStroke) -> Int {
        (abs(stroke.to.x - stroke.from.x) + 2 * stroke.radius - 1)
            * (abs(stroke.to.y - stroke.from.y) + 2 * stroke.radius - 1)
    }

    /// A radius in `1...BrushShape.maxRadius`, both ends within
    /// `Simulation.coordinateBounds` and each axis span within
    /// `maximumBrushStrokeSpan`; adds the stroke's cost to `cost`, which
    /// stays within `maximumBrushCost`.
    static func validateStroke(_ stroke: PaintStroke, cost: inout Int) throws {
        let bounds = Simulation.coordinateBounds
        guard (1...BrushShape.maxRadius).contains(stroke.radius),
              bounds.contains(stroke.from.x), bounds.contains(stroke.from.y),
              bounds.contains(stroke.to.x), bounds.contains(stroke.to.y),
              abs(stroke.to.x - stroke.from.x) <= maximumBrushStrokeSpan,
              abs(stroke.to.y - stroke.from.y) <= maximumBrushStrokeSpan else {
            throw StreamedRunSaveError.invalidBrush
        }
        cost += brushCost(stroke)
        guard cost <= maximumBrushCost else { throw StreamedRunSaveError.brushCostAboveLimit(cost) }
    }

    /// A radius in `1...BrushShape.maxRadius` and a center within
    /// `Simulation.coordinateBounds`.
    static func validateBlast(center: CellPosition, radius: Int) throws {
        let bounds = Simulation.coordinateBounds
        guard (1...BrushShape.maxRadius).contains(radius), bounds.contains(center.x), bounds.contains(center.y) else {
            throw StreamedRunSaveError.invalidBrush
        }
    }

    /// No brush work queued after the last tick.
    static func validateBrushTick(_ tick: UInt64, hasBrushWork: Bool) throws {
        guard tick != .max || !hasBrushWork else { throw StreamedRunSaveError.invalidBrush }
    }

    static func validateBlastResident(_ center: CellPosition, resident: Set<ChunkPosition>) throws {
        guard resident.contains(ChunkPosition(cell: center)) else {
            throw StreamedRunSaveError.commandNotResident(center)
        }
    }

    /// The next tick's brush work: at most `maximumPaintStrokeCount` valid
    /// strokes within `maximumBrushCost` and at most one valid blast at a
    /// resident center, none after the last tick.
    static func validateBrush(strokes: [PaintStroke], blast: (center: CellPosition, radius: Int)?, tick: UInt64,
                              resident: Set<ChunkPosition>) throws {
        try validateBrushCount(strokes.count)
        var cost = 0
        for stroke in strokes {
            try validateStroke(stroke, cost: &cost)
        }
        if let blast {
            try validateBlast(center: blast.center, radius: blast.radius)
        }
        try validateBrushTick(tick, hasBrushWork: !strokes.isEmpty || blast != nil)
        if let blast {
            try validateBlastResident(blast.center, resident: resident)
        }
    }

    static func validateResidentCount(_ count: Int) throws {
        guard count <= StreamedWorld.Ceilings.shipped.simulationChunks else {
            throw StreamedRunSaveError.residentAboveCeiling
        }
    }

    /// `positions` are in the world, strictly ascending by (y, x), within the
    /// residency ceilings and cover the region the next tick simulates.
    /// Returns them as a set.
    @discardableResult
    static func validateResident(_ positions: [ChunkPosition], focus: CellPosition) throws -> Set<ChunkPosition> {
        try validateResidentCount(positions.count)
        var previous: ChunkPosition?
        for position in positions {
            guard StreamedWorld.worldChunks.contains(position) else {
                throw StreamedRunSaveError.chunkOutsideWorld(position)
            }
            if let previous {
                guard position != previous else { throw StreamedRunSaveError.duplicateChunk(position) }
                guard (previous.y, previous.x) < (position.y, position.x) else {
                    throw StreamedRunSaveError.nonCanonicalChunkOrder(position)
                }
            }
            previous = position
        }
        guard StreamedWorld.fitsCeilings(positions, .shipped) else {
            throw StreamedRunSaveError.residentAboveCeiling
        }
        let resident = Set(positions)
        let simulated = StreamedWorld.chunkWindow(around: focus, radius: StreamedWorld.simulatedRadius)
        for y in simulated.y {
            for x in simulated.x where !resident.contains(ChunkPosition(x: x, y: y)) {
                throw StreamedRunSaveError.simulatedRegionNotResident(ChunkPosition(x: x, y: y))
            }
        }
        return resident
    }

    /// Normalized content: empty cells carry no thermal or motion state, and
    /// every thermal and motion state is one the material can hold.
    static func validateChunkContent(_ content: ChunkSnapshot) throws {
        let cells = content.cells
        guard cells.count == SimulationGrid.cellCount else {
            throw StreamedRunSaveError.malformedChunk(content.position)
        }
        let thermalStates = content.thermalStates
        let velocities = content.velocityYQ8
        let remainders = content.travelRemainderQ8
        for index in 0..<cells.count {
            let material = cells[index]
            if material == .empty {
                guard thermalStates[index] == .zero else {
                    throw StreamedRunSaveError.invalidThermalState(content.position)
                }
                guard velocities[index] == 0, remainders[index] == 0 else {
                    throw StreamedRunSaveError.invalidMotionState(content.position)
                }
            } else {
                guard SaveCodec.isValidThermalState(thermalStates[index], of: material) else {
                    throw StreamedRunSaveError.invalidThermalState(content.position)
                }
                guard SaveCodec.isValidMotion(material, velocity: velocities[index], remainder: remainders[index]) else {
                    throw StreamedRunSaveError.invalidMotionState(content.position)
                }
            }
        }
    }

    static func validateStoreBound(_ bound: Int) throws {
        guard bound == ModifiedChunkStore.shippedBound else {
            throw StreamedRunSaveError.storeBoundMismatch(bound)
        }
    }

    static func validateStoredCount(_ count: Int, bound: Int) throws {
        guard count <= bound else { throw StreamedRunSaveError.storedCountAboveBound(count) }
    }

    /// The shipped bound, at most `bound` chunks, each in the world, stored
    /// once and not resident.
    static func validateStore(_ positions: [ChunkPosition], bound: Int, resident: Set<ChunkPosition>) throws {
        try validateStoreBound(bound)
        try validateStoredCount(positions.count, bound: bound)
        var seen = Set<ChunkPosition>()
        seen.reserveCapacity(positions.count)
        for position in positions {
            guard StreamedWorld.worldChunks.contains(position) else {
                throw StreamedRunSaveError.chunkOutsideWorld(position)
            }
            guard !resident.contains(position), seen.insert(position).inserted else {
                throw StreamedRunSaveError.duplicateChunk(position)
            }
        }
    }

    /// One flow entry: its chunk resident and after `previous` in strictly
    /// ascending (y, x) order, both components within
    /// `±FlowVelocity.maximumMagnitudeQ8`.
    static func validateChunkFlow(_ flow: ChunkFlowVelocity, after previous: ChunkPosition?,
                                  resident: Set<ChunkPosition>) throws {
        let position = flow.position
        if let previous {
            guard (previous.y, previous.x) < (position.y, position.x) else {
                throw StreamedRunSaveError.invalidChunkFlow(position)
            }
        }
        guard resident.contains(position), flow.velocity.isWithinBounds else {
            throw StreamedRunSaveError.invalidChunkFlow(position)
        }
    }

    /// Every entry of a flow field in its (y, x) order passes `validateChunkFlow`.
    static func validateChunkFlows(_ flows: [ChunkFlowVelocity], resident: Set<ChunkPosition>) throws {
        var previous: ChunkPosition?
        for flow in flows {
            try validateChunkFlow(flow, after: previous, resident: resident)
            previous = flow.position
        }
    }

    /// Every particle and queued throw passes `DebrisState.firstInvalidId`, a
    /// particle with its cell in the world. Its chunk need not be resident: held
    /// debris waits there. A throw's rectangle may reach past the world.
    static func validateDebris(_ state: DebrisState) throws {
        let invalidId = state.firstInvalidId { StreamedWorld.worldChunks.contains(ChunkPosition(cell: $0)) }
        if let invalidId {
            throw StreamedRunSaveError.invalidDebris(id: invalidId)
        }
    }

    static func validateGoldPickupCount(_ count: Int) throws {
        guard count <= CaveRun.maxLivePickups else { throw StreamedRunSaveError.invalidGold(.pickupCount) }
    }

    /// A total that is not negative (a saved value above `Int64.max` reads as
    /// negative), at most `CaveRun.maxLivePickups` gold drops in strictly
    /// ascending id order from 1, each with an amount from 1 to `UInt32.max`,
    /// a cell in the world and 1 to `PickupEntity.lifetimeTicks` ticks left,
    /// and a next id above every live one.
    static func validateGold(_ gold: StreamedGold) throws {
        guard gold.total >= 0 else { throw StreamedRunSaveError.invalidGold(.total) }
        try validateGoldPickupCount(gold.pickups.count)
        var previousId: UInt64 = 0
        for pickup in gold.pickups {
            guard pickup.id > previousId else { throw StreamedRunSaveError.invalidGold(.pickupOrder) }
            previousId = pickup.id
            guard case .gold(let amount) = pickup.drop, (1...Int(UInt32.max)).contains(amount) else {
                throw StreamedRunSaveError.invalidGold(.amount)
            }
            guard StreamedWorld.worldCells.contains(pickup.position) else {
                throw StreamedRunSaveError.invalidGold(.position)
            }
            guard (1...PickupEntity.lifetimeTicks).contains(pickup.remainingTicks) else {
                throw StreamedRunSaveError.invalidGold(.remainingTicks)
            }
        }
        guard gold.nextPickupId >= 1, gold.nextPickupId > previousId else {
            throw StreamedRunSaveError.invalidGold(.nextPickupId)
        }
    }

    static func validateKilledSpawnCount(_ count: Int) throws {
        guard count <= StreamedCreatures.maxKilledSpawns else {
            throw StreamedRunSaveError.invalidKilledSpawns(.count)
        }
    }

    /// At most `StreamedCreatures.maxKilledSpawns` killed spawns, each in a
    /// world chunk, with a plan index a chunk can have, and listed once. Their
    /// order is the order of the kills, which has no rule to check.
    static func validateKilledSpawns(_ killed: [StreamedCreatures.SpawnIdentity]) throws {
        try validateKilledSpawnCount(killed.count)
        var seen: Set<StreamedCreatures.SpawnIdentity> = []
        for identity in killed {
            guard StreamedWorld.worldChunks.contains(identity.chunk) else {
                throw StreamedRunSaveError.invalidKilledSpawns(.chunk)
            }
            guard (0..<StreamedWorldGenerator.maxCreatureSpawnsPerChunk).contains(identity.index) else {
                throw StreamedRunSaveError.invalidKilledSpawns(.planIndex)
            }
            guard seen.insert(identity).inserted else {
                throw StreamedRunSaveError.invalidKilledSpawns(.duplicate)
            }
        }
    }
}
