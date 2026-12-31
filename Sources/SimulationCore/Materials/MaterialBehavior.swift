// The shared instances are final, stateless subclasses. Keep the hierarchy immutable:
// phased workers invoke these definitions concurrently, and per-cell state lives in the world.
class MaterialBehavior: @unchecked Sendable {
    static let empty = EmptyBehavior(material: .empty)
    static let solid = SolidBehavior(material: .solid)
    static let sand = SandBehavior(material: .sand)
    static let water = WaterBehavior(material: .water)
    static let fire = FireBehavior(material: .fire)
    static let pitch = PitchBehavior(material: .pitch)
    static let oil = OilBehavior(material: .oil)
    static let steam = SteamBehavior(material: .steam)
    static let lava = LavaBehavior(material: .lava)
    static let acid = AcidBehavior(material: .acid)
    static let blood = BloodBehavior(material: .blood)
    static let slime = SlimeBehavior(material: .slime)
    static let ice = IceBehavior(material: .ice)
    static let gunpowder = GunpowderBehavior(material: .gunpowder)
    static let gold = GoldBehavior(material: .gold)
    static let magicLiquid = MagicLiquidBehavior(material: .magicLiquid)
    static let sanctuaryWall = SanctuaryWallBehavior(material: .sanctuaryWall)
    static let corpse = CorpseBehavior(material: .corpse)
    static let bone = BoneBehavior(material: .bone)
    static let ash = AshBehavior(material: .ash)
    static let topsoil = TopsoilBehavior(material: .topsoil)
    static let sandstone = SandstoneBehavior(material: .sandstone)
    static let denseRock = DenseRockBehavior(material: .denseRock)
    static let volcanicRock = VolcanicRockBehavior(material: .volcanicRock)
    static let permafrost = PermafrostBehavior(material: .permafrost)
    static let coal = CoalBehavior(material: .coal)
    static let wood = WoodBehavior(material: .wood)
    static let metal = MetalBehavior(material: .metal)
    static let glass = GlassBehavior(material: .glass)

    /// The material whose `MaterialCatalog` row this instance reads.
    let material: Material

    init(material: Material) {
        self.material = material
    }

    static func forMaterial(_ material: Material) -> MaterialBehavior {
        MaterialCatalog.withBehavior(of: material) { $0 }
    }

    // MARK: - Static dispatch (allocation-free tick loop)

    /// Returns `acts` for `material` without going through a shared instance lookup.
    static func acts(for material: Material) -> Bool {
        MaterialCatalog.withBehavior(of: material) { $0.acts }
    }

    /// Returns `usesDirection` for `material` without going through a shared instance lookup.
    static func usesDirection(for material: Material) -> Bool {
        MaterialCatalog.withBehavior(of: material) { $0.usesDirection }
    }

    /// Static dispatch for `destinations(source:direction:canVisit:material:)`;
    /// empty, without a scan, when the cell may not move this turn.
    static func destinations(
        for material: Material,
        source: CellPosition,
        direction: Int,
        canVisit: (CellPosition) -> Bool,
        materialAt: (CellPosition) -> Material,
        thermal: (CellPosition) -> ThermalCellState,
        rng: () -> Bool = { false }
    ) -> [CellPosition] {
        MaterialCatalog.withBehavior(of: material) {
            guard $0.movesThisTurn(source: source, thermal: thermal) else { return [] }
            return $0.destinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        }
    }

    /// Static dispatch for `secondaryDestinations(source:direction:canVisit:material:)`.
    static func secondaryDestinations(
        for material: Material,
        source: CellPosition,
        direction: Int,
        canVisit: (CellPosition) -> Bool,
        materialAt: (CellPosition) -> Material,
        rng: () -> Bool = { false }
    ) -> [CellPosition] {
        MaterialCatalog.withBehavior(of: material) {
            $0.secondaryDestinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        }
    }

    /// Static dispatch for `resolve(source:current:destinations:direction:maximumY:canVisit:material:moved:secondary:thermal:)`.
    static func resolve(
        for material: Material,
        source: CellPosition,
        current: Material,
        destinations: [CellPosition],
        direction: Int,
        maximumY: Int,
        canVisit: (CellPosition) -> Bool,
        materialAt: (CellPosition) -> Material,
        moved: MovedTracker,
        secondary: [CellPosition],
        thermal: (CellPosition) -> ThermalCellState,
        ambient: Int16,
        rng: () -> Bool = { false }
    ) -> MaterialAction {
        MaterialCatalog.withBehavior(of: material) {
            $0.resolve(source: source, current: current, destinations: destinations, direction: direction, maximumY: maximumY, canVisit: canVisit, material: materialAt, moved: moved, secondary: secondary, thermal: thermal, ambient: ambient, rng: rng)
        }
    }

