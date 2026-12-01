import Foundation
import SimulationCore

/// Camera interpolation state maintained by the main thread (GameModel).
/// The simulation worker provides targetPosition; the main thread owns interpolation,
/// shake, and zoom state.
public struct CameraState: Equatable, Sendable {
    public var targetPosition: SIMD2<Float>    // interpolated toward camera target
    public var currentPosition: SIMD2<Float>   // exact render position
    public var velocity: SIMD2<Float>
    public var zoom: Float
    public var shakeOffset: SIMD2<Float>
    public var shakeAmplitude: Float
    public var shakeDecay: Float
    public var shakeDurationRemaining: Int
    public var trauma: Float

    public init(
        targetPosition: SIMD2<Float> = .zero,
        currentPosition: SIMD2<Float> = .zero,
        velocity: SIMD2<Float> = .zero,
        zoom: Float = 1.0,
        shakeOffset: SIMD2<Float> = .zero,
        shakeAmplitude: Float = 0.0,
        shakeDecay: Float = 0.9,
        shakeDurationRemaining: Int = 0,
        trauma: Float = 0.0
    ) {
        self.targetPosition = targetPosition
        self.currentPosition = currentPosition
        self.velocity = velocity
        self.zoom = zoom
        self.shakeOffset = shakeOffset
        self.shakeAmplitude = shakeAmplitude
        self.shakeDecay = shakeDecay
        self.shakeDurationRemaining = shakeDurationRemaining
        self.trauma = trauma
    }
}

/// RenderCamera is the camera passed to the rasterizer, with sub-cell precision.
public struct RenderCamera: Equatable, Sendable {
    public let position: SIMD2<Float>  // cell-space with sub-cell precision (includes shake offset)
    public let zoom: Float             // zoom level (1.0 = native)
    public let columns: Int
    public let rows: Int
    public let longEdgeCells: Int

    public init(position: SIMD2<Float>, zoom: Float = 1.0, columns: Int, rows: Int, longEdgeCells: Int) {
        self.position = position
        self.zoom = zoom
        self.columns = columns
        self.rows = rows
        self.longEdgeCells = longEdgeCells
    }
}