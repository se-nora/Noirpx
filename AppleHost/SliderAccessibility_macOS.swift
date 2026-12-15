#if os(macOS)
import AppKit
import GamePresentation

/// One VoiceOver slider of the Metal HUD on macOS. VoiceOver increment and
/// decrement step the slider through `dispatch`; the element shows the stepped
/// value only when the dispatch was taken.
final class SliderAccessibilityElement: NSAccessibilityElement {
    private(set) var spec: AccessibilityElementSpec
    var dispatch: (DisplayActionTag) -> Bool

    init(spec: AccessibilityElementSpec, frame: NSRect, dispatch: @escaping (DisplayActionTag) -> Bool) {
        self.spec = spec
        self.dispatch = dispatch
        super.init()
        apply(spec, frame: frame)
    }

    /// Copies `spec` onto the element: role, label, help, value and frame.
    /// The value is the progress (0...100) with the "N%" text as description.
    func apply(_ spec: AccessibilityElementSpec, frame: NSRect) {
        self.spec = spec
        setAccessibilityRole(.slider)
        setAccessibilityLabel(spec.label)
        setAccessibilityHelp(spec.hint)
        if case .adjustable(let tag) = spec.traits, let progress = tag.sliderProgress {
            setAccessibilityValue(NSNumber(value: progress))
        }
        setAccessibilityMinValue(NSNumber(value: 0))
        setAccessibilityMaxValue(NSNumber(value: 100))
        setAccessibilityValueDescription(spec.value)
        setAccessibilityFrameInParentSpace(frame)
    }

    override func accessibilityPerformIncrement() -> Bool {
        step(.increment)
    }

    override func accessibilityPerformDecrement() -> Bool {
        step(.decrement)
    }

    private func step(_ adjustment: AccessibilityAdjustment) -> Bool {
        MainActor.assumeIsolated {
            guard let (next, tag) = spec.adjusted(adjustment), dispatch(tag) else { return false }
            apply(next, frame: accessibilityFrameInParentSpace())
            NSAccessibility.post(element: self, notification: .valueChanged)
            return true
        }
    }
}

/// The slider-only accessibility children of the macOS Metal view. Other HUD
/// controls get no element on macOS.
@MainActor
final class SliderAccessibilityOverlay {
    private var elementSet = AccessibilityElementSet<SliderAccessibilityElement>()

    var elements: [SliderAccessibilityElement] { elementSet.elements }

    /// Brings the elements in line with the slider `regions`. With no slider
    /// region the elements are cleared and `state` is not evaluated, so a
    /// frame without sliders costs one filter. Elements are updated in place
    /// while the slider set is unchanged.
    func refresh(
        regions: [HitRegion],
        state: () -> DisplayListState?,
        in view: NSView,
        dispatch: @escaping (DisplayActionTag) -> Bool
    ) {
        let sliders = regions.filter { $0.tag.isSliderDrag }
        guard !sliders.isEmpty, let state = state() else {
            clear(in: view)
            return
        }
        let frame = { (spec: AccessibilityElementSpec) in
            Self.parentFrame(for: spec.rect, bounds: view.bounds, isFlipped: view.isFlipped)
        }
        let reconciliation = elementSet.update(
            specs: HUDAccessibility.elementSpecs(for: sliders, state: state),
            make: { spec in
                let element = SliderAccessibilityElement(spec: spec, frame: frame(spec), dispatch: dispatch)
                element.setAccessibilityParent(view)
                return element
            },
            apply: { element, spec in
                element.dispatch = dispatch
                element.apply(spec, frame: frame(spec))
            }
        )
        if reconciliation == .rebuild {
            NSAccessibility.post(element: view, notification: .layoutChanged)
        }
    }

    private func clear(in view: NSView) {
        guard !elementSet.elements.isEmpty else { return }
        elementSet = AccessibilityElementSet()
        NSAccessibility.post(element: view, notification: .layoutChanged)
    }

    /// `rect` (view points, origin top-left, as `hitTest` receives them) in the
    /// view's own coordinate space.
    static func parentFrame(for rect: DisplayRect, bounds: NSRect, isFlipped: Bool) -> NSRect {
        let y = isFlipped ? bounds.minY + Double(rect.y) : bounds.maxY - Double(rect.y + rect.height)
        return NSRect(x: bounds.minX + Double(rect.x), y: y, width: Double(rect.width), height: Double(rect.height))
    }
}
#endif
