import Foundation
import simd

/// Draws GPU-driven particles expanded from `RenderFrame.particleEmitters`.
///
/// Headless CPU mode only: deterministic particle update + quad rasterization.
/// GPU path removed — follow-up goal will add real Metal compute/instanced rendering.
///
/// Also renders original single-pixel debris from `RenderFrame.debris` for parity with FixturePixels.
public struct ParticlePass: Sendable, RenderPass {
    /// Creates a particle pass.
    /// - Parameter device: Unused (kept for API compatibility with RenderPass init signature).
    public init(device: Any? = nil) {
        _ = device
    }

    // MARK: - RenderPass

    public func execute(context: RenderContext, frame: RenderFrame) -> LayerOutput {
        let width = context.viewport.columns
        let height = context.viewport.rows
        let pixelCount = width * height

        var pixels = [UInt8](repeating: 0, count: pixelCount * 4)

        // Camera projection
        let camX = context.camera.map { Int($0.position.x.rounded()) } ?? context.viewport.center.x
        let camY = context.camera.map { Int($0.position.y.rounded()) } ?? context.viewport.center.y

        // 1. Render original single-pixel debris for parity with FixturePixels.rasterizeFromRenderFrame
        // Uses frame.debris directly (same as FixturePixels)
        for debris in frame.debris.sorted(by: { $0.id < $1.id }) {
            let cell = debris.cell
            let x = cell.x - camX + width / 2
            let y = height / 2 - 1 - cell.y + camY
            guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
            let color = FixturePixels.materialColor(debris.material)
            let idx = (y * width + x) * 4
            pixels[idx]     = UInt8((color >> 16) & 0xFF)
            pixels[idx + 1] = UInt8((color >> 8) & 0xFF)
            pixels[idx + 2] = UInt8(color & 0xFF)
            pixels[idx + 3] = 0xFF
        }

        // 2. Prepare and render new emitter-based particles
        var cpuParticles = prepareParticles(from: frame)

        // Update particle physics
        updateParticles(particles: &cpuParticles, dt: 1.0)

        // Rasterize emitter particles as quads (on top of debris)
        for particle in cpuParticles where particle.alive {
            // World cell to screen pixel
            let x = Int(particle.position.x.rounded()) - camX + width / 2
            let y = height / 2 - 1 - Int(particle.position.y.rounded()) + camY

            // Fade by age/lifetime: alpha = color.a * (1 - age/lifetime)
            let ageRatio = min(1.0, max(0.0, particle.age / max(0.001, particle.lifetime)))
            let fadeAlpha = 1.0 - ageRatio
            let fadedAlpha = UInt8(Float(particle.color.w) * fadeAlpha)
            if fadedAlpha == 0 { continue }

            // Size scales with fade
            let halfSize = max(1, Int((particle.size * fadeAlpha).rounded()))
            for dy in -halfSize...halfSize {
                for dx in -halfSize...halfSize {
                    let px = x + dx
                    let py = y + dy
                    guard (0..<width).contains(px), (0..<height).contains(py) else { continue }
                    let idx = (py * width + px) * 4
                    pixels[idx]     = particle.color.x
                    pixels[idx + 1] = particle.color.y
                    pixels[idx + 2] = particle.color.z
                    pixels[idx + 3] = fadedAlpha
                }
            }
        }

        return LayerOutput(pixels: pixels, renderedChunks: 0, drawCalls: cpuParticles.count)
    }

    // MARK: - Particle Preparation