    var acts: Bool { false }
    var usesDirection: Bool { false }
    /// This instance's row in `MaterialCatalog`.
    final var properties: MaterialProperties { material.properties }
    /// Powders slide diagonally without requiring the side cell to be empty;
    /// liquids and other movers keep the side-empty rule.
    final var isPowder: Bool { properties.phase == .powder }
    final var ignitionThreshold: UInt16? { properties.combustion?.ignitionThreshold }
    /// Blast resistance: higher = harder to destroy. 0 means never targeted.
    final var hardness: Int { Int(properties.hardness) }

    // MARK: - Initial thermal state

    /// Thermal state of a freshly placed cell of this material where the
    /// surroundings have the temperature `ambient`: see `ThermalProperties.startState`.
    ///
    /// - Note: Only applied when the caller names no thermal state (nil); an
    ///   explicit value, `.zero` included, is stored as it is.
    final func initialThermalState(ambient: Int16) -> ThermalCellState {
        properties.thermal.startState(ambient: ambient)
    }

    /// Exclusive upper bound of `ThermalCellState.turnCount` in a cell of this
    /// material: 1 (the count stays 0) unless the material counts its turns.
    /// Saves reject a count at or above it.
    var turnCountLimit: UInt8 { 1 }

    /// The cell after it was offered `energy`, lit when that reaches its
    /// ignition point. Unchanged when it is not flammable or already burning. It
    /// takes no more than its temperature can hold.
    func heated(_ state: ThermalCellState, energy: Int) -> ThermalCellState {
        guard let threshold = ignitionThreshold, !state.isBurning else { return state }
        let room = Int(properties.thermal.heatCapacity) * Int(Int16.max)
            - ContactHeat.storedEnergy(of: material, state: state)
        guard let outcome = ContactHeat.adding(max(0, min(energy, room)), to: material, state: state) else {
            return state
        }
        var result = outcome.state
        if ContactHeat.ignites(material, state: result, threshold: threshold) {
            result.isBurning = true
            result.burnElapsed = 0
        }
        return result
    }

    /// What `energy` offered to the flammable cell at `target` does, and the
    /// energy its giver owes for it. A flame's gift is free: it ignores the cost.
    func receiveHeat(at target: CellPosition, state: ThermalCellState, energy: Int,
                     canVisit: (CellPosition) -> Bool,
                     material: (CellPosition) -> Material,
                     thermal: (CellPosition) -> ThermalCellState) -> (action: MaterialAction, cost: Int) {
        let warmed = heated(state, energy: energy)
        let cost = ContactHeat.storedEnergy(of: self.material, state: warmed)
            - ContactHeat.storedEnergy(of: self.material, state: state)
        return (MaterialAction(moved: [target], thermalWrites: [(target, warmed)]), cost)
    }

    /// Whether this cell may move this turn; false skips the candidate scan.
    func movesThisTurn(source: CellPosition, thermal: (CellPosition) -> ThermalCellState) -> Bool { true }

    func destinations(source: CellPosition, direction: Int,
                      canVisit: (CellPosition) -> Bool,
                      material: (CellPosition) -> Material,
                      rng: () -> Bool = { false }) -> [CellPosition] {
        []
    }

    func secondaryDestinations(source: CellPosition, direction: Int,
                               canVisit: (CellPosition) -> Bool,
                               material: (CellPosition) -> Material,
                               rng: () -> Bool = { false }) -> [CellPosition] {
        []
    }

    /// The turn of the cell at `source`. `ambient` is the temperature of the
    /// surroundings there.
    func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                 direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                 material: (CellPosition) -> Material,
                 moved: MovedTracker,
                 secondary: [CellPosition] = [],
                 thermal: (CellPosition) -> ThermalCellState = { _ in .zero },
                 ambient: Int16 = 0,
                 rng: () -> Bool = { false }) -> MaterialAction {
        MaterialAction()
    }
}
