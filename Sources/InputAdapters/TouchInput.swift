import Foundation

/// One touch event, free of any windowing type. Points are view-local, with the
/// origin at the top left and y growing downward, in the space the adapter's
/// `cellResolver` expects; the adapter only compares them and passes them to it.
/// `id` identifies one finger from `began` until `ended` or `cancelled`.
public enum TouchInput: Sendable, Equatable {
    case began(id: Int, at: CGPoint)
    case moved(id: Int, at: CGPoint)
    case ended(id: Int, at: CGPoint)
    case cancelled(id: Int)
}
