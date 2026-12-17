#if os(macOS)
import AppKit

public extension KeyboardMouseInput {
    /// Translates an AppKit event; nil for event types the adapter ignores.
    /// Only fields valid for the event's type are read. Points are
    /// `locationInWindow`, in window coordinates.
    @MainActor init?(_ event: NSEvent) {
        switch event.type {
        case .keyDown:
            self = .keyDown(
                keyCode: event.keyCode,
                isRepeat: event.isARepeat,
                modifiers: Modifiers(event.modifierFlags)
            )
        case .keyUp:
            self = .keyUp(keyCode: event.keyCode)
        case .leftMouseDown:
            self = .mouseDown(.left, at: event.locationInWindow)
        case .rightMouseDown:
            self = .mouseDown(.right, at: event.locationInWindow)
        case .leftMouseDragged:
            self = .mouseDragged(.left, at: event.locationInWindow)
        case .rightMouseDragged:
            self = .mouseDragged(.right, at: event.locationInWindow)
        case .leftMouseUp:
            self = .mouseUp(.left, at: event.locationInWindow)
        case .rightMouseUp:
            self = .mouseUp(.right, at: event.locationInWindow)
        case .mouseMoved:
            self = .pointerMoved(to: event.locationInWindow)
        case .mouseExited:
            self = .pointerExited
        default:
            return nil
        }
    }
}

private extension KeyboardMouseInput.Modifiers {
    /// Shift, control, option and command only; `.function` and `.numericPad`
    /// (set on arrow keys) and the rest never count.
    init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.control) { insert(.control) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.command) { insert(.command) }
    }
}
#endif
