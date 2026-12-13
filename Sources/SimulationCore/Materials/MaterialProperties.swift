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
    /// Non-zero for materials acid dissolves.
    var corrodibility: UInt8 = 0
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
}