    /// Expands emitters into deterministic particles using spawnTick + particleIndex seeding.
    private func prepareParticles(from frame: RenderFrame) -> [Particle] {
        var particles: [Particle] = []
        particles.reserveCapacity(frame.particleEmitters.reduce(0) { $0 + $1.params.particleCount })

        for emitter in frame.particleEmitters {
            let params = emitter.params
            let count = params.particleCount
            guard count > 0 else { continue }

            // Emitter base position with sub-cell offset
            let basePos = SIMD2<Float>(
                Float(emitter.position.x) + emitter.subCell.x,
                Float(emitter.position.y) + emitter.subCell.y
            )

            // Deterministic per-emitter seed (UInt32)
            let emitterSeed = particleSeed(spawnTick: emitter.spawnTick, particleIndex: emitter.id)

            for i in 0..<count {
                // Per-particle deterministic seed
                let particleSeedVal = particleSeed(spawnTick: UInt64(emitterSeed), particleIndex: UInt64(i))

                // Generate velocity based on emitter type
                let velocity: SIMD2<Float>
                switch emitter.type {
                case .explosion:
                    // Radial burst
                    let angle = particleRandom01(seed: particleSeedVal) * 2 * Float.pi
                    let speed = simd_length(params.initialVelocity) > 0
                        ? simd_length(params.initialVelocity)
                        : 15.0
                    velocity = SIMD2<Float>(cos(angle), sin(angle)) * speed

                case .blood:
                    // Directional spray
                    let spread = params.spread > 0 ? params.spread : 4.0
                    let angle = simd_length(params.initialVelocity) > 0
                        ? atan2(params.initialVelocity.y, params.initialVelocity.x)
                        : particleRandomRange(seed: particleSeedVal, min: -spread, max: spread)
                    let speed = simd_length(params.initialVelocity) > 0
                        ? simd_length(params.initialVelocity)
                        : 10.0
                    velocity = SIMD2<Float>(cos(angle), sin(angle)) * speed

                case .magic:
                    // Spiral/vortex
                    let angle = particleRandom01(seed: particleSeedVal) * 2 * Float.pi
                    let radius = particleRandomRange(seed: particleSeedVal ^ 0x1234, min: 0.5, max: 2.0)
                    let tangential = SIMD2<Float>(-sin(angle), cos(angle)) * radius
                    let inward = -SIMD2<Float>(cos(angle), sin(angle)) * 0.5
                    velocity = tangential + inward

                case .environmental:
                    // Subtle drift
                    velocity = SIMD2<Float>(
                        particleRandomRange(seed: particleSeedVal, min: -0.5, max: 0.5),
                        particleRandomRange(seed: particleSeedVal ^ 0x5678, min: -0.2, max: 0.2)
                    )

                case .debris:
                    // Ballistic (matches DebrisParticle gravity)
                    let angle = particleRandomRange(seed: particleSeedVal, min: -Float.pi/4, max: Float.pi/4)
                    let speed = particleRandomRange(seed: particleSeedVal ^ 0x9ABC, min: 5.0, max: 15.0)
                    velocity = SIMD2<Float>(cos(angle), sin(angle)) * speed
                }

                // Color with deterministic variation (clamped to 0..255)
                let colorVariation = particleRandom01(seed: particleSeedVal ^ 0xDEF0)
                let r = Int(params.color.x * 255) + Int(colorVariation * 20) - 10
                let g = Int(params.color.y * 255) + Int(colorVariation * 20) - 10
                let b = Int(params.color.z * 255) + Int(colorVariation * 20) - 10
                let color = SIMD4<UInt8>(
                    UInt8(max(0, min(255, r))),
                    UInt8(max(0, min(255, g))),
                    UInt8(max(0, min(255, b))),
                    255
                )

                // Lifetime from emitter lifetime (no jitter for deterministic culling)
                let lifetime = Float(emitter.lifetime)

                // Size from params
                let size = params.size > 0 ? params.size : 0.5

                let particle = Particle(
                    position: basePos,
                    velocity: velocity,
                    color: color,
                    size: size,
                    lifetime: lifetime,
                    age: 0,
                    emitterType: params.emitterType,
                    gravity: params.gravity,
                    drag: params.drag,
                    alive: true
                )
                particles.append(particle)
            }
        }

        return particles
    }

    // MARK: - Physics Update

    /// Updates particle physics for one tick.
    private func updateParticles(particles: inout [Particle], dt: Float) {
        var aliveCount = 0
        for i in particles.indices {
            var p = particles[i]
            guard p.alive else { continue }

            // Integrate velocity
            p.position.x += p.velocity.x * dt
            p.position.y += p.velocity.y * dt

            // Apply gravity (positive = downward in world coords)
            p.velocity.y -= p.gravity * dt

            // Apply drag
            p.velocity.x *= p.drag
            p.velocity.y *= p.drag

            // Age
            p.age += dt
            p.lifetime -= dt

            // Cull
            if p.lifetime <= 0 {
                p.alive = false
            }

            particles[i] = p
            if p.alive { aliveCount += 1 }
        }

        // Compact dead particles (stable)
        if aliveCount < particles.count {
            var writeIdx = 0
            for readIdx in 0..<particles.count {
                if particles[readIdx].alive {
                    if writeIdx != readIdx {
                        particles[writeIdx] = particles[readIdx]
                    }
                    writeIdx += 1
                }
            }
            particles.removeLast(particles.count - writeIdx)
        }
    }
}