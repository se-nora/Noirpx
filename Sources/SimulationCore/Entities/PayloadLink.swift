/// One hop of a payload chain past the first: the trigger a payload flies
/// with and the registry id of the spell it releases. `nestedPayloads[0]` of a
/// carrier becomes the released payload's own trigger and payload; the rest
/// become that payload's `nestedPayloads`.
public struct PayloadLink: Equatable, Sendable {
    public let trigger: PayloadTrigger
    public let blueprintId: String
    /// Stat modifiers of the payload this link releases, applied in order.
    public let modifiers: [StatModifier]

    public init(trigger: PayloadTrigger, blueprintId: String, modifiers: [StatModifier] = []) {
        self.trigger = trigger
        self.blueprintId = blueprintId
        self.modifiers = modifiers
    }
}
