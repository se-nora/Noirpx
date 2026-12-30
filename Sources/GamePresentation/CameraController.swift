import Foundation
import simd

/// Camera interpolation controller.
/// Stateful: holds the previous and current tick's frames, the current tick's arrival time,
/// and accumulated trauma. Call `advance(newFrame:displayTime:deltaTime:arrivalTime:)` each
/// display frame.
///
/// The camera renders one tick behind: it moves from the previous tick's target to the newest
/// tick's target over one tick interval measured from the newest tick's arrival, then holds the
/// newest target exactly until a newer tick arrives.
public struct CameraController: Sendable {
    private let perlin: PerlinNoise
    private let tickInterval: Double
    private let traumaDecayPerSecond: Float = 1.0 // ~1 second decay at 60 FPS

    private var previousFrame: RenderFrame?
    private var currentFrame: RenderFrame?
    /// Arrival of `currentFrame` on the caller's display clock.
    private var arrival: Double?
    /// Highest alpha used for the current pair, so a display time regression never moves back.
    private var lastAlpha: Float = 0.0
    private var accumulatedTrauma: Float = 0.0
    private var frameIndex: UInt64 = 0
    private var lastProcessedEventTick: UInt64 = 0

    // Host-side zoom animation state
    private var zoomAnimationProgress: Float = 0.0 // 0.0 to 1.0 over 60 ticks
    private var zoomAnimationTicksRemaining: Int = 0

    public init(seed: UInt64, tickInterval: Double = 1.0 / 60.0) {
        self.perlin = PerlinNoise(seed: seed)
        self.tickInterval = tickInterval
    }

    /// Advances the controller to the next display frame.
    /// - Parameters:
    ///   - newFrame: The latest published render frame. A frame whose tick is not newer than the
    ///     current one (repeat or late older frame) keeps the current pair.
    ///   - displayTime: Any monotonic clock in seconds; only differences are used; arrivalTime is
    ///     on the same clock.
    ///   - deltaTime: Time since last display frame (seconds).
    ///   - arrivalTime: When `newFrame` was published; `nil` stamps a newer tick with `displayTime`.
    /// - Returns: RenderCamera for this display frame.
    public mutating func advance(
        newFrame: RenderFrame?,
        displayTime: Double,
        deltaTime: Double,
        arrivalTime: Double? = nil
    ) -> RenderCamera {
        // Only a newer tick starts a new pair; it is stamped with its arrival.
        if let frame = newFrame, currentFrame.map({ frame.tick > $0.tick }) ?? true {
            previousFrame = currentFrame
            currentFrame = frame
            arrival = arrivalTime ?? displayTime
            lastAlpha = 0.0
        }

        // Process trauma events from the latest frame (only once per frame)
        if let frame = currentFrame {
            applyEvents(frame.camera.events, targetCenter: frame.camera.targetCenter, tick: frame.tick)
        }

        // Decay trauma per display frame
        accumulatedTrauma = max(0.0, accumulatedTrauma - traumaDecayPerSecond * Float(deltaTime))

        // Handle zoom animation (host triggers via startZoomAnimation)
        if zoomAnimationTicksRemaining > 0 {
            zoomAnimationTicksRemaining -= 1
            zoomAnimationProgress = min(1.0, zoomAnimationProgress + 1.0 / 60.0)
        }

        // Compute interpolated camera
        lastAlpha = interpolationAlpha(displayTime: displayTime)
        let renderCamera = computeRenderCamera(alpha: lastAlpha)
        frameIndex += 1
        return renderCamera
    }

    /// The previous frame and alpha the last `advance` positioned the camera with, for drawing
    /// `frame`'s creatures and projectiles in step with it. `(nil, 1)` (draw at `frame`'s own
    /// positions) before any advance, with no previous frame, or when `frame.tick` is not the
    /// current frame's tick.
    public func entityInterpolation(for frame: RenderFrame) -> (previous: RenderFrame?, alpha: Float) {
        guard let currentFrame, currentFrame.tick == frame.tick, let previousFrame else { return (nil, 1) }
        return (previousFrame, lastAlpha)
    }

