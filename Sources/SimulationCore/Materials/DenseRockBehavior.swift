import Foundation

/// Hard volcanic basement — inert static material with high hardness.
final class DenseRockBehavior: MaterialBehavior, @unchecked Sendable {
    override var acts: Bool { false }
    override var usesDirection: Bool { false }
}