#if os(iOS)
import UIKit

public extension TouchInput {
    /// Translates a UIKit touch; nil for phases the adapter ignores
    /// (stationary and the pointer-region phases). The id is the touch
    /// object's identity, which UIKit keeps for the whole touch. The point is
    /// in `view`'s bounds space, relative to its bounds origin.
    @MainActor init?(_ touch: UITouch, in view: UIView) {
        let location = touch.location(in: view)
        let point = CGPoint(x: location.x - view.bounds.origin.x, y: location.y - view.bounds.origin.y)
        let id = Int(bitPattern: ObjectIdentifier(touch))
        switch touch.phase {
        case .began:
            self = .began(id: id, at: point)
        case .moved:
            self = .moved(id: id, at: point)
        case .ended:
            self = .ended(id: id, at: point)
        case .cancelled:
            self = .cancelled(id: id)
        default:
            return nil
        }
    }
}
#endif
