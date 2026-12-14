/// Something a binding can drive. Digital actions are pressed or released;
/// analog actions carry an axis value.
public enum InputAction: String, CaseIterable, Codable, CodingKeyRepresentable, Sendable, Hashable {
    case moveLeft
    case moveRight
    case jump
    case paint
    case cast
    case collectFluid
    case pourFluid
    case throwFlask
    case wandNext
    case wandPrevious
    case brushRadiusUp
    case brushRadiusDown
    case restart
    case newRun
    case pause
    case toggleMap
    case toggleInventory
    case toggleCrafting
    case moveHorizontal
    case aimHorizontal
    case aimVertical

    public var isAnalog: Bool {
        switch self {
        case .moveHorizontal, .aimHorizontal, .aimVertical:
            true
        case .moveLeft, .moveRight, .jump, .paint, .cast, .collectFluid, .pourFluid, .throwFlask,
             .wandNext, .wandPrevious, .brushRadiusUp, .brushRadiusDown, .restart, .newRun, .pause,
             .toggleMap, .toggleInventory, .toggleCrafting:
            false
        }
    }
}
