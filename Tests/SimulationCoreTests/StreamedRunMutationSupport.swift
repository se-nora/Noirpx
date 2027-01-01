import XCTest
import GamePresentation
@testable import SimulationCore

/// One field of an "NRSW" save, at its absolute byte offset.
struct StreamedSaveField {
    enum Kind { case count, length, index, counter, flag, value, cells }

    let section: StreamedRunSaveSection
    let name: String
    let offset: Int
    let width: Int
    let kind: Kind
    /// The largest value decoding may accept of a count, length, index or
    /// counter.
    var limit: UInt64?
    /// The values of a coordinate field that lie in the world.
    var world: ClosedRange<Int>?
}

/// Splits the sections of a save into their fields, failing the test when
/// they do not tile a section exactly.
struct StreamedSaveFieldWalker {
    static let sections: [StreamedRunSaveSection] = [
        .header, .run, .character, .vitals, .wand, .commands, .brush, .resident, .store, .flows, .debris, .gold,
        .killed,
    ]

    static let cellX = StreamedWorld.worldCells.minX...StreamedWorld.worldCells.maxX
    static let cellY = StreamedWorld.worldCells.minY...StreamedWorld.worldCells.maxY
    private static let chunkX = StreamedWorld.worldChunks.x
    private static let chunkY = StreamedWorld.worldChunks.y
    private static let fixedX = cellX.lowerBound * 256...cellX.upperBound * 256 + 255
    private static let fixedY = cellY.lowerBound * 256...cellY.upperBound * 256 + 255

    private let bytes: [UInt8]
    private var cursor = 0
    private var section = StreamedRunSaveSection.header
    private var residentCount: UInt64 = 0
    private var fields: [StreamedSaveField] = []

    static func fields(of bytes: [UInt8], offsets: [StreamedRunSaveSection: Int]) throws -> [StreamedSaveField] {
        var walker = StreamedSaveFieldWalker(bytes: bytes)
        for (index, section) in sections.enumerated() {
            XCTAssertEqual(offsets[section], walker.cursor, "\(section) starts where the walker stands")
            walker.section = section
            walker.walk(section)
            let end = index + 1 < sections.count ? try XCTUnwrap(offsets[sections[index + 1]]) : bytes.count
            XCTAssertEqual(walker.cursor, end, "\(section) fields tile the section")
        }
        return walker.fields
    }

    private init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    static func value(of bytes: [UInt8], at offset: Int, width: Int) -> UInt64 {
        (0..<width).reduce(0) { $0 | UInt64(bytes[offset + $1]) << (8 * $1) }
    }

    static func littleEndian(_ value: UInt64, width: Int) -> [UInt8] {
        (0..<width).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
    }

    @discardableResult
    private mutating func add(_ name: String, _ width: Int, _ kind: StreamedSaveField.Kind,
                              limit: UInt64? = nil, world: ClosedRange<Int>? = nil) -> UInt64 {
        fields.append(StreamedSaveField(section: section, name: name, offset: cursor, width: width, kind: kind,
                                        limit: limit, world: world))
        let value = width <= 8 ? Self.value(of: bytes, at: cursor, width: width) : 0
        cursor += width
        return value
    }

    private mutating func cell(_ name: String) {
        add("\(name).x", 4, .value, world: Self.cellX)
        add("\(name).y", 4, .value, world: Self.cellY)
    }

    private mutating func chunk(_ name: String) {
        add("\(name).x", 4, .value, world: Self.chunkX)
        add("\(name).y", 4, .value, world: Self.chunkY)
    }

    private mutating func walk(_ section: StreamedRunSaveSection) {
        switch section {
        case .header:
            add("magic", 4, .value)
            add("formatVersion", 2, .value)
            add("terrainVersion", 2, .value)
        case .run:
            add("seed", 8, .value)
            add("tick", 8, .counter, limit: .max)
            add("randomState", 8, .value)
            add("startTag", 1, .flag)
            add("startParameter", 4, .value)
            cell("focus")
        case .character:
            cell("position")
            add("grounded", 1, .flag)
            add("verticalVelocity", 4, .value)
            add("verticalRemainder", 4, .value)
            add("landingImpact", 4, .value)
            add("fallFlag", 1, .flag)
            add("fallStartY", 4, .value)
            add("landedThisTick", 1, .flag)
            add("fallDistance", 4, .value)
            add("levitation", 4, .value)
        case .vitals:
            add("health", 4, .value)
            add("outcome", 1, .flag)
            add("causeOfDeath", 1, .flag)
            add("lastDamageCause", 1, .flag)
            add("usedSanctuaries", 1, .flag)
        case .wand:
            walkWand()
        case .commands:
            let count = add("count", 4, .count, limit: UInt64(StreamedRunCodec.maximumCommandCount))
            for _ in 0..<count {
                cell("command")
                add("material", 1, .value)
                add("spellFlag", 1, .flag)
            }
        case .brush:
            walkBrush()
        case .resident:
            residentCount = add("count", 4, .count, limit: UInt64(StreamedWorld.maxResidentSimulationChunks))
            for _ in 0..<residentCount {
                chunk("chunk")
                add("externallyModified", 1, .flag)
                if add("hasContent", 1, .flag) == 1 {
                    walkContent()
                }
            }
        case .store:
            add("bound", 4, .count, limit: UInt64(ModifiedChunkStore.shippedBound))
            add("revertedCount", 8, .counter, limit: UInt64(Int64.max))
            let count = add("count", 4, .count, limit: UInt64(ModifiedChunkStore.shippedBound))
            for _ in 0..<count {
                chunk("chunk")
                walkContent()
            }
        case .flows:
            let count = add("count", 4, .count, limit: residentCount)
            for _ in 0..<count {
                chunk("chunk")
                add("dx", 2, .value)
                add("dy", 2, .value)
            }
        case .debris:
            walkDebris()
        case .gold:
            add("total", 8, .counter, limit: UInt64(Int.max))
            add("nextPickupId", 8, .counter, limit: .max)
            let count = add("count", 4, .count, limit: UInt64(CaveRun.maxLivePickups))
            for _ in 0..<count {
                add("pickup.id", 8, .value)
                add("pickup.amount", 4, .value)
                cell("pickup")
                add("pickup.ticks", 2, .value)
            }
        case .killed:
            let count = add("count", 4, .count, limit: UInt64(StreamedCreatures.maxKilledSpawns))
            for _ in 0..<count {
                chunk("killed")
                add("planIndex", 1, .index, limit: UInt64(StreamedWorldGenerator.maxCreatureSpawnsPerChunk - 1))
            }
        }
    }

