#if os(iOS)
import UIKit
import GamePresentation

/// Converts `AccessibilityElementSpec` values into `UIAccessibilityElement`
/// instances for the Metal HUD overlay. Rebuilds only when the spec signature
/// changes.
final class MetalAccessibilityOverlay {
    private var lastSignature: [AccessibilityElementSpec]?

    /// Clears the cached signature so the next `update` rebuilds unconditionally.
    func invalidate() {
        lastSignature = nil
    }

    /// Builds accessibility elements for the given specs. Returns nil when the
    /// specs are unchanged from the previous call (no rebuild needed).
    func update(specs: [AccessibilityElementSpec], in view: UIView) -> [UIAccessibilityElement]? {
        if specs == lastSignature {
            return nil
        }
        lastSignature = specs

        return specs.map { spec in
            let element = UIAccessibilityElement(accessibilityContainer: view)
            element.accessibilityFrame = view.convert(
                CGRect(
                    x: spec.rect.x,
                    y: spec.rect.y,
                    width: spec.rect.width,
                    height: spec.rect.height
                ),
                to: nil
            )
            element.accessibilityLabel = spec.label
            element.accessibilityHint = spec.hint
            element.accessibilityValue = spec.value
            switch spec.traits {
            case .button:
                element.accessibilityTraits = .button
            case .staticText:
                element.accessibilityTraits = .staticText
            }
            return element
        }
    }
}
#endif