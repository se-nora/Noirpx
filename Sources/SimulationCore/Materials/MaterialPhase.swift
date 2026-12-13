/// Matter state of a material row in `MaterialCatalog`. `isPowder` reads it;
/// the other cases document the row.
enum MaterialPhase: UInt8, Sendable {
    case empty
    case `static`
    case powder
    case liquid
    case gas
    case energy
}
