// The shared instances are final, stateless subclasses. Keep the hierarchy immutable:
// resident workers invoke these definitions concurrently, and per-cell state lives in the world.
class MaterialBehavior: @unchecked Sendable {
    static let empty = EmptyBehavior()
    static let solid = SolidBehavior()
    static let sand = SandBehavior()
    static let water = WaterBehavior()
    static let fire = FireBehavior()
    static let pitch = PitchBehavior()
    static let oil = OilBehavior()
    static let steam = SteamBehavior()
    static let lava = LavaBehavior()
    static let acid = AcidBehavior()
    static let blood = BloodBehavior()
    static let slime = SlimeBehavior()
    static let ice = IceBehavior()
    static let gunpowder = GunpowderBehavior()
    static let gold = GoldBehavior()
    static let magicLiquid = MagicLiquidBehavior()
    static let sanctuaryWall = SanctuaryWallBehavior()
    static let corpse = CorpseBehavior()
    static let bone = BoneBehavior()
    static let ash = AshBehavior()

    static func forMaterial(_ material: Material) -> MaterialBehavior {
        switch material {
        case .empty: return empty
        case .solid: return solid
        case .sand: return sand
        case .water: return water
        case .fire: return fire
        case .pitch: return pitch
        case .oil: return oil
        case .steam: return steam
        case .lava: return lava
        case .acid: return acid
        case .blood: return blood
        case .slime: return slime
        case .ice: return ice
        case .gunpowder: return gunpowder
        case .gold: return gold
        case .magicLiquid: return magicLiquid
        case .sanctuaryWall: return sanctuaryWall
        case .crystal: return sanctuaryWall
        case .corpse: return corpse
        case .bone: return bone
        case .ash: return ash
        }
    }

    // MARK: - Static dispatch (allocation-free tick loop)

    /// Returns `acts` for `material` without going through a shared instance lookup.
    static func acts(for material: Material) -> Bool {
        switch material {
        case .empty: return false
        case .solid: return false
        case .sand: return sand.acts
        case .water: return water.acts
        case .fire: return fire.acts
        case .pitch: return pitch.acts
        case .oil: return oil.acts
        case .steam: return steam.acts
        case .lava: return lava.acts
        case .acid: return acid.acts
        case .blood: return blood.acts
        case .slime: return slime.acts
        case .ice: return ice.acts
        case .gunpowder: return gunpowder.acts
        case .gold: return gold.acts
        case .magicLiquid: return magicLiquid.acts
        case .sanctuaryWall: return sanctuaryWall.acts
        case .crystal: return sanctuaryWall.acts
        case .corpse: return corpse.acts
        case .bone: return bone.acts
        case .ash: return ash.acts
        }
    }

    /// Returns `usesDirection` for `material` without going through a shared instance lookup.
    static func usesDirection(for material: Material) -> Bool {
        switch material {
        case .empty: return false
        case .solid: return false
        case .sand: return sand.usesDirection
        case .water: return water.usesDirection
        case .fire: return fire.usesDirection
        case .pitch: return pitch.usesDirection
        case .oil: return oil.usesDirection
        case .steam: return steam.usesDirection
        case .lava: return lava.usesDirection
        case .acid: return acid.usesDirection
        case .blood: return blood.usesDirection
        case .slime: return slime.usesDirection
        case .ice: return ice.usesDirection
        case .gunpowder: return gunpowder.usesDirection
        case .gold: return gold.usesDirection
        case .magicLiquid: return magicLiquid.usesDirection
        case .sanctuaryWall: return sanctuaryWall.usesDirection
        case .crystal: return sanctuaryWall.usesDirection
        case .corpse: return corpse.usesDirection
        case .bone: return bone.usesDirection
        case .ash: return ash.usesDirection
        }
    }

