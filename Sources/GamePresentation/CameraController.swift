import Foundation
import simd

/// Camera interpolation controller.
/// Stateful: holds previous frame, current frame, and accumulated trauma.
/// Call `advance(currentFrame:displayTime:deltaTime:)` each display frame.
public struct CameraController: Sendable {
    private let perlin: PerlinNoise
    private let tickInterval: Double
    private let traumaDecayPerSecond: Float = 1.0 // ~1 second decay at 60 FPS

    private var previousFrame: RenderFrame?
    private var currentFrame: RenderFrame?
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
    ///   - newFrame: The latest published render frame (may be same as currentFrame if no new tick).
    ///   - displayTime: Current display link timestamp (seconds since boot, same clock as game loop).
    ///   - deltaTime: Time since last display frame (seconds).
    /// - Returns: RenderCamera for this display frame.
    public mutating func advance(
        newFrame: RenderFrame?,
        displayTime: Double,
        deltaTime: Double
    ) -> RenderCamera {
        // Update frame tracking
        if let frame = newFrame {
            if frame.tick != currentFrame?.tick {
                // New simulation frame published
                previousFrame = currentFrame
                currentFrame = frame
            }
        }

        // Process trauma events from the latest frame (only once per frame)
        if let frame = currentFrame, frame.tick > lastProcessedEventTick {
            for event in frame.camera.events {
                switch event.kind {
                case .explosion(let radius, let center):
                    // Trauma = 0.3 * radius/20 with falloff from center
                    let dist = length(center - frame.camera.targetCenter)
                    let falloff = max(0.0, 1.0 - dist / radius)
                    accumulatedTrauma = min(1.0, accumulatedTrauma + 0.3 * (radius / 20.0) * falloff)
                case .creatureImpact:
                    accumulatedTrauma = min(1.0, accumulatedTrauma + 0.15)
                case .playerHit:
                    accumulatedTrauma = min(1.0, accumulatedTrauma + 0.25)
                }
            }
            lastProcessedEventTick = frame.tick
        }

        // Decay trauma per display frame
        accumulatedTrauma = max(0.0, accumulatedTrauma - traumaDecayPerSecond * Float(deltaTime))

        // Handle zoom animation (host triggers via startZoomAnimation)
        if zoomAnimationTicksRemaining > 0 {
            zoomAnimationTicksRemaining -= 1
            zoomAnimationProgress = min(1.0, zoomAnimationProgress + 1.0 / 60.0)
        }

        // Compute interpolated camera
        let renderCamera = computeRenderCamera(displayTime: displayTime)
        frameIndex += 1
        return renderCamera
    }

    /// Host triggers level transition zoom animation (1.0 -> 1.2 -> 1.0 over 60 ticks).
    public mutating func startZoomAnimation() {
        zoomAnimationProgress = 0.0
        zoomAnimationTicksRemaining = 60
    }

    private func computeRenderCamera(displayTime: Double) -> RenderCamera {
        // Default to current frame's camera data
        let targetCenter = currentFrame?.camera.targetCenter ?? SIMD2<Float>(0, 0)
        let baseZoom = currentFrame?.camera.zoom ?? 1.0

        // Apply zoom animation on top of base zoom
        let animatedZoom = baseZoom * animatedZoomFactor()

        // If no previous frame, snap to current (first frame)
        guard let prev = previousFrame, let curr = currentFrame else {
            let shakeOffset = computeShakeOffset()
            let position = targetCenter + shakeOffset
            return RenderCamera(
                position: position,
                zoom: animatedZoom,
                columns: 100, // placeholder, caller overrides
                rows: 100,
                longEdgeCells: 509
            )
        }

        // Render one tick behind: alpha = (displayTime - tickInterval - prev.tickTime) / (curr.tickTime - prev.tickTime)
        // tickTime = tick * tickInterval (deterministic from tick number)
        let prevTickTime = Double(prev.tick) * tickInterval
        let currTickTime = Double(curr.tick) * tickInterval
        let targetTime = displayTime - tickInterval // render one tick behind
        
        let gapDuration = max(tickInterval, currTickTime - prevTickTime) // at least one tick
        let rawAlpha = Float((targetTime - prevTickTime) / gapDuration)
        let alpha = max(0.0, min(1.0, rawAlpha))

        // Interpolate center
        let prevCenter = prev.camera.targetCenter
        let currCenter = curr.camera.targetCenter
        let interpCenter = prevCenter + (currCenter - prevCenter) * alpha

        // Add shake offset
        let shakeOffset = computeShakeOffset()
        let finalCenter = interpCenter + shakeOffset

        // Interpolate zoom (base zoom from frames, animated zoom handled separately)
        let prevZoom = prev.camera.zoom
        let currZoom = curr.camera.zoom
        let interpZoom = prevZoom + (currZoom - prevZoom) * alpha
        let finalZoom = interpZoom * animatedZoomFactor()

        return RenderCamera(
            position: finalCenter,
            zoom: finalZoom,
            columns: 100, // placeholder, caller overrides
            rows: 100,
            longEdgeCells: 509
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