    private mutating func walkWand() {
        let capacity = add("capacity", 1, .count, limit: UInt64(SaveCodec.maximumSpellSlots))
        add("activeSlot", 1, .index, limit: capacity)
        add("castDelay", 4, .value)
        add("recharge", 4, .value)
        add("manaMax", 1, .value)
        add("manaRegen", 1, .value)
        add("spread", 4, .value)
        let slotCount = add("slotCount", 1, .count, limit: UInt64(SaveCodec.maximumSpellSlots))
        for _ in 0..<slotCount {
            guard add("slot.flag", 1, .flag) == 1 else { continue }
            let length = add("slot.idLength", 2, .length,
                             limit: UInt64(StreamedRunCodec.maximumBlueprintIdByteCount))
            add("slot.id", Int(length), .cells)
            add("slot.cooldown", 2, .value)
            add("slot.reserved", 1, .flag)
            add("slot.modifier", 1, .flag)
        }
        add("manaCurrent", 1, .value)
    }

    private mutating func walkBrush() {
        let count = add("count", 4, .count, limit: UInt64(StreamedRunSaveLimits.maximumPaintStrokeCount))
        for _ in 0..<count {
            cell("stroke.from")
            cell("stroke.to")
            add("stroke.radius", 1, .value)
            add("stroke.material", 1, .value)
        }
        if add("blastFlag", 1, .flag) == 1 {
            cell("blast")
            add("blast.radius", 1, .value)
        }
    }

    private mutating func walkContent() {
        let cellCount = UInt64(SimulationGrid.cellCount)
        add("content.cells", SimulationGrid.cellCount, .cells)
        let thermal = add("content.thermalCount", 2, .count, limit: cellCount)
        for _ in 0..<thermal {
            add("thermal.index", 2, .index, limit: cellCount - 1)
            add("thermal.burning", 1, .flag)
            add("thermal.burnElapsed", 2, .value)
            add("thermal.fireElapsed", 2, .value)
            add("thermal.steamDragPhase", 2, .value)
            add("thermal.temperature", 2, .value)
            add("thermal.latentHeat", 2, .value)
            add("thermal.turnCount", 1, .value)
        }
        let motion = add("content.motionCount", 2, .count, limit: cellCount)
        for _ in 0..<motion {
            add("motion.index", 2, .index, limit: cellCount - 1)
            add("motion.velocity", 4, .value)
            add("motion.remainder", 4, .value)
        }
    }

    private mutating func walkDebris() {
        add("nextDebrisId", 8, .counter, limit: .max)
        let count = add("count", 4, .count, limit: UInt64(maxLiveDebrisOfAllOrigins))
        for _ in 0..<count {
            add("particle.id", 8, .value)
            add("particle.material", 1, .value)
            add("particle.x", 4, .value, world: Self.fixedX)
            add("particle.y", 4, .value, world: Self.fixedY)
            add("particle.velocityX", 4, .value)
            add("particle.velocityY", 4, .value)
            add("particle.gravity", 2, .value)
            add("particle.lifetime", 2, .value)
            add("particle.age", 2, .value)
            add("particle.origin", 1, .flag)
        }
        let throwCount = add("throwCount", 1, .count, limit: UInt64(maxQueuedMaterialThrows))
        for _ in 0..<throwCount {
            cell("throw.min")
            cell("throw.max")
            add("throw.impulseX", 4, .value)
            add("throw.impulseY", 4, .value)
            add("throw.cellLimit", 1, .value)
            add("throw.matter", 1, .flag)
        }
    }
}

/// A save the mutation sweep starts from.
struct StreamedSaveReference {
    let name: String
    let bytes: [UInt8]
    let offsets: [StreamedRunSaveSection: Int]
    let fields: [StreamedSaveField]
    /// The run that wrote `bytes`.
    let run: StreamedRun

    init(name: String, run: StreamedRun, wand: WandController) throws {
        let encoded = try StreamedRunCodec().encodeWithSectionOffsets(run, wands: wand)
        try self.init(name: name, bytes: encoded.bytes, offsets: encoded.offsets, run: run)
    }

    init(name: String, bytes: [UInt8], offsets: [StreamedRunSaveSection: Int], run: StreamedRun) throws {
        self.name = name
        self.bytes = bytes
        self.offsets = offsets
        self.run = run
        fields = try StreamedSaveFieldWalker.fields(of: bytes, offsets: offsets)
    }