    /// Static dispatch for `destinations(source:direction:canVisit:material:)`.
    static func destinations(
        for material: Material,
        source: CellPosition,
        direction: Int,
        canVisit: (CellPosition) -> Bool,
        materialAt: (CellPosition) -> Material,
        rng: () -> Bool = { false }
    ) -> [CellPosition] {
        switch material {
        case .empty: return []
        case .solid: return []
        case .sand: return sand.destinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .water: return water.destinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .fire: return fire.destinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .pitch: return pitch.destinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .oil: return oil.destinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .steam: return steam.destinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .lava: return lava.destinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .acid: return acid.destinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .blood: return blood.destinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .slime: return slime.destinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .ice: return ice.destinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .gunpowder: return gunpowder.destinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .gold: return gold.destinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .magicLiquid: return magicLiquid.destinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .sanctuaryWall: return sanctuaryWall.destinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .crystal: return sanctuaryWall.destinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .corpse: return corpse.destinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .bone: return bone.destinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .ash: return ash.destinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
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
        switch material {
        case .empty: return []
        case .solid: return []
        case .sand: return sand.secondaryDestinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .water: return water.secondaryDestinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .fire: return fire.secondaryDestinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .pitch: return pitch.secondaryDestinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .oil: return oil.secondaryDestinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .steam: return steam.secondaryDestinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .lava: return lava.secondaryDestinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .acid: return acid.secondaryDestinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .blood: return blood.secondaryDestinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .slime: return slime.secondaryDestinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .ice: return ice.secondaryDestinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .gunpowder: return gunpowder.secondaryDestinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .gold: return gold.secondaryDestinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .magicLiquid: return magicLiquid.secondaryDestinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .sanctuaryWall: return sanctuaryWall.secondaryDestinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .crystal: return sanctuaryWall.secondaryDestinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .corpse: return corpse.secondaryDestinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .bone: return bone.secondaryDestinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
        case .ash: return ash.secondaryDestinations(source: source, direction: direction, canVisit: canVisit, material: materialAt, rng: rng)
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
        rng: () -> Bool = { false }
    ) -> MaterialAction {
        switch material {
        case .empty: return MaterialAction()
        case .solid: return MaterialAction()
        case .sand: return sand.resolve(source: source, current: current, destinations: destinations, direction: direction, maximumY: maximumY, canVisit: canVisit, material: materialAt, moved: moved, secondary: secondary, thermal: thermal, rng: rng)
        case .water: return water.resolve(source: source, current: current, destinations: destinations, direction: direction, maximumY: maximumY, canVisit: canVisit, material: materialAt, moved: moved, secondary: secondary, thermal: thermal, rng: rng)
        case .fire: return fire.resolve(source: source, current: current, destinations: destinations, direction: direction, maximumY: maximumY, canVisit: canVisit, material: materialAt, moved: moved, secondary: secondary, thermal: thermal, rng: rng)
        case .pitch: return pitch.resolve(source: source, current: current, destinations: destinations, direction: direction, maximumY: maximumY, canVisit: canVisit, material: materialAt, moved: moved, secondary: secondary, thermal: thermal, rng: rng)
        case .oil: return oil.resolve(source: source, current: current, destinations: destinations, direction: direction, maximumY: maximumY, canVisit: canVisit, material: materialAt, moved: moved, secondary: secondary, thermal: thermal, rng: rng)
        case .steam: return steam.resolve(source: source, current: current, destinations: destinations, direction: direction, maximumY: maximumY, canVisit: canVisit, material: materialAt, moved: moved, secondary: secondary, thermal: thermal, rng: rng)
        case .lava: return lava.resolve(source: source, current: current, destinations: destinations, direction: direction, maximumY: maximumY, canVisit: canVisit, material: materialAt, moved: moved, secondary: secondary, thermal: thermal, rng: rng)
        case .acid: return acid.resolve(source: source, current: current, destinations: destinations, direction: direction, maximumY: maximumY, canVisit: canVisit, material: materialAt, moved: moved, secondary: secondary, thermal: thermal, rng: rng)
        case .blood: return blood.resolve(source: source, current: current, destinations: destinations, direction: direction, maximumY: maximumY, canVisit: canVisit, material: materialAt, moved: moved, secondary: secondary, thermal: thermal, rng: rng)
        case .slime: return slime.resolve(source: source, current: current, destinations: destinations, direction: direction, maximumY: maximumY, canVisit: canVisit, material: materialAt, moved: moved, secondary: secondary, thermal: thermal, rng: rng)
        case .ice: return ice.resolve(source: source, current: current, destinations: destinations, direction: direction, maximumY: maximumY, canVisit: canVisit, material: materialAt, moved: moved, secondary: secondary, thermal: thermal, rng: rng)
        case .gunpowder: return gunpowder.resolve(source: source, current: current, destinations: destinations, direction: direction, maximumY: maximumY, canVisit: canVisit, material: materialAt, moved: moved, secondary: secondary, thermal: thermal, rng: rng)
        case .gold: return gold.resolve(source: source, current: current, destinations: destinations, direction: direction, maximumY: maximumY, canVisit: canVisit, material: materialAt, moved: moved, secondary: secondary, thermal: thermal, rng: rng)
        case .magicLiquid: return magicLiquid.resolve(source: source, current: current, destinations: destinations, direction: direction, maximumY: maximumY, canVisit: canVisit, material: materialAt, moved: moved, secondary: secondary, thermal: thermal, rng: rng)
        case .sanctuaryWall: return sanctuaryWall.resolve(source: source, current: current, destinations: destinations, direction: direction, maximumY: maximumY, canVisit: canVisit, material: materialAt, moved: moved, secondary: secondary, thermal: thermal, rng: rng)
        case .crystal: return sanctuaryWall.resolve(source: source, current: current, destinations: destinations, direction: direction, maximumY: maximumY, canVisit: canVisit, material: materialAt, moved: moved, secondary: secondary, thermal: thermal, rng: rng)
        case .corpse: return corpse.resolve(source: source, current: current, destinations: destinations, direction: direction, maximumY: maximumY, canVisit: canVisit, material: materialAt, moved: moved, secondary: secondary, thermal: thermal, rng: rng)
        case .bone: return bone.resolve(source: source, current: current, destinations: destinations, direction: direction, maximumY: maximumY, canVisit: canVisit, material: materialAt, moved: moved, secondary: secondary, thermal: thermal, rng: rng)
        case .ash: return ash.resolve(source: source, current: current, destinations: destinations, direction: direction, maximumY: maximumY, canVisit: canVisit, material: materialAt, moved: moved, secondary: secondary, thermal: thermal, rng: rng)
        }
    }

    var acts: Bool { false }
    var usesDirection: Bool { false }
    /// Powders slide diagonally without requiring the side cell to be empty;
    /// liquids and other movers keep the side-empty rule.
    var isPowder: Bool { false }
    var ignitionThreshold: UInt16? { nil }
    /// Blast resistance: higher = harder to destroy. 0 means never targeted.
    var hardness: Int { 0 }

    // MARK: - Initial thermal state

    /// Which simulation is placing a fresh cell and asking for its initial
    /// thermal state. Kept internal to SimulationCore; renderer and
    /// presentation never see it.
    enum ThermalSeedMode {
        /// `Simulation` (fixed-tick, digest-pinned replay).
        case deterministic
        /// `ResidentSimulation` (parallel resident world).
        case resident
    }

    /// Initial thermal state for a freshly placed cell of this material.
    /// Default is `.zero` (cold, not burning). Override per material so a
    /// material's initial heat/flags live in exactly one file — its behavior
    /// file.
    ///
    /// - Note: Only applied when the caller passes the default `.zero` thermal
    ///   state; an explicit thermal value always wins.
    func initialThermalState(mode: ThermalSeedMode) -> ThermalCellState { .zero }

    func heated(_ state: ThermalCellState, amount: UInt16) -> ThermalCellState {
        guard let threshold = ignitionThreshold, !state.isBurning else { return state }
        var result = state
        let (heat, overflow) = state.heat.addingReportingOverflow(amount)
        result.heat = overflow ? .max : heat
        if result.heat >= threshold {
            result.isBurning = true
            result.burnElapsed = 0
        }
        return result
    }

    func receiveHeat(at target: CellPosition, state: ThermalCellState, amount: UInt16,
                     canVisit: (CellPosition) -> Bool,
                     material: (CellPosition) -> Material) -> MaterialAction {
        MaterialAction(moved: [target], thermalWrites: [(target, heated(state, amount: amount))])
    }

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

    func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                 direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                 material: (CellPosition) -> Material,
                 moved: MovedTracker,
                 secondary: [CellPosition] = [],
                 thermal: (CellPosition) -> ThermalCellState = { _ in .zero },
                 rng: () -> Bool = { false }) -> MaterialAction {
        MaterialAction()
    }
}