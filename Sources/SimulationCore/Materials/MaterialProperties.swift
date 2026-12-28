/// One material's row in `MaterialCatalog`: plain values only, no class
/// references and no strings built at run time.
struct MaterialProperties: Sendable {
    /// Flags read by character collision, digging, explosions and contact audio.
    struct Tags: OptionSet, Sendable {
        let rawValue: UInt8

        /// Blocks a character's body.
        static let blocksCharacter = Tags(rawValue: 1 << 0)
        /// Traversed by a burrowing creature without excavating.
        static let passThrough = Tags(rawValue: 1 << 1)
        /// Never destroyed by paint, dig or explosion.
        static let indestructible = Tags(rawValue: 1 << 2)
        /// Its actions can produce a material-contact event.
        static let contactActor = Tags(rawValue: 1 << 3)
        /// Carries a burning thermal state for contact audio.
        static let canBurn = Tags(rawValue: 1 << 4)
    }

    /// Ignition and burnout of a flammable material.
    struct Combustion: Equatable, Sendable {
        /// Heat at which the material starts burning.
        let ignitionThreshold: UInt16
        /// Burning turns before the material burns out.
        let burnoutAge: UInt16
    }

    /// Vertical motion of a material that carries velocity.
    struct MotionProfile: Equatable, Sendable {
        /// The raw value is the sign of the y step.
        enum Gravity: Int, Sendable {
            case down = -1
            case up = 1
        }

        let gravity: Gravity
        /// Largest speed gravity reaches, in Q8 cells per tick (a magnitude).
        let terminalSpeedQ8: UInt16
        /// Cells crossed per tick at most; never above `PhasedChunkTable.maximumReach`.
        let maximumStepsPerTick: Int

        /// Terminal velocity, signed towards gravity.
        var terminalVelocityQ8: Int32 { Int32(gravity.rawValue) * Int32(terminalSpeedQ8) }

        /// Velocities a stored cell may hold: zero to terminal on the gravity side.
        var velocityRangeQ8: ClosedRange<Int32> {
            switch gravity {
            case .down: return terminalVelocityQ8...0
            case .up: return 0...terminalVelocityQ8
            }
        }

        /// Limits speed on the gravity side only; the other side is left as it is.
        func limitedToTerminal(_ velocityQ8: Int32) -> Int32 {
            switch gravity {
            case .down: return max(velocityQ8, terminalVelocityQ8)
            case .up: return min(velocityQ8, terminalVelocityQ8)
            }
        }
    }

    /// Shared behavior instance that steps this material's cells.
    let stepper: MaterialStepper
    let phase: MaterialPhase
    /// Blast resistance and dig cost: higher is harder; 0 is never targeted.
    let hardness: UInt8
    /// Declared relative weight; sinking rules still live in the steppers.
    let density: UInt8
    let tags: Tags
    /// Canonical asset name (audio keys).
    let assetName: StaticString
    /// Non-nil exactly for flammable materials.
    var combustion: Combustion? = nil
    /// Non-nil exactly for materials that carry vertical motion state.
    var motion: MotionProfile? = nil
    /// One of the `Corrodibility` values.
    var corrodibility: UInt8 = Corrodibility.acidProof
    /// Processed turns per movement (slime moves every third turn).
    var viscosity: UInt8 = 1
    /// Percent chance a destroyed cell becomes fire in an explosion.
    var blastFireChance: UInt8 = 0
    /// Percent chance a destroyed cell becomes steam when it does not become fire.
    var blastSteamChance: UInt8 = 0
    /// Heat above which a neighboring heat source melts the material.
    var meltPoint: UInt16? = nil
    /// Declared; no stepper reads it.
    var freezePoint: UInt16? = nil
    /// Declared; no stepper reads it.
    var boilPoint: UInt16? = nil
    /// Heat below which the material condenses.
    var condensationPoint: UInt16? = nil
    /// Declared; no stepper reads it.
    var solubility: UInt8 = 0
    /// Declared; no stepper reads it.
    var conductivity: UInt8 = 0
    /// Declared; no stepper reads it.
    var stainEffect: UInt8 = 0

    var isFlammable: Bool { combustion != nil }

    /// Chances in 256 that one acid turn dissolves a hardness-scaled cell.
    var acidDissolveChance: Int { max(1, 100 - Int(hardness)) }
}

extension MaterialProperties {
    /// Values of `corrodibility`: how acid dissolves a neighboring cell.
    enum Corrodibility {
        static let acidProof: UInt8 = 0
        /// Dissolves only for acid in a column whose x is a multiple of 4.
        static let columnGated: UInt8 = 1
        /// Dissolves in any column when the turn's 8-bit roll is below
        /// `acidDissolveChance`.
        static let hardnessScaled: UInt8 = 2
    }
}
