/// A run in the streamed world: a `StreamedWorld`, a `FixtureCharacter`, the
/// character's `PlayerVitals`, the world's `StreamedCreatures`, the run's
/// gold (`StreamedGold`) and the cosmetic witch rig (`witchBody`, a
/// `WitchBody` outside digests and saves), nothing else (no perks, flask or
/// statuses).
///
/// Each tick the character moves against the previous step's snapshot, then
/// the world ticks and streams by the camera's chunk priorities around the
/// new focus, then, after that commit, `witchBody` follows the character if the
/// run was playing at the start of the tick and collapses if it was not, then
/// the creature population is evicted, populated and stepped, then a living
/// character takes the creatures' bites, blasts and shots, then Cave Run's
/// contact and fall damage rules apply to the character on the new state. A
/// living character is paid one gold for each gold cell within reach of its
/// body, which leaves the world that tick, and the amount of each gold pickup
/// it reaches; kills drop the pickups. Only resident cells hurt. Inside a sanctuary
/// room's interior a landing does no fall damage, and the first tick a living
/// character's center spends in a room marks the room used and restores full
/// health, once per room and run. A character that died this tick leaves no
/// queued write behind. Once the character is dead
/// it no longer moves, the writers refuse every write and the creatures
/// freeze, while the world keeps ticking and streaming around the last
/// focus. The focus is the character's camera center clamped as
/// `FixtureViewport` clamps a `viewEdgeCells` × `viewEdgeCells` view inside
/// `StreamedWorld.worldCells`.
/// The clamp never moves the focus faster than the camera center, and the
/// character moves at most 1 cell across and 6 cells up or down per tick (a
/// 3-cell step-up plus a 3-cell velocity step), within
/// `StreamedWorld.maxFocusStepPerTick`.
///
/// Residency follows the world's priority policy: a `residency` input maps
/// the clamped focus to the visible chunk region and the camera's chunk
/// priorities (in the app, GamePresentation's `StreamedRunCamera`); the world
/// evicts resident chunks farther than `StreamedWorld.priorityKeepGap` from
/// the visible region and installs `.critical`, then `.high` chunks within
/// `StreamedWorld.priorityLoadGap` of it, at most
/// `StreamedWorld.maxPriorityInstallsPerTick` per tick.
///
/// Writes go through the world's writers: a write to a non-resident cell is
/// dropped, never allocated. A run is reproducible for a given seed, start
/// and input sequence when its residency is a function of the focus sequence
/// alone, as a fresh `StreamedRunCamera`'s is, whatever the worker count.
///
/// The world pre-generates chunks on background workers (`StreamedWorld`'s
/// default `pregeneration`); a run has no switch to turn that off, and its
/// results do not depend on it.
public struct StreamedRun {
    /// What the camera asks of the world for one focus: the chunks a view
    /// centered on it shows, and a priority for every chunk around them.
    public typealias Residency = (visible: ChunkRegion, priorities: [ChunkPosition: ChunkPriority])

    /// Where the character starts.
    public enum Start: Equatable, Sendable {
        /// On the floor of the spawn room at the top of the world.
        case spawnPad
        /// In the guide corridor at `depth` (80...32,000) cells below the top.
        case corridor(depth: Int)
        /// In the gallery of `band` (0..<`StreamedWorldGenerator.bandCount`).
        case gallery(band: Int)
    }

    /// Long edge, in cells, of the default camera view, about one Noita screen
    /// (427 x 242 cells). The single source of that width: the focus clamp
    /// models a square view of it, and `FixtureViewport.longEdgeCells` is it.
    public static let viewEdgeCells = 427
    /// Depths a `.corridor` start accepts.
    public static let corridorStartDepths = 80...32_000
    /// Column of a `.gallery` start's left body cell.
    public static let galleryStartX = 9_214
    /// Every cause a run's damage rules record: material contact (lava,
    /// acid, fire), landings, and creature bites, blasts and shots. A save
    /// holds no other.
    static let damageCauses: [PlayerVitals.DamageCause] = [
        .lava, .acid, .fire, .fallDamage, .contact, .explosion, .creatureProjectile,
    ]

