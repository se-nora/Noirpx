/// Which shared `MaterialBehavior` instance steps a material's cells. Several
/// materials may share one stepper (see the stepper-sharing rule in
/// `MaterialCatalog`).
enum MaterialStepper: UInt8, CaseIterable, Sendable {
    case empty
    case solid
    case sand
    case water
    case fire
    case pitch
    case oil
    case steam
    case lava
    case acid
    case blood
    case slime
    case ice
    case gunpowder
    case gold
    case magicLiquid
    case sanctuaryWall
    case corpse
    case bone
    case ash
    case topsoil
    case sandstone
    case denseRock
    case volcanicRock
    case permafrost
    case coal
    case wood
    case metal
    case glass
}