    func range(of section: StreamedRunSaveSection) -> Range<Int> {
        let index = StreamedSaveFieldWalker.sections.firstIndex(of: section)!
        let next = index + 1
        return offsets[section]!..<(next < StreamedSaveFieldWalker.sections.count
            ? offsets[StreamedSaveFieldWalker.sections[next]]! : bytes.count)
    }

    func field(_ section: StreamedRunSaveSection, _ name: String) -> StreamedSaveField? {
        fields.first { $0.section == section && $0.name == name }
    }
}

/// The saves built in code: a live run with every queued write, a settled
/// run with stored chunks, and that run dead.
enum StreamedSaveReferences {
    static let seed: UInt64 = 0x5717_EA3D_0000_00B2
    static let start = StreamedRun.Start.corridor(depth: 2_000)
    /// The settled run's focus chunk and the chunks it stores, five chunks
    /// from the focus.
    static let focusChunk = ChunkPosition(x: 128, y: -32)
    static let storedPositions = [
        ChunkPosition(x: 133, y: -32), ChunkPosition(x: 123, y: -32),
        ChunkPosition(x: 128, y: -27), ChunkPosition(x: 133, y: -27),
    ]

    static func all() throws -> [StreamedSaveReference] {
        let stored = try stored()
        return [try live(), stored, try dead(from: stored)]
    }

