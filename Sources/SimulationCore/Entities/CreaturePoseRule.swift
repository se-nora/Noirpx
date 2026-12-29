/// How a joint finds its place once its parent has one.
enum CreaturePoseRule: Equatable, Sendable {
    case root
    /// Turns with the trunk; `order` counts from 1 at the root.
    case spine(order: Int)
    case head, jaw, spitter
    /// Fixed to the head or to the trunk part of that order.
    case onHead
    case onBody(order: Int)
    case feeler(order: Int)
    case tail(order: Int)
    case fin(index: Int)
    /// `outward` is the side it points to: 1 forward, -1 backward.
    case wing(outward: Int, order: Int)
    case arm(outward: Int, isFar: Bool, order: Int)
    case staff(outward: Int)
    /// Solves the knee and the foot, which is the next joint.
    case knee(CreatureLeg)
    case foot
    case segment
}
