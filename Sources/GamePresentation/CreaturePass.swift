import Foundation
import SimulationCore

/// Draws creatures from RenderFrame using procedural sprite atlas, then the
/// boss, then loot pickup glyphs on top of them.
/// Animation state machine (presentation-only):
///   - idle when velocity ≈ 0
///   - walk when velocity ≠ 0 (frame rate ∝ speed)
///   - attack when Creature.state is .attack or .windingUp (plays once from its
///     entry tick, then holds the last frame)
///   - hurt when hitFlashTicks > 0 (decrements each tick)
///   - death when !alive (plays once from its entry tick without a hit flash;
///     the frame builder removes the creature after 6 ticks)
public struct CreaturePass: RenderPass {
    private let spriteAtlas: CreatureSpriteAtlas

    public init() {
        self.spriteAtlas = CreatureSpriteAtlas()
    }

    public func execute(context: RenderContext, frame: RenderFrame) -> LayerOutput {
        let width = context.viewport.columns
        let height = context.viewport.rows
        let pixelCount = width * height

        var pixels = [UInt8](repeating: 0, count: pixelCount * 4)

        let camX = context.camera.map { Int($0.position.x.rounded()) } ?? context.viewport.center.x
        let camY = context.camera.map { Int($0.position.y.rounded()) } ?? context.viewport.center.y

        for creature in frame.creatures {
            renderCreature(creature, into: &pixels, viewport: context.viewport, camX: camX, camY: camY, width: width, height: height, tick: frame.tick)
        }

        // The boss over creatures - matches FixturePixels.rasterize.
        frame.boss?.draw(columns: width, rows: height, cameraX: camX, cameraY: camY) { pixel, color in
            FixturePixels.storeRGBA(color, into: &pixels, pixel: pixel)
        }

        // Loot pickup glyphs on top of creatures - matches FixturePixels.rasterize.
        for pickup in frame.pickups {
            for cell in pickup.glyph {
                let x = pickup.position.x + cell.dx - camX + width / 2
                let y = height / 2 - 1 - pickup.position.y - cell.dy + camY
                guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
                FixturePixels.storeRGBA(cell.color, into: &pixels, pixel: y * width + x)
            }
        }

        return LayerOutput(pixels: pixels, renderedChunks: 0,
                           drawCalls: frame.creatures.count + (frame.boss == nil ? 0 : 1) + frame.pickups.count)
    }

    /// Renders a single creature from the sprite atlas.
    private func renderCreature(_ creature: RenderCreature,
                                into pixels: inout [UInt8],
                                viewport: FixtureViewport,
                                camX: Int, camY: Int,
                                width: Int, height: Int,
                                tick: UInt64) {
        let species = species(for: creature.kind)
        let w = species.width
        let h = species.height

        // Screen position (creature position is lower-left)
        let x = creature.position.x - camX + width / 2
        let y = height / 2 - 1 - creature.position.y + camY

        // Get atlas for this creature kind
        let atlasPixels = spriteAtlas.atlas(for: creature.kind)
        guard !atlasPixels.isEmpty else { return }

        // Determine frame index based on animation state
        let frameIndexInState = animationFrameIndex(for: creature, tick: tick)
        guard let frameRect = spriteAtlas.frameRect(state: creature.animationState, frame: frameIndexInState) else { return }

        let frameX = frameRect.x
        let frameY = frameRect.y
        let frameW = frameRect.width
        let frameH = frameRect.height

        let hitFlashAlpha = Self.hitFlashAlpha(ticks: creature.hitFlashTicks)

        // Draw sprite with facing flip
        let flipX = creature.facing == -1

        for dy in 0..<h {
            for dx in 0..<w {
                // Source coordinates in atlas frame (16×16)
                let offsetX = (frameW - w) / 2
                let offsetY = (frameH - h) / 2
                let srcX = frameX + offsetX + (flipX ? (w - 1 - dx) : dx)
                let srcY = frameY + offsetY + dy

                // Bounds check
                guard srcX >= 0, srcX < CreatureSpriteAtlas.atlasWidth,
                      srcY >= 0, srcY < CreatureSpriteAtlas.atlasHeight else { continue }

                let atlasIdx = (srcY * CreatureSpriteAtlas.atlasWidth + srcX) * 4
                let spriteA = atlasPixels[atlasIdx + 3]
                guard spriteA > 0 else { continue }  // Skip transparent

                let destX = x + dx
                let destY = y - dy  // y increases upward in viewport
                guard (0..<width).contains(destX), (0..<height).contains(destY) else { continue }

                let destIdx = (destY * width + destX) * 4

                // Atlas is RGB format, byte 0 = R
                let spriteR = atlasPixels[atlasIdx]
                let spriteG = atlasPixels[atlasIdx + 1]
                let spriteB = atlasPixels[atlasIdx + 2]

                // Alpha blend sprite over existing pixel (output is RGB, byte 0 = R)
                let srcAlpha = UInt16(spriteA)
                let invAlpha = 255 - Int(srcAlpha)

                let existingR = Int(pixels[destIdx])
                let existingG = Int(pixels[destIdx + 1])
                let existingB = Int(pixels[destIdx + 2])

                pixels[destIdx] = UInt8(min(255, Int(spriteR) + (existingR * invAlpha / 255)))
                pixels[destIdx + 1] = UInt8(min(255, Int(spriteG) + (existingG * invAlpha / 255)))
                pixels[destIdx + 2] = UInt8(min(255, Int(spriteB) + (existingB * invAlpha / 255)))
                pixels[destIdx + 3] = 255
            }
        }

        // Hit flash overlay (additive blend). A corpse keeps the flash of its
        // killing hit, which would paint over the death frames.
        if hitFlashAlpha > 0, creature.animationState != .death {
            applyHitFlash(creature, into: &pixels, viewport: viewport, camX: camX, camY: camY, width: width, height: height, alpha: hitFlashAlpha)
        }
    }

