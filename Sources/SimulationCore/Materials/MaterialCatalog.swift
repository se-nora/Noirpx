/// The one table of material properties and the one map from a material to
/// the behavior instance that steps it.
///
/// Stepper-sharing rule: a row may name another material's stepper only when
/// its phase, hardness, combustion, viscosity, meltPoint and condensationPoint
/// equal that home row's, because steppers read those through
/// `self.properties`. Steppers never read tags, density, assetName or blast
/// chances from `self.properties`.
enum MaterialCatalog {
    @inline(__always)
    static func properties(of material: Material) -> MaterialProperties {
        switch material {
        case .empty:
            return MaterialProperties(
                stepper: .empty, phase: .empty, hardness: 0, density: 0, tags: [],
                assetName: "empty")
        case .solid:
            return MaterialProperties(
                stepper: .solid, phase: .static, hardness: 90, density: 100,
                tags: [.blocksCharacter], assetName: "rock",
                corrodibility: 1, blastFireChance: 10)
        case .sand:
            return MaterialProperties(
                stepper: .sand, phase: .powder, hardness: 30, density: 50,
                tags: [.blocksCharacter], assetName: "sand",
                motion: .init(gravity: .down, terminalSpeedQ8: 512, maximumStepsPerTick: 2),
                corrodibility: 1, blastFireChance: 30)
        case .water:
            return MaterialProperties(
                stepper: .water, phase: .liquid, hardness: 5, density: 30, tags: [],
                assetName: "water",
                motion: .init(gravity: .down, terminalSpeedQ8: 768, maximumStepsPerTick: 3),
                blastSteamChance: 40)
        case .fire:
            return MaterialProperties(
                stepper: .fire, phase: .energy, hardness: 0, density: 0,
                tags: [.passThrough, .contactActor], assetName: "fire")
        case .pitch:
            return MaterialProperties(
                stepper: .pitch, phase: .static, hardness: 10, density: 80,
                tags: [.blocksCharacter, .contactActor, .canBurn], assetName: "pitch",
                combustion: .init(ignitionThreshold: 100, burnoutAge: 64),
                blastFireChance: 30)
        case .oil:
            return MaterialProperties(
                stepper: .oil, phase: .liquid, hardness: 5, density: 20,
                tags: [.contactActor, .canBurn], assetName: "oil",
                combustion: .init(ignitionThreshold: 80, burnoutAge: 48),
                blastFireChance: 30)
        case .steam:
            return MaterialProperties(
                stepper: .steam, phase: .gas, hardness: 0, density: 1,
                tags: [.passThrough], assetName: "steam",
                motion: .init(gravity: .up, terminalSpeedQ8: 1024, maximumStepsPerTick: 4),
                condensationPoint: 50)
        case .lava:
            return MaterialProperties(
                stepper: .lava, phase: .liquid, hardness: 20, density: 60,
                tags: [.contactActor], assetName: "lava",
                blastFireChance: 20, blastSteamChance: 40)
        case .acid:
            return MaterialProperties(
                stepper: .acid, phase: .liquid, hardness: 15, density: 32,
                tags: [.contactActor], assetName: "acid", blastSteamChance: 40)
        case .blood:
            return MaterialProperties(
                stepper: .blood, phase: .liquid, hardness: 5, density: 20,
                tags: [.contactActor, .canBurn], assetName: "blood",
                combustion: .init(ignitionThreshold: 60, burnoutAge: 24),
                blastFireChance: 30)
        case .slime:
            return MaterialProperties(
                stepper: .slime, phase: .liquid, hardness: 15, density: 35, tags: [],
                assetName: "slime", viscosity: 3, blastFireChance: 30)
        case .ice:
            // Ice falls, but without powder pressure spread, so it is static.
            // Resting ice reads this row many times a tick; a bare tag, unlike
            // an array literal, allocates nothing in a debug build either.
            return MaterialProperties(
                stepper: .ice, phase: .static, hardness: 40, density: 35,
                tags: .blocksCharacter, assetName: "ice",
                blastSteamChance: 40, meltPoint: 50)
        case .gunpowder:
            return MaterialProperties(
                stepper: .gunpowder, phase: .powder, hardness: 5, density: 40,
                tags: [.blocksCharacter], assetName: "gunpowder", blastFireChance: 30)
        case .gold:
            return MaterialProperties(
                stepper: .gold, phase: .powder, hardness: 60, density: 90,
                tags: [.blocksCharacter], assetName: "gold", blastFireChance: 10)
        case .magicLiquid:
            return MaterialProperties(
                stepper: .magicLiquid, phase: .liquid, hardness: 10, density: 30,
                tags: [.contactActor], assetName: "magicLiquid", blastFireChance: 30)
        case .sanctuaryWall:
            return MaterialProperties(
                stepper: .sanctuaryWall, phase: .static, hardness: 255, density: 255,
                tags: [.blocksCharacter, .indestructible], assetName: "sanctuaryWall")
        case .crystal:
            return MaterialProperties(
                stepper: .sanctuaryWall, phase: .static, hardness: 255, density: 100,
                tags: [.blocksCharacter], assetName: "crystal")
        case .corpse:
            return MaterialProperties(
                stepper: .corpse, phase: .powder, hardness: 20, density: 45,
                tags: [.blocksCharacter, .contactActor, .canBurn], assetName: "corpse",
                combustion: .init(ignitionThreshold: 60, burnoutAge: 40),
                corrodibility: 1, blastFireChance: 30)
        case .bone:
            return MaterialProperties(
                stepper: .bone, phase: .powder, hardness: 50, density: 55,
                tags: [.blocksCharacter], assetName: "bone")
        case .ash:
            return MaterialProperties(
                stepper: .ash, phase: .powder, hardness: 5, density: 15,
                tags: [.blocksCharacter], assetName: "ash")
        }
    }

    /// Calls `body` with the behavior instance that steps `material`.
    @inline(__always)
    static func withBehavior<Result>(
        of material: Material, _ body: (MaterialBehavior) -> Result
    ) -> Result {
        withBehavior(stepper: properties(of: material).stepper, body)
    }

    /// Calls `body` with the shared behavior instance of `stepper`.
    @inline(__always)
    static func withBehavior<Result>(
        stepper: MaterialStepper, _ body: (MaterialBehavior) -> Result
    ) -> Result {
        switch stepper {
        case .empty: return body(MaterialBehavior.empty)
        case .solid: return body(MaterialBehavior.solid)
        case .sand: return body(MaterialBehavior.sand)
        case .water: return body(MaterialBehavior.water)
        case .fire: return body(MaterialBehavior.fire)
        case .pitch: return body(MaterialBehavior.pitch)
        case .oil: return body(MaterialBehavior.oil)
        case .steam: return body(MaterialBehavior.steam)
        case .lava: return body(MaterialBehavior.lava)
        case .acid: return body(MaterialBehavior.acid)
        case .blood: return body(MaterialBehavior.blood)
        case .slime: return body(MaterialBehavior.slime)
        case .ice: return body(MaterialBehavior.ice)
        case .gunpowder: return body(MaterialBehavior.gunpowder)
        case .gold: return body(MaterialBehavior.gold)
        case .magicLiquid: return body(MaterialBehavior.magicLiquid)
        case .sanctuaryWall: return body(MaterialBehavior.sanctuaryWall)
        case .corpse: return body(MaterialBehavior.corpse)
        case .bone: return body(MaterialBehavior.bone)
        case .ash: return body(MaterialBehavior.ash)
        }
    }
}

extension Material {
    /// This material's row in `MaterialCatalog`.
    var properties: MaterialProperties { MaterialCatalog.properties(of: self) }
}
