/// One cell of a dead creature's remains: where it is painted and with what.
public struct RemainsCell: Equatable, Sendable {
    public let position: CellPosition
    public let material: Material

    public init(position: CellPosition, material: Material) {
        self.position = position
        self.material = material
    }
}
