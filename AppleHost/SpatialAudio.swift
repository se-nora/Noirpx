import Foundation
import SimulationCore

/// Pure, deterministic spatial audio math for 2D panning, distance attenuation, and Doppler pitch shift.
/// Horizontal pan only; distance attenuation uses both axes.
/// No AVAudioEngine, no Foundation clock, no RNG — suitable for unit tests and the
/// fixed simulation tick.
public enum SpatialAudio {
    /// Pan radius in cells: event at listenerX ± panRadius → pan = ±1.0.
    public static let panRadius: Float = 24.0
    /// Maximum audible distance in cells: gain = 0 beyond this.
    public static let maxDistance: Float = 60.0
    /// Speed of sound in cells per tick for Doppler calculation.
    public static let speedOfSound: Float = 60.0
    /// Minimum Doppler pitch multiplier (receding clamp).
    public static let minDopplerShift: Float = 0.5
    /// Maximum Doppler pitch multiplier (approaching clamp).
    public static let maxDopplerShift: Float = 2.0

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

    /// Computed pan, gain, and Doppler shift for an event relative to a listener.
    public struct Mix3D: Equatable, Sendable {
        /// Stereo pan: -1 (hard left) ... 0 (center) ... +1 (hard right).
        public let pan: Float
        /// Distance gain multiplier: 0 ... 1. 0 = silent.
        public let gain: Float
        /// Doppler pitch multiplier: 1.0 = no shift, >1.0 = higher pitch (approaching), <1.0 = lower pitch (receding).
        public let dopplerShift: Float

        public init(pan: Float, gain: Float, dopplerShift: Float) {
            self.pan = pan
            self.gain = gain
            self.dopplerShift = dopplerShift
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

    /// Compute (pan, gain, dopplerShift) for an event with velocity relative to a listener with velocity.
    /// - Parameters:
    ///   - eventPos: Event position in cell coordinates.
    ///   - eventVel: Event velocity in cells per tick.
    ///   - listenerPos: Listener center position in cell coordinates.
    ///   - listenerVel: Listener velocity in cells per tick.
    /// - Returns: pan in [-1, 1], gain in [0, 1], dopplerShift in [minDopplerShift, maxDopplerShift].
    public static func mix3D(
        eventPos: CellPosition,
        eventVel: CellVelocity,
        listenerPos: CellPosition,
        listenerVel: CellVelocity
    ) -> Mix3D {
        // Reuse pan and gain from the 2D mix function
        let baseMix = mix(eventPos: eventPos, listenerPos: listenerPos)

        // Doppler shift calculation
        // Vector from source (event) to listener
        let dx = Float(listenerPos.x - eventPos.x)
        let dy = Float(listenerPos.y - eventPos.y)
        let distance = hypotf(dx, dy)

        var dopplerShift: Float = 1.0

        if distance > 0 {
            // Unit vector from source to listener
            let ux = dx / distance
            let uy = dy / distance

            // Source speed toward listener (positive = approaching)
            let vs = Float(eventVel.dx) * ux + Float(eventVel.dy) * uy
            // Listener speed toward source (positive = approaching)
            let vl = -(Float(listenerVel.dx) * ux + Float(listenerVel.dy) * uy)

            // Doppler formula: (c + vl) / (c - vs)
            let denominator = speedOfSound - vs
            if denominator <= 0 {
                // Source at or above speed of sound toward listener
                dopplerShift = maxDopplerShift
            } else {
                let shift = (speedOfSound + vl) / denominator
                dopplerShift = shift.clamped(to: minDopplerShift...maxDopplerShift)
            }
        }
        // Zero distance: dopplerShift stays 1.0

        return Mix3D(pan: baseMix.pan, gain: baseMix.gain, dopplerShift: dopplerShift)
    }

    /// Gain multiplier applied for each occluding cell between event and listener.
    public static let occlusionFactorPerCell: Float = 0.5
    /// An occluded gain below this is treated as silent.
    public static let occlusionSilenceFloor: Float = 1.0 / 1024.0

    /// Whether a material muffles sound: rigid walls do, granular and friable
    /// materials do not (gold is the one powder that does). This is a separate
    /// rule from collision and hardness.
    public static func occludesAudio(_ material: Material) -> Bool {
        switch material {
        case .solid, .sanctuaryWall, .crystal, .gold,
             .sandstone, .denseRock, .volcanicRock, .wood, .metal, .glass:
            return true
        case .empty, .sand, .water, .fire, .pitch, .oil, .steam, .lava, .acid, .blood,
             .slime, .ice, .gunpowder, .magicLiquid, .corpse, .bone, .ash,
             .topsoil, .permafrost, .coal:
            return false
        }
    }

    /// Gain multiplier for the occluding cells that the centre-to-centre
    /// segment from event to listener crosses, both end cells excluded.
    ///
    /// At an exact corner crossing the walk steps diagonally and counts neither
    /// side cell. The result is the same with the two positions swapped. Cost
    /// grows with |dx| + |dy| (at most one `materialAt` call per crossed cell);
    /// meant for audible-range rays, which `AudioEngine` bounds to `maxDistance`.
    /// - Parameters:
    ///   - eventPos: Event position in cell coordinates.
    ///   - listenerPos: Listener center position in cell coordinates.
    ///   - materialAt: Material in a cell, or nil when unknown (open).
    /// - Returns: Gain in [0, 1]; 0 once it drops below `occlusionSilenceFloor`.
    public static func occlusionGain(eventPos: CellPosition, listenerPos: CellPosition,
                                     materialAt: (CellPosition) -> Material?) -> Float {
        let dx = listenerPos.x - eventPos.x, dy = listenerPos.y - eventPos.y
        let nx = abs(dx), ny = abs(dy)
        let sx = dx < 0 ? -1 : 1, sy = dy < 0 ? -1 : 1
        var x = eventPos.x, y = eventPos.y, ix = 0, iy = 0
        var gain: Float = 1
        while ix < nx || iy < ny {
            let decision = (1 + 2 * ix) * ny - (1 + 2 * iy) * nx  // (ix+.5)/nx vs (iy+.5)/ny
            if decision == 0 { x += sx; y += sy; ix += 1; iy += 1 } // exact corner: diagonal
            else if decision < 0 { x += sx; ix += 1 }              // x-boundary first
            else { y += sy; iy += 1 }                              // y-boundary first
            if ix == nx && iy == ny { break }                      // far end cell: excluded
            if let material = materialAt(CellPosition(x: x, y: y)), occludesAudio(material) {
                gain *= occlusionFactorPerCell
                if gain < occlusionSilenceFloor { return 0 }
            }
        }
        return gain
    }
}

/// Clamping helper for Float ranges.
private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}