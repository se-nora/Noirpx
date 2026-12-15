/// The platform accessibility elements of one overlay, kept in line with the
/// latest `AccessibilityElementSpec`s. The reconcile decision and the apply
/// loop live here once; each platform supplies only how to make an element
/// from a spec and how to copy a spec onto an existing element.
public struct AccessibilityElementSet<Element: AnyObject> {
    /// The current elements, in spec order.
    public private(set) var elements: [Element] = []
    private var specs: [AccessibilityElementSpec]?

    public init() {}

    /// Forgets the specs, so the next `update` rebuilds every element.
    public mutating func invalidate() {
        specs = nil
    }

    /// Brings `elements` in line with `new` and reports what that took:
    /// nothing, `apply` on each existing element, or `make` for every spec.
    @discardableResult
    public mutating func update(
        specs new: [AccessibilityElementSpec],
        make: (AccessibilityElementSpec) -> Element,
        apply: (Element, AccessibilityElementSpec) -> Void
    ) -> AccessibilityReconciliation {
        let reconciliation = HUDAccessibility.reconcile(old: specs, new: new)
        switch reconciliation {
        case .unchanged:
            break
        case .updateInPlace:
            for (element, spec) in zip(elements, new) {
                apply(element, spec)
            }
        case .rebuild:
            elements = new.map(make)
        }
        specs = new
        return reconciliation
    }
}