    /// A corridor run with water flowing and debris in flight, rebuilt with
    /// queued commands, throws, gold drops and killed spawns, then two strokes
    /// and a blast.
    static func live() throws -> StreamedSaveReference {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: seed, start: start) { camera.residency(focus: $0) }
        let center = run.character.cameraCenter
        for dx in stride(from: -60, through: 60, by: 4) {
            for dy in stride(from: -40, through: 40, by: 8) {
                _ = try run.paint(.water, at: CellPosition(x: center.x + dx, y: center.y + dy))
            }
        }
        for _ in 0..<10 where run.world.simulation.chunkFlows.isEmpty {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        }
        let feet = run.character.cameraCenter
        let beside = (12...200).flatMap { distance in
            [CellPosition(x: feet.x - distance, y: feet.y), CellPosition(x: feet.x + distance, y: feet.y),
             CellPosition(x: feet.x, y: feet.y - distance)]
        }
        let rock = try XCTUnwrap(try beside.first { try run.snapshot.material(at: $0) == .solid },
                                 "rock near the character")
        XCTAssertTrue(try run.enqueuePaintedBlast(center: rock, radius: 6))
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }

        let body = run.character.cameraCenter
        let tick = run.currentTick + 1
        let commands = [
            SimulationCommand(tick: tick, position: CellPosition(x: body.x + 20, y: body.y + 24), material: .sand),
            SimulationCommand(tick: tick, position: CellPosition(x: body.x - 20, y: body.y + 24), material: .water),
            SimulationCommand(tick: tick, position: CellPosition(x: body.x, y: body.y + 30), material: .empty,
                              isSpellCommand: true),
        ]
        var debris = run.world.simulation.debrisState
        XCTAssertFalse(debris.particles.isEmpty, "the live run has debris in flight")
        debris.queuedThrows = [
            MaterialThrow(cells: CellRect(minX: body.x - 30, minY: body.y - 10, maxX: body.x - 15, maxY: body.y + 10),
                          impulse: FixedPoint(x: -128, y: 512), cellLimit: 8, matter: .liquid),
            MaterialThrow(cells: CellRect(minX: body.x + 15, minY: body.y - 10, maxX: body.x + 30, maxY: body.y + 10),
                          impulse: FixedPoint(x: 128, y: 384), cellLimit: 4, matter: .sand),
        ]
        let drops = [30, -30].enumerated().map { index, dx in
            PickupEntity(id: UInt64(index + 1), drop: .gold(amount: 5 + index),
                         position: CellPosition(x: body.x + dx, y: body.y),
                         remainingTicks: PickupEntity.lifetimeTicks)
        }
        let gold = StreamedGold(total: 37, pickups: drops, nextPickupId: 3)
        let killed = [StreamedCreatures.SpawnIdentity(chunk: storedPositions[0], index: 1),
                      StreamedCreatures.SpawnIdentity(chunk: focusChunk, index: 0)]
        var rebuilt = try restored(run, commands: commands, debris: debris, gold: gold, killed: killed)
        try rebuilt.enqueuePaintStroke(from: CellPosition(x: body.x - 40, y: body.y + 30),
                                       to: CellPosition(x: body.x + 40, y: body.y + 36), radius: 3, material: .sand)
        try rebuilt.enqueuePaintStroke(from: CellPosition(x: body.x + 10, y: body.y - 20),
                                       to: CellPosition(x: body.x + 10, y: body.y - 20), radius: 1, material: .water)
        XCTAssertTrue(try rebuilt.enqueuePaintedBlast(center: CellPosition(x: body.x + 60, y: body.y - 60),
                                                      radius: 5))
        return try StreamedSaveReference(name: "live", run: rebuilt, wand: WandController.streamedRunStart(seed: seed))
    }

    /// `run` rebuilt through the restore hooks with the queued writes, gold and
    /// killed record given.
    private static func restored(_ run: StreamedRun, commands: [SimulationCommand], debris: DebrisState,
                                 gold: StreamedGold,
                                 killed: [StreamedCreatures.SpawnIdentity]) throws -> StreamedRun {
        let simulation = run.world.simulation
        let resident = simulation.residentChunks.sorted { ($0.y, $0.x) < ($1.y, $1.x) }.map { position in
            let content = simulation.residentChunkContent(at: position) ?? empty(at: position)
            return (position: position, externallyModified: run.world.isExternallyModified(position),
                    content: Optional(StreamedResidency.normalized(content)))
        }
        let world = try StreamedWorld(restoringSeed: run.seed, workers: 1, tick: run.currentTick,
                                      randomState: simulation.currentRandomState, resident: resident,
                                      commands: commands, store: run.world.store, focus: run.focus,
                                      chunkFlows: simulation.chunkFlows, debris: debris)
        return try StreamedRun(restoring: run.start, world: world, character: run.character, vitals: run.vitals,
                               usedSanctuaries: run.usedSanctuaries, gold: gold, killed: killed)
    }

    static func empty(at position: ChunkPosition) -> ChunkSnapshot {
        ChunkSnapshot(position: position, cells: [Material](repeating: .empty, count: SimulationGrid.cellCount))
    }

    /// A chunk with a rock floor in its rows `floor`, sand on top of it, heat
    /// on some rock and motion on some sand.
    static func settledContent(at position: ChunkPosition, floor: Range<Int>) -> ChunkSnapshot {
        let side = SimulationGrid.chunkSize
        var cells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
        var thermalStates = [ThermalCellState](repeating: .zero, count: SimulationGrid.cellCount)
        var velocities = [Int32](repeating: 0, count: SimulationGrid.cellCount)
        for index in floor.lowerBound * side..<floor.upperBound * side {
            cells[index] = .solid
        }
        for column in 0..<6 {
            let sand = floor.upperBound * side + 40 + column
            cells[sand] = .sand
            velocities[sand] = Material.sand.properties.motion!.velocityRangeQ8.lowerBound
            thermalStates[floor.lowerBound * side + column] = ThermalCellState(temperature: 40)
        }
        return ChunkSnapshot(position: position, cells: cells, thermalStates: thermalStates,
                             velocityYQ8: velocities,
                             travelRemainderQ8: [Int32](repeating: 0, count: SimulationGrid.cellCount))
    }

    /// The row of `focusChunk` the settled character stands on.
    static let floorTop = SimulationGrid.chunkSize / 2 - FixtureCharacter.height / 2

    /// The settled run's character: grounded in the middle of `focusChunk`.
    static let character = FixtureCharacter(
        position: CellPosition(
            x: focusChunk.x * SimulationGrid.chunkSize + SimulationGrid.chunkSize / 2 - FixtureCharacter.width / 2,
            y: focusChunk.y * SimulationGrid.chunkSize + floorTop),
        grounded: true, verticalVelocity: 0, verticalRemainder: 0)

    /// `character` on a placed floor, the wanted window resident except
    /// `storedPositions`, which the store holds.
    static func stored() throws -> StreamedSaveReference {
        let focus = StreamedRun.focus(forCameraCenter: character.cameraCenter)
        let beside = ChunkPosition(x: focusChunk.x + 1, y: focusChunk.y)
        let resident = StreamedWorld.chunkWindow(around: focus, radius: StreamedWorld.wantedRadius).positions
            .filter { !storedPositions.contains($0) }
            .map { position -> (position: ChunkPosition, externallyModified: Bool, content: ChunkSnapshot?) in
                switch position {
                case focusChunk: return (position, false, settledContent(at: position, floor: floorTop - 8..<floorTop))
                case beside: return (position, true, settledContent(at: position, floor: 0..<8))
                default: return (position, false, nil)
                }
            }
        let store = ModifiedChunkStore(bound: ModifiedChunkStore.shippedBound,
                                       ordered: storedPositions.map { settledContent(at: $0, floor: 0..<8) },
                                       revertedCount: 0)
        let world = try StreamedWorld(restoringSeed: seed, workers: 1, tick: 100, randomState: seed,
                                      resident: resident, commands: [], store: store, focus: focus)
        let run = try StreamedRun(restoring: start, world: world, character: character, vitals: PlayerVitals(),
                                  usedSanctuaries: 0, gold: StreamedGold(), killed: [])
        return try StreamedSaveReference(name: "stored", run: run, wand: WandController.streamedRunStart(seed: seed))
    }

    /// `stored` with the player dead.
    static func dead(from stored: StreamedSaveReference) throws -> StreamedSaveReference {
        var bytes = stored.bytes
        let vitals = stored.range(of: .vitals)
        bytes.replaceSubrange(vitals.lowerBound..<vitals.upperBound - 1, with: [0, 0, 0, 0, 1, 4, 4])
        let run = try StreamedRunCodec().decode(bytes).run
        return try StreamedSaveReference(name: "dead", bytes: bytes, offsets: stored.offsets, run: run)
    }
}

/// One change to a reference save.
struct StreamedSaveMutation: CustomStringConvertible {
    struct Edit {
        let offset: Int
        let removed: Int
        let inserted: [UInt8]
    }

    let section: StreamedRunSaveSection
    let reference: Int
    let label: String
    /// Sorted by offset and not overlapping.
    let edits: [Edit]

    func applied(to bytes: [UInt8]) -> [UInt8] {
        var result = bytes
        for edit in edits.reversed() {
            result.replaceSubrange(edit.offset..<edit.offset + edit.removed, with: edit.inserted)
        }
        return result
    }

    var description: String {
        let changes = edits.map { edit in
            "offset \(edit.offset) removed \(edit.removed) inserted \(edit.inserted.count): "
                + edit.inserted.prefix(64).map { String(format: "%02x", $0) }.joined(separator: " ")
        }
        return "\(section) \(label); " + changes.joined(separator: "; ")
    }
}