    /// Floor row of the spawn room (-73: one below its deepest carved row).
    static let spawnFloorY = StreamedWorldGenerator.spawnPadRow
    /// Row the generator takes the spawn room's center column at.
    static let spawnCenterRowY = -41
    static let spawnRoomHalfWidth = StreamedWorldGenerator.spawnRoomHalfWidth

    public let seed: UInt64
    public let start: Start
    /// The character's start (bottom-left body cell).
    public let spawn: CellPosition
    public private(set) var world: StreamedWorld
    public private(set) var character: FixtureCharacter
    /// The state after the last step; the character's next move reads it.
    public private(set) var snapshot: SimulationSnapshot
    /// The report of the last step (the start's recenter before any tick).
    public private(set) var lastReport: StreamedWorld.StepReport
    /// The character's health, outcome and damage causes, under Cave Run's
    /// contact and fall rules.
    public private(set) var vitals = PlayerVitals()
    /// Bit i is set once sanctuary room i has restored health this run.
    public internal(set) var usedSanctuaries: UInt8 = 0
    /// The cosmetic witch rig that follows the character and collapses once it
    /// is dead (`advance`, or `advanceCollapse()` without blasts and currents).
    /// No tick result reads it, and it is not in
    /// `stateDigest` or a save: a restored run starts with a new one at the
    /// character.
    public internal(set) var witchBody: WitchBody
    /// The creatures of the simulated chunks. A save drops them; a restored
    /// run repopulates them from the spawn plan on its first step, without the
    /// spawns near the player (`StreamedCreatures.restored`).
    public private(set) var creaturePopulation = StreamedCreatures()

    /// The listed creatures, in ascending id order.
    public var creatures: [Creature] { creaturePopulation.creatures }

    /// The run's gold total and uncollected drops.
    private(set) var gold = StreamedGold()

    /// Gold collected this run.
    public var runGold: Int { gold.total }

    /// The uncollected gold drops, in ascending id order.
    public var pickups: [PickupEntity] { gold.pickups }

    public var currentTick: UInt64 { world.currentTick }

    /// The index of the sanctuary room whose interior holds the character's
    /// center, if any.
    public var sanctuaryIndex: Int? { world.generator.sanctuaryIndex(containing: character.cameraCenter) }

    /// FNV-1a, one word per value from 0, over the snapshot digest, the health
    /// in thousandths, the outcome (0 playing, 1 died), the used sanctuary
    /// bits, the creature population's words
    /// (`StreamedCreatures.appendCreatureDigest`), then the live debris, also
    /// when there is none (`DebrisState.appendDigest`): what a replay of the
    /// run pins.
    public var stateDigest: UInt64 {
        var hash = fnv1aAppendWord(0, snapshot.digest)
        hash = fnv1aAppendWord(hash, UInt64(vitals.healthThousandths))
        let outcomeCode: UInt64
        switch vitals.outcome {
        case .playing: outcomeCode = 0
        case .died: outcomeCode = 1
        }
        hash = fnv1aAppendWord(hash, outcomeCode)
        hash = fnv1aAppendWord(hash, UInt64(usedSanctuaries))
        hash = creaturePopulation.appendCreatureDigest(hash)
        world.simulation.debrisState.appendDigest(to: &hash)
        return hash
    }

    /// The world's focus: the clamped camera center of the last step.
    public var focus: CellPosition {
        guard let focus = world.focus else { preconditionFailure("a streamed run starts recentered") }
        return focus
    }

    public var residentChunks: Set<ChunkPosition> { world.residentChunks }

    /// The roster biome name of the band the character's center lies in.
    public var biomeName: String { world.generator.biomeName(at: character.cameraCenter) }

    /// Workers of the world's phased material pass.
    public var workerCount: Int { world.workerCount }

    /// The world's incremental snapshot of the last step, without draining it
    /// (the next tick clears the dirty and removed sets).
    public var incrementalSnapshot: IncrementalSnapshot { world.simulation.incrementalSnapshot }