    /// Adds the trauma of one tick's events without touching the interpolation pair, so events
    /// of a tick that was never rendered can be delivered on their own. A tick at or before
    /// the last processed one is ignored.
    /// - Parameter targetCenter: The camera target of that tick, for explosion falloff.
    public mutating func applyEvents(_ events: [CameraEvent], targetCenter: SIMD2<Float>, tick: UInt64) {
        guard tick > lastProcessedEventTick else { return }
        for event in events {
            switch event.kind {
            case .explosion(let radius, let center):
                // Trauma = 0.3 * radius/20 with falloff from center
                let dist = length(center - targetCenter)
                let falloff = max(0.0, 1.0 - dist / radius)
                accumulatedTrauma = min(1.0, accumulatedTrauma + 0.3 * (radius / 20.0) * falloff)
            case .creatureImpact:
                accumulatedTrauma = min(1.0, accumulatedTrauma + 0.15)
            case .playerHit:
                accumulatedTrauma = min(1.0, accumulatedTrauma + 0.25)
            }
        }
        lastProcessedEventTick = tick
    }

    /// Host triggers level transition zoom animation (1.0 -> 1.2 -> 1.0 over 60 ticks).
    public mutating func startZoomAnimation() {
        zoomAnimationProgress = 0.0
        zoomAnimationTicksRemaining = 60
    }

    /// Fraction of one tick interval elapsed since the newest tick arrived, clamped to 0...1 and
    /// never below the alpha already used for this pair. Any tick gap is covered in one interval.
    private func interpolationAlpha(displayTime: Double) -> Float {
        guard let arrival else { return 1.0 }
        let elapsed = max(0.0, min(1.0, (displayTime - arrival) / tickInterval))
        return max(lastAlpha, Float(elapsed))
    }

    private func computeRenderCamera(alpha: Float) -> RenderCamera {
        // Interpolate center and base zoom from the previous to the current tick; with no previous
        // frame (first frame) or a completed interval, use the current tick's values exactly.
        let center: SIMD2<Float>
        let baseZoom: Float
        if let prev = previousFrame, let curr = currentFrame, alpha < 1.0 {
            let prevCenter = prev.camera.targetCenter
            let currCenter = curr.camera.targetCenter
            center = prevCenter + (currCenter - prevCenter) * alpha
            let prevZoom = prev.camera.zoom
            let currZoom = curr.camera.zoom
            baseZoom = prevZoom + (currZoom - prevZoom) * alpha
        } else {
            center = currentFrame?.camera.targetCenter ?? SIMD2<Float>(0, 0)
            baseZoom = currentFrame?.camera.zoom ?? 1.0
        }

        return RenderCamera(
            position: center + computeShakeOffset(),
            zoom: baseZoom * animatedZoomFactor(), // zoom animation applies on top of base zoom
            columns: 100, // placeholder, caller overrides
            rows: 100,
            longEdgeCells: FixtureViewport.longEdgeCells
        )
    }

    private func animatedZoomFactor() -> Float {
        // 1.0 -> 1.2 -> 1.0 over 60 frames (progress 0..1)
        let peakZoom: Float = 1.2
        let t = zoomAnimationProgress
        // Triangle wave: 0->1->0 over 0..1
        let triangle = t < 0.5 ? 2 * t : 2 * (1 - t)
        // Ease in-out the triangle
        let eased = triangle < 0.5 ? 2 * triangle * triangle : 1 - pow(-2 * triangle + 2, 2) / 2
        return 1.0 + (peakZoom - 1.0) * eased
    }

    private func computeShakeOffset() -> SIMD2<Float> {
        if accumulatedTrauma <= 0 { return .zero }

        let perlinScale: Float = 8.0 // cells per trauma unit
        let noiseX = Float(frameIndex) * 0.015
        let noiseY = Float(frameIndex) * 0.017
        let perlinVec = perlin.noise(x: noiseX, y: noiseY)
        let perlinVec2 = perlin.noise(x: noiseX + 100.0, y: noiseY + 200.0)
        let shakeVec = SIMD2<Float>(perlinVec, perlinVec2)
        return shakeVec * (accumulatedTrauma * accumulatedTrauma) * perlinScale
    }
}