/// The sweep's cases: a pure function of the references, the master seed and
/// the case index.
struct StreamedRunMutationPlan {
    static let masterSeed: UInt64 = 0x4E52_5357_4D55_5401
    static let flipsPerSection = 36
    static let truncationsPerSection = 12
    static let insertionsPerSection = 12
    static let seededCaseCount = 16

    private static var randomPerSection: Int { flipsPerSection + truncationsPerSection + insertionsPerSection }

    let references: [StreamedSaveReference]
    /// The boundary cases, then the consistent ones.
    let targeted: [StreamedSaveMutation]

    init(references: [StreamedSaveReference]) {
        self.references = references
        targeted = Self.boundaryCases(references) + Self.consistentCases(references)
    }

    var count: Int {
        targeted.count + StreamedSaveFieldWalker.sections.count * Self.randomPerSection + Self.seededCaseCount + 4
    }

    func mutation(at index: Int) -> StreamedSaveMutation {
        if index < targeted.count { return targeted[index] }
        var seeder = SplitMix64(seed: Self.masterSeed ^ UInt64(index))
        var random = SplitMix64(seed: seeder.next())
        var ordinal = index - targeted.count
        let randomCount = StreamedSaveFieldWalker.sections.count * Self.randomPerSection
        if ordinal < randomCount {
            return randomCase(section: StreamedSaveFieldWalker.sections[ordinal / Self.randomPerSection],
                              ordinal: ordinal % Self.randomPerSection, random: &random)
        }
        ordinal -= randomCount
        if ordinal < Self.seededCaseCount {
            let seed = random.next()
            let randomState = random.next()
            return seedCase(reference: ordinal % references.count, values: [("seed", seed),
                                                                            ("randomState", randomState)])
        }
        ordinal -= Self.seededCaseCount
        let name = ordinal < 2 ? "seed" : "randomState"
        return seedCase(reference: 0, values: [(name, ordinal % 2 == 0 ? 0 : .max)])
    }

    private func seedCase(reference: Int, values: [(String, UInt64)]) -> StreamedSaveMutation {
        let edits = values.map { name, value in
            let field = references[reference].field(.run, name)!
            return StreamedSaveMutation.Edit(offset: field.offset, removed: field.width,
                                             inserted: StreamedSaveFieldWalker.littleEndian(value, width: field.width))
        }
        return StreamedSaveMutation(section: .run, reference: reference,
                                    label: values.map { "\($0.0)=\($0.1)" }.joined(separator: " "), edits: edits)
    }

    private func randomCase(section: StreamedRunSaveSection, ordinal: Int,
                            random: inout SplitMix64) -> StreamedSaveMutation {
        let reference = ordinal % references.count
        let range = references[reference].range(of: section)
        func below(_ bound: Int) -> Int { Int(random.next() % UInt64(bound)) }
        if ordinal < Self.flipsPerSection {
            var names: [String] = []
            var instances: [String: [StreamedSaveField]] = [:]
            for field in references[reference].fields where field.section == section && field.width > 0 {
                if instances[field.name] == nil { names.append(field.name) }
                instances[field.name, default: []].append(field)
            }
            let name = names[below(names.count)]
            let candidates = instances[name]!
            let field = candidates[below(candidates.count)]
            let offset = field.offset + below(field.width)
            let byte = references[reference].bytes[offset] ^ UInt8(1 << below(8))
            return StreamedSaveMutation(section: section, reference: reference, label: "flip \(name)",
                                        edits: [.init(offset: offset, removed: 1, inserted: [byte])])
        }
        if ordinal < Self.flipsPerSection + Self.truncationsPerSection {
            let length = range.lowerBound + below(range.count)
            return StreamedSaveMutation(
                section: section, reference: reference, label: "truncate to \(length)",
                edits: [.init(offset: length, removed: references[reference].bytes.count - length, inserted: [])])
        }
        let inserted = (0..<1 + below(16)).map { _ in UInt8(truncatingIfNeeded: random.next()) }
        return StreamedSaveMutation(section: section, reference: reference, label: "insert at end",
                                    edits: [.init(offset: range.upperBound, removed: 0, inserted: inserted)])
    }

    private static func edit(_ field: StreamedSaveField, _ value: UInt64) -> StreamedSaveMutation.Edit {
        .init(offset: field.offset, removed: field.width,
              inserted: StreamedSaveFieldWalker.littleEndian(value, width: field.width))
    }

    /// Every count, length, index, counter and coordinate field at its
    /// bounds: once for the first reference holding it, the counters for every
    /// reference.
    private static func boundaryCases(_ references: [StreamedSaveReference]) -> [StreamedSaveMutation] {
        var seen: Set<String> = []
        var cases: [StreamedSaveMutation] = []
        for (index, reference) in references.enumerated() {
            var visited: Set<String> = []
            for field in reference.fields where field.world != nil || field.limit != nil {
                let key = "\(field.section).\(field.name)"
                guard visited.insert(key).inserted else { continue }
                guard seen.insert(key).inserted || field.kind == .counter else { continue }
                let typeMaximum = field.width == 8 ? UInt64.max : (1 << (8 * field.width)) - 1
                var values: [UInt64]
                if let world = field.world {
                    values = [world.lowerBound - 1, world.lowerBound, world.upperBound, world.upperBound + 1,
                              Int(Int32.min), Int(Int32.max)]
                        .map { UInt64(UInt32(bitPattern: Int32($0))) }
                } else {
                    let limit = field.limit!
                    values = [0, 1, limit, limit < typeMaximum ? limit + 1 : limit, typeMaximum]
                    // The decoder's active slot is below the capacity.
                    if field.name == "activeSlot" { values.append(limit - 1) }
                }
                let current = StreamedSaveFieldWalker.value(of: reference.bytes, at: field.offset, width: field.width)
                var tried: Set<UInt64> = [current]
                for value in values where tried.insert(value).inserted {
                    cases.append(StreamedSaveMutation(section: field.section, reference: index,
                                                      label: "boundary \(field.name)=\(value)",
                                                      edits: [edit(field, value)]))
                }
            }
        }
        return cases
    }