    /// Builds the world, places the character at `start`, asks `residency`
    /// once for the start focus and makes every in-world `.critical` and
    /// `.high` chunk within `StreamedWorld.priorityLoadGap` of the visible
    /// region resident at once. No tick runs. The world's phased material
    /// pass runs on `workers` workers; results do not depend on the count.
    /// - Throws: `SimulationError.invalidWorkerCount` unless
    ///   `1...SimulationSchedule.maximumWorkerCount` contains `workers`.
    public init(seed: UInt64, start: Start = .spawnPad, workers: Int = 1,
                residency: (CellPosition) -> Residency) throws {
        var world = try StreamedWorld(seed: seed, workers: workers)
        let spawn = try Self.startPosition(start, generator: world.generator)
        let character = FixtureCharacter(position: spawn)
        let focus = Self.focus(forCameraCenter: character.cameraCenter)
        let input = residency(focus)
        lastReport = try world.recenter(on: focus, visible: input.visible, priorities: input.priorities)
        self.seed = seed
        self.start = start
        self.spawn = spawn
        self.character = character
        witchBody = WitchBody(at: character.position)
        snapshot = world.snapshot
        self.world = world
    }

    /// A run restored from a streamed run save: `world`, `character`,
    /// `vitals`, `usedSanctuaries`, `gold` and the `killed` record as saved,
    /// the spawn recomputed from `start`, a creature population that lists no
    /// creature and keeps its first spawns away from the character, and an
    /// empty last report with the world's stats. No tick runs. The world's `ownerBody` is not restored: the next
    /// step sets it before the world ticks.
    init(restoring start: Start, world: StreamedWorld, character: FixtureCharacter, vitals: PlayerVitals,
         usedSanctuaries: UInt8, gold: StreamedGold, killed: [StreamedCreatures.SpawnIdentity]) throws {
        self.gold = gold
        seed = world.generator.seed
        self.start = start
        spawn = try Self.startPosition(start, generator: world.generator)
        self.world = world
        self.character = character
        witchBody = WitchBody(at: character.position)
        self.vitals = vitals
        self.usedSanctuaries = usedSanctuaries
        creaturePopulation = .restored(killed: killed)
        snapshot = world.snapshot
        lastReport = StreamedWorld.StepReport(installed: [], installedFromStore: [], evicted: [], stored: [],
                                              stats: world.stats)
    }

    /// The character's start cell for `start`, from the generator alone.
    ///
    /// `.spawnPad`: standing on the generator's planned `spawnPad`, under the
    /// spawn room.
    /// `.corridor(depth:)`: lowest row at that depth, centered on the guide
    /// corridor at the body's center row (`corridorCenterX(forBodyAt:generator:)`);
    /// a body that would meet a sanctuary room's `outer` stands on the room's
    /// hall floor instead, centered on the corridor column of the hall's top
    /// row.
    /// `.gallery(band:)`: at `galleryStartX`, 8 cells below the gallery's
    /// center row.
    public static func startPosition(_ start: Start, generator: StreamedWorldGenerator) throws -> CellPosition {
        switch start {
        case .spawnPad:
            let pad = generator.spawnPad
            return CellPosition(x: pad.minX, y: pad.maxY + 1)
        case .corridor(let depth):
            guard corridorStartDepths.contains(depth) else { throw StreamedRunError.invalidStart(start) }
            let y = -1 - depth
            let centerX = corridorCenterX(forBodyAt: y, generator: generator)
            let position = CellPosition(x: centerX - FixtureCharacter.width / 2, y: y)
            let body = CellRect(minX: position.x, minY: y, maxX: position.x + FixtureCharacter.width - 1,
                                maxY: y + FixtureCharacter.height - 1)
            guard let room = generator.sanctuaries.first(where: { StartExclusion.gap(body, $0.outer) < 0 }) else {
                return position
            }
            let hallTopX = generator.corridorCenterX(atY: room.interior.maxY)
            return CellPosition(x: hallTopX - FixtureCharacter.width / 2, y: room.hallFloorTopY + 1)
        case .gallery(let band):
            guard (0..<StreamedWorldGenerator.bandCount).contains(band) else {
                throw StreamedRunError.invalidStart(start)
            }
            let centerY = generator.galleryCenterY(band: band, atX: galleryStartX + FixtureCharacter.width / 2)
            return CellPosition(x: galleryStartX, y: centerY - 8)
        }
    }

