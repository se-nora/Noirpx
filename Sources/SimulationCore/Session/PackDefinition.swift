/// Pack/group spawning definition.
internal struct PackDefinition: Equatable, Sendable {
    let minSize: Int
    let maxSize: Int
    let spacing: Int
    let cohesion: Double
}