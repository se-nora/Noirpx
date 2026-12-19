/// One hop of a payload chain past the first: the trigger a payload flies
/// with and the registry id of the spell it releases. `nestedPayloads[0]` of a
/// carrier becomes the released payload's own trigger and payload; the rest
/// become that payload's `nestedPayloads`.
public struct PayloadLink: Equatable, Sendable {
    public let trigger: PayloadTrigger
    public let blueprintId: String

    public init(trigger: PayloadTrigger, blueprintId: String) {
        self.trigger = trigger
        self.blueprintId = blueprintId
    }
}