    /// The guide corridor's center column at the center row of a body whose
    /// lowest row is `y`. Centered there the whole body is inside the corridor:
    /// its center moves at most 1,281 × 1.5 / 2,048 = 0.94 columns per row, so
    /// at most 8 over the 8 rows to either end of the body, and a 7-wide body in
    /// the 25-wide corridor has 9 to spare on each side. Centered at its lowest
    /// row the body could meet rock, 15 rows and up to 15 columns away.
    static func corridorCenterX(forBodyAt y: Int, generator: StreamedWorldGenerator) -> Int {
        generator.corridorCenterX(atY: y + FixtureCharacter.height / 2)
    }

    /// The focus for a camera center: clamped so a `viewEdgeCells`-square
    /// view centered on it, as `FixtureViewport` centers one, stays inside
    /// `StreamedWorld.worldCells`. Moves at most as far as `center` does.
    public static func focus(forCameraCenter center: CellPosition) -> CellPosition {
        let cells = StreamedWorld.worldCells
        // FixtureViewport shows x center - edge/2 ... center + edge - 1 - edge/2
        // and y center + edge/2 - edge ... center + edge/2 - 1.
        let minX = cells.minX + viewEdgeCells / 2
        let maxX = cells.maxX - (viewEdgeCells - 1 - viewEdgeCells / 2)
        let minY = cells.minY + (viewEdgeCells - viewEdgeCells / 2)
        let maxY = cells.maxY - viewEdgeCells / 2 + 1
        return CellPosition(x: min(max(center.x, minX), maxX), y: min(max(center.y, minY), maxY))
    }

