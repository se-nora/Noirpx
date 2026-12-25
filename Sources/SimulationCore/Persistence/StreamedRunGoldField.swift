/// Gold rules a streamed run save checks (`StreamedRunSaveLimits.validateGold`):
/// the total, the next pickup id, and each uncollected drop.
public enum StreamedRunGoldField: String, CaseIterable, Equatable, Sendable {
    case total, nextPickupId, pickupCount, pickupOrder, amount, position, remainingTicks
}