    private static func consistentCases(_ references: [StreamedSaveReference]) -> [StreamedSaveMutation] {
        var cases = resizedCases(references)
        for (index, reference) in references.enumerated() {
            func value(_ field: StreamedSaveField) -> UInt64 {
                StreamedSaveFieldWalker.value(of: reference.bytes, at: field.offset, width: field.width)
            }
            for (axis, step) in [("x", 1), ("x", -1), ("y", 1), ("y", -1)] {
                let edits = [reference.field(.run, "focus.\(axis)")!,
                             reference.field(.character, "position.\(axis)")!].map { field in
                    edit(field, UInt64(truncatingIfNeeded: Int(value(field)) + step) & 0xFFFF_FFFF)
                }
                cases.append(StreamedSaveMutation(section: .character, reference: index,
                                                  label: "move focus and character \(axis) by \(step)", edits: edits))
            }
            cases.append(StreamedSaveMutation(
                section: .wand, reference: index, label: "timing and spread at maximum",
                edits: ["castDelay", "recharge", "spread"].map {
                    edit(reference.field(.wand, $0)!, UInt64(Int32.max))
                }))
            for velocity in [-12, 12] {
                for remainder in [-3, 3] {
                    let edits = [("verticalVelocity", velocity), ("verticalRemainder", remainder)].map { name, amount in
                        edit(reference.field(.character, name)!, UInt64(UInt32(bitPattern: Int32(amount))))
                    }
                    cases.append(StreamedSaveMutation(section: .character, reference: index,
                                                      label: "velocity \(velocity) remainder \(remainder)",
                                                      edits: edits))
                }
            }
        }
        for section in [StreamedRunSaveSection.resident, .store] {
            let names = ["thermal.burnElapsed", "thermal.fireElapsed", "thermal.steamDragPhase",
                         "thermal.temperature", "thermal.latentHeat"]
            guard let index = references.firstIndex(where: { $0.field(section, "thermal.temperature") != nil }) else {
                continue
            }
            let edits = references[index].fields.filter { $0.section == section && names.contains($0.name) }
                .map { edit($0, UInt64(UInt16.max)) }
            cases.append(StreamedSaveMutation(section: section, reference: index, label: "thermal values at maximum",
                                              edits: edits))
        }
        return cases
    }

