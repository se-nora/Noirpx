import Foundation
import SimulationCore

/// Pure, deterministic spatial audio math for 2D panning and distance attenuation.
/// Horizontal pan only; distance attenuation uses both axes.
/// No AVAudioEngine, no Foundation clock, no RNG — suitable for unit tests and the
/// fixed simulation tick.
public enum SpatialAudio {
    /// Pan radius in cells: event at listenerX ± panRadius → pan = ±1.0.
    public static let panRadius: Float = 24.0
    /// Maximum audible distance in cells: gain = 0 beyond this.
    public static let maxDistance: Float = 60.0

    /// Computed pan and gain for an event relative to a listener.
    public struct Mix: Equatable, Sendable {
        /// Stereo pan: -1 (hard left) ... 0 (center) ... +1 (hard right).
        public let pan: Float
        /// Distance gain multiplier: 0 ... 1. 0 = silent.
        public let gain: Float

        public init(pan: Float, gain: Float) {
            self.pan = pan
            self.gain = gain
        }
    }

    /// Compute (pan, gain) for an event relative to a listener.
    /// - Parameters:
    ///   - eventPos: Event position in cell coordinates.
    ///   - listenerPos: Listener center position in cell coordinates.
    /// - Returns: pan in [-1, 1], gain in [0, 1]. gain = 0 when distance >= maxDistance.
    public static func mix(eventPos: CellPosition, listenerPos: CellPosition) -> Mix {
        let dx = Float(eventPos.x - listenerPos.x)
        let dy = Float(eventPos.y - listenerPos.y)

        // Pan: horizontal only, linear, saturates at ±panRadius
        let pan = (dx / panRadius).clamped(to: -1...1)

        // Gain: Euclidean distance, linear falloff to 0 at maxDistance
        let distance = hypotf(dx, dy)
        let gain = (1.0 - (distance / maxDistance)).clamped(to: 0...1)

        return Mix(pan: pan, gain: gain)
    }
}

/// Clamping helper for Float ranges.
private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}