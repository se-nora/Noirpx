#if os(iOS)
import UIKit
import GamePresentation

/// One VoiceOver element of the Metal HUD overlay. Adjustable elements step
/// their slider through `dispatch` on VoiceOver increment and decrement.
final class HUDAccessibilityElement: UIAccessibilityElement {
    private(set) var spec: AccessibilityElementSpec
    var dispatch: (DisplayActionTag) -> Bool
    private weak var view: UIView?

    init(spec: AccessibilityElementSpec, in view: UIView, dispatch: @escaping (DisplayActionTag) -> Bool) {
        self.spec = spec
        self.dispatch = dispatch
        super.init(accessibilityContainer: view)
        apply(spec, in: view)
    }

    /// Copies `spec` onto the element: frame, label, hint, value and traits.
    func apply(_ spec: AccessibilityElementSpec, in view: UIView) {
        self.spec = spec
        self.view = view
        accessibilityFrame = view.convert(
            CGRect(
                x: spec.rect.x,
                y: spec.rect.y,
                width: spec.rect.width,
                height: spec.rect.height
            ),
            to: nil
        )
        accessibilityLabel = spec.label
        accessibilityHint = spec.hint
        accessibilityValue = spec.value
        switch spec.traits {
        case .button:
            accessibilityTraits = .button
        case .staticText:
            accessibilityTraits = .staticText
        case .adjustable:
            accessibilityTraits = .adjustable
        }
    }

    override func accessibilityIncrement() {
        step(.increment)
    }

    override func accessibilityDecrement() {
        step(.decrement)
    }

    private func step(_ adjustment: AccessibilityAdjustment) {
        guard let view, let (next, tag) = spec.adjusted(adjustment), dispatch(tag) else { return }
        apply(next, in: view)
    }
}

/// Converts `AccessibilityElementSpec` values into `UIAccessibilityElement`
/// instances for the Metal HUD overlay. Rebuilds only when the spec signature
/// changes; a change of value alone updates the existing elements in place.
final class MetalAccessibilityOverlay {
    private var elementSet = AccessibilityElementSet<HUDAccessibilityElement>()

    /// Forgets the cached specs so the next `update` rebuilds unconditionally.
    func invalidate() {
        elementSet.invalidate()
    }

    /// Brings the accessibility elements in line with the given specs. Returns
    /// the new elements only when they were rebuilt; nil when the specs are
    /// unchanged or the existing elements were updated in place.
    func update(
        specs: [AccessibilityElementSpec],
        in view: UIView,
        dispatch: @escaping (DisplayActionTag) -> Bool
    ) -> [UIAccessibilityElement]? {
        let reconciliation = elementSet.update(
            specs: specs,
            make: { HUDAccessibilityElement(spec: $0, in: view, dispatch: dispatch) },
            apply: { element, spec in
                element.dispatch = dispatch
                element.apply(spec, in: view)
            }
        )
        switch reconciliation {
        case .rebuild:
            return elementSet.elements
        case .unchanged, .updateInPlace:
            return nil
        }
    }
}
#endif
