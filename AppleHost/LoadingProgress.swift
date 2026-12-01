import Foundation
import SimulationCore

/// UI-facing progress state for the loading overlay. Distinct from
/// `SimulationProgress` so AppleHost owns its presentation format (localized
/// strings, percent formatting) and stage taxonomy.
public struct LoadingProgress: Equatable, Sendable {
    public enum Stage: String, Sendable, Equatable {
        case worldGen
        case creaturePlacement
        case audioSetup
        case error
    }

    public let stage: Stage
    public let current: Int?
    public let total: Int?
    public let message: String?

    public init(stage: Stage, current: Int? = nil, total: Int? = nil, message: String? = nil) {
        self.stage = stage
        self.current = current
        self.total = total
        self.message = message
    }

    /// Monotonic stage order: worldGen → creaturePlacement → audioSetup → error
    /// Out-of-order updates are dropped/clamped by `LoadingProgressReducer`.
    public var stageOrder: Int {
        switch stage {
        case .worldGen: return 0
        case .creaturePlacement: return 1
        case .audioSetup: return 2
        case .error: return 3
        }
    }
}

/// Pure, testable reducer enforcing monotonic stage order and mapping
/// `SimulationProgress` -> `LoadingProgress`. No GameModel/MTK/audio dependency.
public struct LoadingProgressReducer {
    public private(set) var current: LoadingProgress?
    public private(set) var stageOrder: Int = -1

    public init() {}

    /// Returns the new `LoadingProgress` if accepted, `nil` if dropped (out-of-order).
    public mutating func apply(_ sim: SimulationProgress) -> LoadingProgress? {
        let stage: LoadingProgress.Stage
        switch sim.stage {
        case .worldGen: stage = .worldGen
        case .creaturePlacement: stage = .creaturePlacement
        case .error: stage = .error
        }

        let order = LoadingProgress(stage: stage).stageOrder
        guard order >= stageOrder else { return nil }
        stageOrder = order

        let p = LoadingProgress(
            stage: stage,
            current: sim.current,
            total: sim.total,
            message: sim.message
        )
        current = p
        return p
    }

    /// Host-side audio stage emitted after creatures complete. Best-effort text;
    /// AudioEngine preloads in parallel on its own queue.
    public mutating func applyAudioStage(message: String?) -> LoadingProgress? {
        let order = LoadingProgress(stage: .audioSetup).stageOrder
        guard order >= stageOrder else { return nil }
        stageOrder = order

        let p = LoadingProgress(stage: .audioSetup, current: nil, total: nil, message: message)
        current = p
        return p
    }

    public mutating func dismiss() {
        current = nil
        stageOrder = -1
    }
}