    /// Flows, debris, throws, gold drops, killed spawns and wand slots resized
    /// to 0, 1 and their limit, count and entries together.
    private static func resizedCases(_ references: [StreamedSaveReference]) -> [StreamedSaveMutation] {
        var cases: [StreamedSaveMutation] = []
        func resize(_ section: StreamedRunSaveSection, _ countName: String, sizes: [Int],
                    entries: Range<Int>, reference: Int, entry: (Int) -> [UInt8],
                    counts: [String] = []) {
            let save = references[reference]
            for size in sizes {
                let edits = ([countName] + counts).map { edit(save.field(section, $0)!, UInt64(size)) }
                let replacement = StreamedSaveMutation.Edit(offset: entries.lowerBound, removed: entries.count,
                                                            inserted: (0..<size).flatMap(entry))
                cases.append(StreamedSaveMutation(section: section, reference: reference,
                                                  label: "\(countName)=\(size) with entries",
                                                  edits: (edits + [replacement]).sorted { $0.offset < $1.offset }))
            }
        }
        /// The first reference whose `section` holds a field named `name`,
        /// and that field.
        func first(_ section: StreamedRunSaveSection, _ name: String) -> (Int, StreamedSaveField) {
            let index = references.firstIndex { $0.field(section, name) != nil }!
            return (index, references[index].field(section, name)!)
        }

        let (flows, flow) = first(.flows, "dx")
        let residents = references[flows].fields.filter { $0.section == .resident && $0.name == "chunk.x" }
            .map { Array(references[flows].bytes[$0.offset..<$0.offset + 8]) }
        let velocity = Array(references[flows].bytes[flow.offset..<flow.offset + 4])
        let flowEntries = references[flows].field(.flows, "count")!.offset + 4
            ..< references[flows].range(of: .flows).upperBound
        resize(.flows, "count", sizes: [0, 1, residents.count], entries: flowEntries, reference: flows,
               entry: { residents[$0] + velocity })

        let (debris, particle) = first(.debris, "particle.id")
        let particleEnd = particle.offset + SaveCodec.debrisEntryByteCount
        let template = Array(references[debris].bytes[particle.offset..<particleEnd])
        let throwCount = references[debris].field(.debris, "throwCount")!
        let nextId = references[debris].field(.debris, "nextDebrisId")!
        for size in [0, 1, maxLiveDebrisOfAllOrigins] {
            let entries = (0..<size).flatMap { number in
                var bytes = template
                bytes.replaceSubrange(0..<8, with: StreamedSaveFieldWalker.littleEndian(UInt64(number + 1), width: 8))
                if number >= maxLiveDebris {
                    bytes[8] = Material.water.rawValue
                    bytes[bytes.count - 1] = DebrisOrigin.thrown.rawValue
                }
                return bytes
            }
            let count = references[debris].field(.debris, "count")!
            cases.append(StreamedSaveMutation(
                section: .debris, reference: debris, label: "count=\(size) with entries",
                edits: [edit(nextId, UInt64(maxLiveDebrisOfAllOrigins + 1)), edit(count, UInt64(size)),
                        .init(offset: count.offset + 4, removed: throwCount.offset - count.offset - 4,
                              inserted: entries)]))
        }

        let (throwing, minimum) = first(.debris, "throw.min.x")
        let materialThrow = Array(references[throwing].bytes[minimum.offset..<minimum.offset
            + SaveCodec.materialThrowByteCount])
        resize(.debris, "throwCount", sizes: [0, 1, maxQueuedMaterialThrows],
               entries: references[throwing].field(.debris, "throwCount")!.offset + 1
                   ..< references[throwing].range(of: .debris).upperBound,
               reference: throwing, entry: { _ in materialThrow })

        let (gold, pickup) = first(.gold, "pickup.id")
        let drop = Array(references[gold].bytes[pickup.offset..<pickup.offset + StreamedRunCodec.goldEntryByteCount])
        let nextPickupId = references[gold].field(.gold, "nextPickupId")!
        for size in [0, 1, CaveRun.maxLivePickups] {
            let count = references[gold].field(.gold, "count")!
            let entries = (0..<size).flatMap { number in
                var bytes = drop
                bytes.replaceSubrange(0..<8, with: StreamedSaveFieldWalker.littleEndian(UInt64(number + 1), width: 8))
                return bytes
            }
            cases.append(StreamedSaveMutation(
                section: .gold, reference: gold, label: "count=\(size) with entries",
                edits: [edit(nextPickupId, UInt64(CaveRun.maxLivePickups + 1)), edit(count, UInt64(size)),
                        .init(offset: count.offset + 4, removed: references[gold].range(of: .gold).upperBound
                            - count.offset - 4, inserted: entries)]))
        }

        let (killed, _) = first(.killed, "killed.x")
        let chunks = StreamedWorld.worldChunks
        resize(.killed, "count", sizes: [0, 1, StreamedCreatures.maxKilledSpawns],
               entries: references[killed].field(.killed, "count")!.offset + 4
                   ..< references[killed].range(of: .killed).upperBound,
               reference: killed, entry: { number in
                   let chunk = [chunks.x.lowerBound + number % chunks.x.count,
                                chunks.y.lowerBound + number / chunks.x.count]
                   return chunk.flatMap {
                       StreamedSaveFieldWalker.littleEndian(UInt64(UInt32(bitPattern: Int32($0))), width: 4)
                   } + [0]
               })

        let manaCurrent = references[0].field(.wand, "manaCurrent")!
        let slotCount = references[0].field(.wand, "slotCount")!
        let length = references[0].field(.wand, "slot.idLength")!
        let modifier = references[0].field(.wand, "slot.modifier")!
        // A filled slot: its flag precedes the first id length.
        let filled = Array(references[0].bytes[length.offset - 1...modifier.offset])
        resize(.wand, "capacity", sizes: [0, 1, SaveCodec.maximumSpellSlots],
               entries: slotCount.offset + 1..<manaCurrent.offset, reference: 0,
               entry: { $0 == 0 ? filled : [0] }, counts: ["slotCount"])
        return cases
    }
}

/// Fixed-width records written unbuffered so that they outlive a trap: for
/// each lane, its running case and the one before it.
final class StreamedSaveJournal: Sendable {
    private static let recordByteCount = 160

    private let path: String
    private let descriptor: Int32

    /// `test` names the caller, so that a later test of the same process does
    /// not overwrite the journal a failed one left.
    init(test: String = #function) {
        let name = test.prefix { $0 != "(" }
        path = NSTemporaryDirectory() + "streamed-save-mutation-\(name)-\(getpid()).journal"
        descriptor = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        XCTAssertGreaterThanOrEqual(descriptor, 0, "journal \(path)")
        FileHandle.standardError.write(Data("streamed save mutation journal: \(path)\n".utf8))
    }

    /// `sequence` counts the records of `lane` from 0.
    func record(_ text: String, lane: Int, sequence: Int) {
        var bytes = Array(text.utf8.prefix(Self.recordByteCount - 1))
        bytes += [UInt8](repeating: 0x20, count: Self.recordByteCount - 1 - bytes.count) + [0x0A]
        let written = bytes.withUnsafeBytes {
            pwrite(descriptor, $0.baseAddress, $0.count, off_t((lane * 2 + sequence % 2) * Self.recordByteCount))
        }
        XCTAssertEqual(written, bytes.count, "journal \(path)")
    }

    /// Deletes the journal once every case of the test has run.
    func finish() {
        close(descriptor)
        unlink(path)
    }
}

/// What one save did.
enum StreamedSaveOutcome {
    case rejected(StreamedRunSaveError)
    /// Decoded, re-encoded and, when asked, advanced. `caughtUp`: the run had
    /// to install the chunks the file left out before it could step.
    /// `stoppedAtLastTick`: the tick counter is full.
    case accepted(caughtUp: Bool, stoppedAtLastTick: Bool)
    case failed(String)
}

enum StreamedSaveCase {
    static let ticks = 8