    /// One tick: the character moves against the previous snapshot (not once
    /// dead), its body becomes the world's `ownerBody`, the gold cells
    /// within reach of the body before the move are queued as removals, the
    /// world ticks and streams by `residency` of the focus of the new camera
    /// center, those cells are paid, the cosmetic witch rig steps (its collapse
    /// once dead), then the creature population steps (frozen once dead) and its
    /// kills drop gold pickups, then a living character takes bite, blast and
    /// creature shot damage, moves and collects the pickups, takes material
    /// contact damage, then fall damage for a landing this tick outside a
    /// sanctuary room; a living character in an unused room then marks it used
    /// and restores full health. When the character is still living, the
    /// material its move threw up is queued for the next world tick; when it
    /// is dead after that, every queued write is dropped. `residency` is
    /// called once, after the character's move (also once dead), and not at
    /// all when that move throws. Throws before any change.
    ///
    /// Gold removals are spell commands, at most the room the tick's budget
    /// (`Simulation.maxSpellCommandsPerTick`) has left, so every paid cell is
    /// removed; the rest is collected on a later tick. A brush stroke applies
    /// before them: its material on a paid cell is erased, except the
    /// indestructible sanctuary wall.
    @discardableResult
    public mutating func advance(input: CharacterInput,
                                 residency: (CellPosition) -> Residency) throws -> StreamedWorld.StepReport {
        let wasPlaying = vitals.outcome == .playing
        var next = character
        var bodySplash: [MaterialThrow] = []
        if wasPlaying {
            try next.advance(snapshot: snapshot, horizontal: input.horizontal, jump: input.jump,
                             heldJump: input.heldJump)
            bodySplash = BodySplash.materialThrows(before: character, after: next,
                                                   previous: world.simulation.debrisState.queuedThrows) {
                (try? snapshot.material(at: $0)) ?? .empty
            }
        }
        let focus = Self.focus(forCameraCenter: next.cameraCenter)
        let requested = residency(focus)
        let previousBody = world.ownerBody
        world.ownerBody = next.bodyRect
        let (tick, overflow) = currentTick.addingReportingOverflow(1)
        var queuedGold = 0
        let report: StreamedWorld.StepReport
        do {
            // `character` is still the one before the move.
            if vitals.outcome == .playing, !overflow {
                let cells = goldCellsInReach()
                if !cells.isEmpty {
                    let room = max(0, Simulation.maxSpellCommandsPerTick - world.spellCommandCount(at: tick))
                    for position in cells.prefix(room) {
                        try world.enqueue(SimulationCommand(tick: tick, position: position, material: .empty,
                                                            isSpellCommand: true))
                        queuedGold += 1
                    }
                }
            }
            report = try world.advance(focus: focus, visible: requested.visible, priorities: requested.priorities)
        } catch {
            world.discardNewestCommands(queuedGold, at: tick)
            world.ownerBody = previousBody
            throw error
        }
        let characterBefore = character
        character = next
        snapshot = world.snapshot
        lastReport = report
        gold.credit(queuedGold)
        if wasPlaying {
            stepWitchBody(before: characterBefore, after: character, horizontal: input.horizontal)
        } else {
            let world = world   // as in `stepWitchBody`
            stepCollapse(blasts: world.simulation.explosionDamageEvents,
                         flow: { Self.witchBodyFlow(at: $0, in: world) })
        }
        let damage = creaturePopulation.advance(world: &world, character: character,
                                                stepCreatures: vitals.outcome == .playing)
        gold.spawnDrops(of: creaturePopulation.stepDeaths, runSeed: seed, deathTick: world.currentTick)
        if vitals.outcome == .playing {
            vitals.damage(thousandths: damage.bite, cause: .contact)
            vitals.damage(thousandths: damage.blast, cause: .explosion)
            vitals.damage(thousandths: damage.shot, cause: .creatureProjectile)
        }
        if vitals.outcome == .playing, !gold.pickups.isEmpty {
            var updated = gold   // the closure reads self, so gold cannot be mutated in place
            updated.advancePickups(body: character.bodyRect,
                                   radius: StreamedGold.collectRadius(of: character)) { cell in
                world.isResident(ChunkPosition(cell: cell)) ? world.simulation.materialForGameplay(at: cell) : nil
            }
            gold = updated
        }
        if vitals.outcome == .playing {
            let cells = PlayerVitals.hazardCellCounts(origin: character.position) { contactMaterial(at: $0) }
            vitals.applyMaterialContact(cells)
            let room = sanctuaryIndex
            if room == nil {
                vitals.applyLanding(of: character)
            }
            if vitals.outcome == .playing, let room, usedSanctuaries & (1 << room) == 0 {
                usedSanctuaries |= 1 << room
                vitals.restoreFullHealth()
            }
        }
        // Only the creature step has queued writes now: the player's writers
        // target the tick the world just ran, and the body splash is empty for
        // a character that was already dead.
        if vitals.outcome == .playing {
            for materialThrow in bodySplash {
                world.queueMaterialThrow(materialThrow)
            }
        } else {
            world.discardQueuedWrites()
            creaturePopulation.discardPendingBlasts()
        }
        return report
    }

    /// Equivalent to `advance(input: CharacterInput(horizontal:jump:heldJump:), residency:)`.
    @discardableResult
    public mutating func advance(horizontal: Int, jump: Bool, heldJump: Bool = false,
                                 residency: (CellPosition) -> Residency) throws -> StreamedWorld.StepReport {
        try advance(input: CharacterInput(horizontal: horizontal, jump: jump, heldJump: heldJump),
                    residency: residency)
    }

