import Foundation

/// Lightweight, UI-free progress event emitted during CaveRun initialization.
/// Lives in SimulationCore so the callback type needs no AppleHost dependency.
/// Pure observation: does not consume RNG and does not affect snapshot/digest.
public struct SimulationProgress: Sendable, Equatable {
    public enum Stage: String, Sendable, Equatable {
        case worldGen
        case creaturePlacement
        case error
    }
    public let stage: Stage
    public let current: Int?
    public let total: Int?
    public let message: String?
    public init(stage: Stage, current: Int? = nil, total: Int? = nil, message: String? = nil) {
        self.stage = stage; self.current = current; self.total = total; self.message = message
    }
}