    private struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    /// Decodes `bytes`; an accepted save must re-encode byte-identically and,
    /// when `advance` is set, step `ticks` ticks. `residentCount` is the
    /// reference's: only a save holding fewer resident chunks may need to
    /// catch up.
    static func run(_ bytes: [UInt8], advance: Bool, residentCount: Int) -> StreamedSaveOutcome {
        let decoded: (run: StreamedRun, wand: WandController)
        do {
            decoded = try StreamedRunCodec().decode(bytes)
        } catch let error as StreamedRunSaveError {
            if case .restoreFailed(let reason) = error { return .failed("restore failed: \(reason)") }
            return .rejected(error)
        } catch {
            return .failed("decode threw \(error)")
        }
        guard advance else { return .accepted(caughtUp: false, stoppedAtLastTick: false) }
        do {
            try checkReencodes(decoded.run, wand: decoded.wand, to: bytes)
            var run = decoded.run
            var wand = decoded.wand
            var camera = StreamedRunCamera()
            do {
                let stopped = try step(&run, wand: &wand, camera: &camera)
                return .accepted(caughtUp: false, stoppedAtLastTick: stopped)
            } catch StreamedWorldError.activeRegionNotResident(let position) {
                guard decoded.run.residentChunks.count < residentCount else {
                    return .failed("chunk \(position) not resident")
                }
                var caughtUp = try self.caughtUp(decoded.run, camera: &camera)
                var wand = decoded.wand
                let stopped = try step(&caughtUp, wand: &wand, camera: &camera)
                return .accepted(caughtUp: true, stoppedAtLastTick: stopped)
            }
        } catch {
            return .failed("accepted save: \(error)")
        }
    }

    /// `run` after a recenter on its own focus installed the chunks around it.
    static func caughtUp(_ run: StreamedRun, camera: inout StreamedRunCamera) throws -> StreamedRun {
        var world = run.world
        let input = camera.residency(focus: run.focus)
        _ = try world.recenter(on: run.focus, visible: input.visible, priorities: input.priorities)
        return try StreamedRun(restoring: run.start, world: world, character: run.character, vitals: run.vitals,
                               usedSanctuaries: run.usedSanctuaries, gold: run.gold,
                               killed: run.creaturePopulation.killed)
    }

    /// Steps `ticks` ticks of neutral input, casting and ticking the wand each
    /// time. A dead run steps too and stays dead. Returns true when the run
    /// stopped because its tick counter is full.
    @discardableResult
    static func step(_ run: inout StreamedRun, wand: inout WandController, camera: inout StreamedRunCamera,
                     ticks: Int = StreamedSaveCase.ticks) throws -> Bool {
        for _ in 0..<ticks {
            let tick = run.currentTick
            let dead = run.vitals.outcome == .died
            var calls = 0
            do {
                try run.advance(horizontal: 0, jump: false) { focus in
                    calls += 1
                    return camera.residency(focus: focus)
                }
            } catch SimulationError.tickOverflow where tick == .max {
                guard run.currentTick == tick else { throw Failure(description: "a full tick counter moved") }
                return true
            }
            guard calls == 1 else { throw Failure(description: "residency asked \(calls) times in a step") }
            guard run.currentTick == tick + 1 else { throw Failure(description: "tick did not rise by one") }
            guard !dead || run.vitals.outcome == .died else { throw Failure(description: "a dead run revived") }
            _ = wand.tryStartCast()
            _ = wand.tick()
        }
        return false
    }

    private static func checkReencodes(_ run: StreamedRun, wand: WandController, to bytes: [UInt8]) throws {
        let encoded = try StreamedRunCodec().encodeWithSectionOffsets(run, wands: wand)
        guard encoded.bytes != bytes else { return }
        let expected = try withoutGeneratedContent(bytes, resident: encoded.offsets[.resident]!,
                                                   generator: run.world.generator)
        guard encoded.bytes == expected else {
            throw Failure(description: "re-encoding differs from the \(bytes.count) input bytes")
        }
    }

    /// An accepted `input` with the content of every unflagged resident chunk
    /// that equals generated terrain left out, as encoding writes it.
    private static func withoutGeneratedContent(_ input: [UInt8], resident: Int,
                                                generator: StreamedWorldGenerator) throws -> [UInt8] {
        func value(_ offset: Int, _ width: Int) -> Int {
            Int(StreamedSaveFieldWalker.value(of: input, at: offset, width: width))
        }
        var result = Array(input[..<(resident + 4)])
        var offset = resident + 4
        for _ in 0..<value(resident, 4) {
            let position = ChunkPosition(x: Int(Int32(truncatingIfNeeded: value(offset, 4))),
                                         y: Int(Int32(truncatingIfNeeded: value(offset + 4, 4))))
            let flagged = input[offset + 8] == 1
            var end = offset + 10
            if input[offset + 9] == 1 {
                end += SimulationGrid.cellCount
                end += 2 + value(end, 2) * StreamedRunCodec.thermalEntryByteCount
                end += 2 + value(end, 2) * StreamedRunCodec.motionEntryByteCount
                var reader = StreamedRunSaveReader(bytes: Array(input[(offset + 10)..<end]))
                let ambients = generator.tileAmbients(of: position)
                if !flagged, try reader.content(at: position, tileAmbients: ambients) == generator.simulationChunkContent(at: position) {
                    result += input[offset..<(offset + 9)]
                    result.append(0)
                    offset = end
                    continue
                }
            }
            result += input[offset..<end]
            offset = end
        }
        return result + input[offset...]
    }
}