    /// Steps the witch rig after the world's tick, against the cells it left, and
    /// then her hat, which that tick's blasts can blow off. A hat that is off
    /// returns when she enters a sanctuary. Those blasts and the liquid flow then
    /// push her loose parts.
    mutating func stepWitchBody(before: FixtureCharacter, after: FixtureCharacter, horizontal: Int) {
        let world = world   // one copy a tick; a closure over self copies it for every cell
        witchBody.advance(before: before, after: after, horizontal: horizontal,
                          isBlocked: { Self.blocksWitchBody($0, in: world) })
        if !witchBody.isHatWorn, let entered = world.generator.sanctuaryIndex(containing: after.cameraCenter),
           entered != world.generator.sanctuaryIndex(containing: before.cameraCenter) {
            witchBody.returnHat()
        }
        let region = world.simulatedRegion
        witchBody.advanceHat(at: after.position, blasts: world.simulation.explosionDamageEvents, sample: { cell in
            let chunk = ChunkPosition(cell: cell)
            guard let region, region.contains(chunk), world.isResident(chunk) else { return .unavailable }
            return world.simulation.materialForGameplay(at: cell).blocksCharacter ? .blocked : .open
        })
        witchBody.respond(toBlasts: world.simulation.explosionDamageEvents,
                          flow: { Self.witchBodyFlow(at: $0, in: world) })
    }

    /// Steps the collapse of a dead character's witch rig by one tick, against
    /// the cells of the last world tick, and nothing else of the run; does
    /// nothing before death or once it is finished. Blasts and currents do not
    /// push it; `advance` takes the same step after death with both, so a host
    /// calls one of the two per tick, not both.
    public mutating func advanceCollapse() {
        stepCollapse(blasts: [], flow: { _ in .zero })
    }

    private mutating func stepCollapse(blasts: [ExplosionDamageEvent], flow: (CellPosition) -> FlowVelocity) {
        guard vitals.outcome == .died else { return }
        let world = world   // as in `stepWitchBody`
        witchBody.collapse(floorY: StreamedWorld.worldCells.minY, blasts: blasts, flow: flow,
                           isBlocked: { Self.blocksWitchBody($0, in: world) })
    }

    /// Whether the witch rig of a dead character has stopped moving.
    public var isCollapseFinished: Bool { witchBody.isCollapseFinished }

    /// Whether `cell` stops the witch rig: a blocking material, or any cell
    /// whose chunk is not resident, so no joint falls through unloaded ground.
    static func blocksWitchBody(_ cell: CellPosition, in world: StreamedWorld) -> Bool {
        !world.isResident(ChunkPosition(cell: cell))
            || world.simulation.materialForGameplay(at: cell).blocksCharacter
    }

    /// The liquid flow that pushes the witch rig at `cell`: none where the
    /// chunk is not resident.
    static func witchBodyFlow(at cell: CellPosition, in world: StreamedWorld) -> FlowVelocity {
        world.isResident(ChunkPosition(cell: cell)) ? world.simulation.liquidVelocity(at: cell) : .zero
    }

    /// The gold cells within collect reach of the character's body, row-major
    /// (y, then x ascending).
    private func goldCellsInReach() -> [CellPosition] {
        let radius = StreamedGold.collectRadius(of: character)
        let body = character.bodyRect
        let cells = StreamedWorld.worldCells
        var found: [CellPosition] = []
        for y in stride(from: max(body.minY - radius, cells.minY), through: min(body.maxY + radius, cells.maxY), by: 1) {
            for x in stride(from: max(body.minX - radius, cells.minX), through: min(body.maxX + radius, cells.maxX), by: 1)
            where contactMaterial(at: CellPosition(x: x, y: y)) == .gold {
                found.append(CellPosition(x: x, y: y))
            }
        }
        return found
    }

    /// The material at `position` for contact damage: the world's cell when
    /// its chunk is resident, else `.empty` (a non-resident cell never hurts).
    func contactMaterial(at position: CellPosition) -> Material {
        world.isResident(ChunkPosition(cell: position)) ? world.simulation.materialForGameplay(at: position) : .empty
    }

