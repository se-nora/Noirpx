/// Equatable wrapper for flask content entries.
public struct FlaskContentEntry: Equatable, Sendable {
    public let material: Material
    public let count: Int

    public init(material: Material, count: Int) {
        self.material = material
        self.count = count
    }
}
