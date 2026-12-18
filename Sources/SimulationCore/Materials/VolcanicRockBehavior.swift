import Foundation

/// Lava-adjacent hard rock — inert static material with blastSteamChance 20.
final class VolcanicRockBehavior: MaterialBehavior, @unchecked Sendable {
    override var acts: Bool { false }
    override var usesDirection: Bool { false }
}