    /// Paints `material` at `position` for the next tick. Returns false and
    /// changes nothing once the character is dead, when `position` is not
    /// resident, or when a blocking material would land in the character's
    /// body.
    @discardableResult
    public mutating func paint(_ material: Material, at position: CellPosition) throws -> Bool {
        guard vitals.outcome == .playing else { return false }
        guard !(material.blocksCharacter && character.contains(position)) else { return false }
        let (tick, overflow) = currentTick.addingReportingOverflow(1)
        guard !overflow else { throw SimulationError.tickOverflow }
        do {
            try world.enqueue(SimulationCommand(tick: tick, position: position, material: material))
        } catch StreamedWorldError.positionNotResident {
            return false
        }
        return true
    }

    /// Queues a brush stroke for the next tick. Only cells in the simulated
    /// region are written, and blocking material skips the character body.
    /// Queues nothing once the character is dead.
    public mutating func enqueuePaintStroke(from start: CellPosition, to end: CellPosition, radius: Int,
                                            material: Material) throws {
        guard vitals.outcome == .playing else { return }
        let (tick, overflow) = currentTick.addingReportingOverflow(1)
        guard !overflow else { throw SimulationError.tickOverflow }
        try world.enqueuePaintStroke(from: start, to: end, radius: radius, material: material,
                                     characterBody: character.bodyRect, tick: tick)
    }

    /// Queues a painted blast for the next tick. Returns false and changes
    /// nothing once the character is dead, when `center` is not resident or
    /// when one is already queued.
    @discardableResult
    public mutating func enqueuePaintedBlast(center: CellPosition, radius: Int) throws -> Bool {
        guard vitals.outcome == .playing else { return false }
        let (tick, overflow) = currentTick.addingReportingOverflow(1)
        guard !overflow else { throw SimulationError.tickOverflow }
        do {
            return try world.enqueuePaintedBlast(center: center, radius: radius, tick: tick)
        } catch StreamedWorldError.positionNotResident {
            return false
        }
    }

    /// Casts a spell projectile owned by the character from `origin` toward
    /// `toward`. Returns its id, or 0 when nothing was spawned (the character
    /// is dead, the origin is not resident, or the blueprint cannot fly).
    @discardableResult
    public mutating func castSpell(blueprint: ProjectileBlueprint, origin: CellPosition, toward: CellPosition) -> UInt64 {
        guard vitals.outcome == .playing else { return 0 }
        do {
            return try world.spawnProjectile(blueprint: blueprint, origin: origin, target: toward,
                                             owner: .player)
        } catch {
            return 0
        }
    }

    /// Test helper: sets character health directly, in whole hit points.
    mutating func testSetHealth(_ hitPoints: Int) {
        vitals.healthThousandths = hitPoints * 1000
    }

    /// Test helper: deals `hitPoints` whole hit points of `cause` damage.
    mutating func testDamage(_ hitPoints: Int, cause: PlayerVitals.DamageCause) {
        vitals.damage(thousandths: hitPoints * 1000, cause: cause)
    }

    /// Test helper: spawns a creature with no planned identity
    /// (`StreamedCreatures.testAdd`). Returns its id, or 0 when refused.
    @discardableResult
    mutating func testAddCreature(kind: Creature.Kind, position: CellPosition) -> UInt64 {
        creaturePopulation.testAdd(kind: kind, position: position, character: character)
    }

    /// Test helper: moves the listed creature `id` to `position`.
    mutating func testMoveCreature(id: UInt64, to position: CellPosition) {
        creaturePopulation.testMove(id: id, to: position)
    }

    /// Test helper: kills the listed creature `id`; the next step records it.
    mutating func testKillCreature(id: UInt64) {
        creaturePopulation.testKill(id: id)
    }

    /// Test helper: the next tick's population step takes the full pass
    /// (`StreamedCreatures.testForceFullPopulationPass`).
    mutating func testForceFullPopulationPass() {
        creaturePopulation.testForceFullPopulationPass()
    }

    /// Test helper: a population that spawns nothing, for fixtures whose
    /// exact resume needs no live creature (a save drops creatures).
    mutating func testDisableCreatures() {
        creaturePopulation = StreamedCreatures(maxLive: 0, maxKilled: 1)
    }
}