    /// Additive hit-flash alpha: full white at the start of a flash, fading to 0
    /// as the ticks run out. Scaled by the simulation's flash duration and
    /// clamped, so a published value above the duration cannot overflow
    /// `UInt8`. Not applied to a dead creature, whose flash never runs out
    /// since it no longer advances.
    static func hitFlashAlpha(ticks: UInt8) -> UInt8 {
        let duration = Creature.hitFlashDurationTicks
        let clampedTicks = min(Int(ticks), duration)
        return UInt8(255 * clampedTicks / duration)
    }

    /// Applies white additive hit flash overlay.
    private func applyHitFlash(_ creature: RenderCreature,
                               into pixels: inout [UInt8],
                               viewport: FixtureViewport,
                               camX: Int, camY: Int,
                               width: Int, height: Int,
                               alpha: UInt8) {
        let species = species(for: creature.kind)
        let w = species.width
        let h = species.height

        let x = creature.position.x - camX + width / 2
        let y = height / 2 - 1 - creature.position.y + camY

        for dy in 0..<h {
            for dx in 0..<w {
                let destX = x + dx
                let destY = y - dy
                guard (0..<width).contains(destX), (0..<height).contains(destY) else { continue }

                let destIdx = (destY * width + destX) * 4

                // Additive white flash: src=white, dst=existing (output is RGB, byte 0 = R)
                let invAlpha = 255 - Int(alpha)
                let existingR = Int(pixels[destIdx])
                let existingG = Int(pixels[destIdx + 1])
                let existingB = Int(pixels[destIdx + 2])

                pixels[destIdx] = UInt8(min(255, 255 + (existingR * invAlpha / 255)))
                pixels[destIdx + 1] = UInt8(min(255, 255 + (existingG * invAlpha / 255)))
                pixels[destIdx + 2] = UInt8(min(255, 255 + (existingB * invAlpha / 255)))
                pixels[destIdx + 3] = 255
            }
        }
    }

    /// Computes the animation frame index for a creature at `tick` based on its state.
    func animationFrameIndex(for creature: RenderCreature, tick: UInt64) -> Int {
        let frameCount = spriteAtlas.frameCount(for: creature.animationState)

        switch creature.animationState {
        case .idle:
            // Slow loop: 1 frame per 8 ticks
            return Int((tick / 8) % UInt64(frameCount))

        case .walk:
            // Speed-synced: frame rate proportional to speed magnitude
            let speed = max(1, abs(Int(creature.velocity.x)) + abs(Int(creature.velocity.y)))
            let ticksPerFrame = max(1, 4 / speed)
            return Int((tick / UInt64(ticksPerFrame)) % UInt64(frameCount))

        case .attack, .death:
            // Play once from the entry tick: one frame per tick, holding the last
            let elapsed = tick >= creature.animationEntryTick ? tick - creature.animationEntryTick : 0
            return Int(min(elapsed, UInt64(frameCount - 1)))

        case .hurt:
            // Hurt: the frames split the flash duration evenly, first frame on the hit tick
            let duration = Creature.hitFlashDurationTicks
            let elapsed = duration - min(Int(creature.hitFlashTicks), duration)
            return min(elapsed * frameCount / duration, frameCount - 1)
        }
    }
}