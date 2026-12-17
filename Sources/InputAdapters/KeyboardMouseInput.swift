#if os(macOS)
import Foundation

/// One keyboard or mouse event, free of any windowing type. Points are in
/// whatever space the adapter's `cellResolver` expects; the adapter never
/// interprets them itself.
public enum KeyboardMouseInput: Sendable, Equatable {
    public enum MouseButton: Sendable, Hashable, CaseIterable {
        case left
        case right
    }

    public struct Modifiers: OptionSet, Sendable, Hashable {
        public let rawValue: UInt8

        public init(rawValue: UInt8) {
            self.rawValue = rawValue
        }

        public static let shift = Modifiers(rawValue: 1 << 0)
        public static let control = Modifiers(rawValue: 1 << 1)
        public static let option = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)
    }

    case keyDown(keyCode: UInt16, isRepeat: Bool, modifiers: Modifiers)
    case keyUp(keyCode: UInt16)
    case mouseDown(MouseButton, at: CGPoint)
    case mouseDragged(MouseButton, at: CGPoint)
    case mouseUp(MouseButton, at: CGPoint)
    case pointerMoved(to: CGPoint)
    case pointerExited
}
#endif
