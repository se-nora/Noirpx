import Foundation
import SimulationCore

/// Procedural sprite atlas for creatures.
/// One 128×128 atlas per creature kind (8 kinds × 16×16 frames).
/// Layout: rows = animation states, columns = frames:
///   Row 0: idle (4 frames, looping)
///   Row 1: walk (8 frames, speed-synced)
///   Row 2: attack (4 frames, once)
///   Row 3: hurt (2 frames, once)
///   Row 4: death (6 frames, once)
/// Unused frames in a row are transparent.
public struct CreatureSpriteAtlas: Sendable {
    /// Atlas dimensions
    public static let atlasWidth: Int = 128
    public static let atlasHeight: Int = 128
    public static let frameSize: Int = 16
    public static let framesPerRow: Int = atlasWidth / frameSize  // 8

    /// Animation state row mapping
    public static let idleRow: Int = 0
    public static let walkRow: Int = 1
    public static let attackRow: Int = 2
    public static let hurtRow: Int = 3
    public static let deathRow: Int = 4

    /// Frame counts per animation state
    public static let idleFrameCount: Int = 4
    public static let walkFrameCount: Int = 8
    public static let attackFrameCount: Int = 4
    public static let hurtFrameCount: Int = 2
    public static let deathFrameCount: Int = 6

    /// Per-kind atlas: [kind.rawValue] -> RGB pixels (128×128×4), byte 0 = R
    public let kindAtlases: [[UInt8]]

    /// Creates atlases for all creature kinds.
    public init() {
        var atlases: [[UInt8]] = []
        for kind in Creature.Kind.allCases {
            let pixels = Self.generateAtlas(for: kind)
            atlases.append(pixels)
        }
        self.kindAtlases = atlases
    }

    /// Returns the RGBA pixel data for a creature kind's atlas.
    public func atlas(for kind: Creature.Kind) -> [UInt8] {
        guard let idx = Creature.Kind.allCases.firstIndex(of: kind),
              idx < kindAtlases.count else { return [] }
        return kindAtlases[idx]
    }

    /// Returns the frame rectangle within the atlas for a given animation state and frame index.
    public func frameRect(state: CreatureAnimationState, frame: Int) -> (x: Int, y: Int, width: Int, height: Int)? {
        let row = rowForState(state)
        let frameIndex = frame % Self.framesPerRow
        let x = frameIndex * Self.frameSize
        let y = row * Self.frameSize
        return (x, y, Self.frameSize, Self.frameSize)
    }

    /// Maps animation state to atlas row.
    private func rowForState(_ state: CreatureAnimationState) -> Int {
        switch state {
        case .idle: return Self.idleRow
        case .walk: return Self.walkRow
        case .attack: return Self.attackRow
        case .hurt: return Self.hurtRow
        case .death: return Self.deathRow
        }
    }

    /// Frame count for an animation state.
    public func frameCount(for state: CreatureAnimationState) -> Int {
        switch state {
        case .idle: return Self.idleFrameCount
        case .walk: return Self.walkFrameCount
        case .attack: return Self.attackFrameCount
        case .hurt: return Self.hurtFrameCount
        case .death: return Self.deathFrameCount
        }
    }

    /// Generates a 128×128 procedural atlas for a creature kind.
    /// Uses the kind's palette color to create distinctive silhouettes.
    private static func generateAtlas(for kind: Creature.Kind) -> [UInt8] {
        let width = atlasWidth
        let height = atlasHeight
        var pixels = [UInt8](repeating: 0, count: width * height * 4)

        let baseColor = FixturePixels.creatureColor(kind: kind)
        // baseColor is 0xAABBGGRR (byte 0=R, 1=G, 2=B, 3=A)
        let r = UInt8(baseColor & 0xff)
        let g = UInt8((baseColor >> 8) & 0xff)
        let b = UInt8((baseColor >> 16) & 0xff)
        let a = UInt8((baseColor >> 24) & 0xff)

        let lighterColor = FixturePixels.lighter(color: baseColor)
        // lighterColor is also 0xAABBGGRR
        let lr = UInt8(lighterColor & 0xff)
        let lg = UInt8((lighterColor >> 8) & 0xff)
        let lb = UInt8((lighterColor >> 16) & 0xff)
        let la = UInt8((lighterColor >> 24) & 0xff)

        // Generate each animation row
        generateIdleRow(into: &pixels, baseR: r, baseG: g, baseB: b, baseA: a,
                        lightR: lr, lightG: lg, lightB: lb, lightA: la, kind: kind)
        generateWalkRow(into: &pixels, baseR: r, baseG: g, baseB: b, baseA: a,
                        lightR: lr, lightG: lg, lightB: lb, lightA: la, kind: kind)
        generateAttackRow(into: &pixels, baseR: r, baseG: g, baseB: b, baseA: a,
                          lightR: lr, lightG: lg, lightB: lb, lightA: la, kind: kind)
        generateHurtRow(into: &pixels, baseR: r, baseG: g, baseB: b, baseA: a,
                        lightR: lr, lightG: lg, lightB: lb, lightA: la, kind: kind)
        generateDeathRow(into: &pixels, baseR: r, baseG: g, baseB: b, baseA: a,
                         lightR: lr, lightG: lg, lightB: lb, lightA: la, kind: kind)

        return pixels
    }

    /// Row 0: Idle - subtle breathing animation (4 frames)
    private static func generateIdleRow(into pixels: inout [UInt8],
                                        baseR: UInt8, baseG: UInt8, baseB: UInt8, baseA: UInt8,
                                        lightR: UInt8, lightG: UInt8, lightB: UInt8, lightA: UInt8,
                                        kind: Creature.Kind) {
        let row = idleRow
        let frameCount = idleFrameCount
        let species = species(for: kind)
        let w = species.width
        let h = species.height

        for frame in 0..<frameCount {
            let frameX = frame * frameSize
            let frameY = row * frameSize
            // Breathing: slight vertical scale oscillation
            let breathOffset = frame % 2 == 0 ? 0 : 1
            drawCreatureSilhouette(into: &pixels, frameX: frameX, frameY: frameY,
                                   width: w, height: h, breathOffset: breathOffset,
                                   baseR: baseR, baseG: baseG, baseB: baseB, baseA: baseA)
        }
    }

    /// Row 1: Walk - 8 frame walk cycle (8 frames)
    private static func generateWalkRow(into pixels: inout [UInt8],
                                        baseR: UInt8, baseG: UInt8, baseB: UInt8, baseA: UInt8,
                                        lightR: UInt8, lightG: UInt8, lightB: UInt8, lightA: UInt8,
                                        kind: Creature.Kind) {
        let row = walkRow
        let frameCount = walkFrameCount
        let species = species(for: kind)
        let w = species.width
        let h = species.height

        for frame in 0..<frameCount {
            let frameX = frame * frameSize
            let frameY = row * frameSize
            // Walk cycle: leg positions alternate
            let legPhase = frame % 4
            let bodyBob = (frame % 2 == 0) ? 0 : 1
            drawCreatureSilhouette(into: &pixels, frameX: frameX, frameY: frameY,
                                   width: w, height: h, breathOffset: bodyBob,
                                   baseR: baseR, baseG: baseG, baseB: baseB, baseA: baseA,
                                   legPhase: legPhase)
        }
    }

    /// Row 2: Attack - windup + strike + recover (4 frames)
    private static func generateAttackRow(into pixels: inout [UInt8],
                                          baseR: UInt8, baseG: UInt8, baseB: UInt8, baseA: UInt8,
                                          lightR: UInt8, lightG: UInt8, lightB: UInt8, lightA: UInt8,
                                          kind: Creature.Kind) {
        let row = attackRow
        let frameCount = attackFrameCount
        let species = species(for: kind)
        let w = species.width
        let h = species.height

        for frame in 0..<frameCount {
            let frameX = frame * frameSize
            let frameY = row * frameSize
            // Attack frames: 0=windup, 1=strike, 2=extend, 3=recover
            drawCreatureSilhouette(into: &pixels, frameX: frameX, frameY: frameY,
                                   width: w, height: h, breathOffset: 0,
                                   baseR: baseR, baseG: baseG, baseB: baseB, baseA: baseA,
                                   legPhase: 0, isAttacking: true, attackFrame: frame)
        }
    }

    /// Row 3: Hurt - flash + recoil (2 frames)
    private static func generateHurtRow(into pixels: inout [UInt8],
                                        baseR: UInt8, baseG: UInt8, baseB: UInt8, baseA: UInt8,
                                        lightR: UInt8, lightG: UInt8, lightB: UInt8, lightA: UInt8,
                                        kind: Creature.Kind) {
        let row = hurtRow
        let frameCount = hurtFrameCount
        let species = species(for: kind)
        let w = species.width
        let h = species.height

        for frame in 0..<frameCount {
            let frameX = frame * frameSize
            let frameY = row * frameSize
            // Hurt: frame 0 = flash (lighter), frame 1 = recoil pose
            let useLight = frame == 0
            let r = useLight ? lightR : baseR
            let g = useLight ? lightG : baseG
            let b = useLight ? lightB : baseB
            let a = useLight ? lightA : baseA
            drawCreatureSilhouette(into: &pixels, frameX: frameX, frameY: frameY,
                                   width: w, height: h, breathOffset: frame,
                                   baseR: r, baseG: g, baseB: b, baseA: a)
        }
    }

    /// Row 4: Death - collapse sequence (6 frames)
    private static func generateDeathRow(into pixels: inout [UInt8],
                                         baseR: UInt8, baseG: UInt8, baseB: UInt8, baseA: UInt8,
                                         lightR: UInt8, lightG: UInt8, lightB: UInt8, lightA: UInt8,
                                         kind: Creature.Kind) {
        let row = deathRow
        let frameCount = deathFrameCount
        let species = species(for: kind)
        let w = species.width
        let h = species.height

        for frame in 0..<frameCount {
            let frameX = frame * frameSize
            let frameY = row * frameSize
            // Death: progressive collapse
            let collapse = min(frame, h - 1)
            drawCreatureSilhouette(into: &pixels, frameX: frameX, frameY: frameY,
                                   width: w, height: max(1, h - collapse), breathOffset: 0,
                                   baseR: baseR, baseG: baseG, baseB: baseB, baseA: baseA)
        }
    }

    /// Draws a creature silhouette into a 16×16 frame.
    private static func drawCreatureSilhouette(into pixels: inout [UInt8],
                                               frameX: Int, frameY: Int,
                                               width: Int, height: Int, breathOffset: Int,
                                               baseR: UInt8, baseG: UInt8, baseB: UInt8, baseA: UInt8,
                                               legPhase: Int = 0, isAttacking: Bool = false, attackFrame: Int = 0) {
        let atlasWidth = Self.atlasWidth
        let frameSize = Self.frameSize

        // Center the creature in the 16×16 frame
        let offsetX = (frameSize - width) / 2
        let offsetY = (frameSize - height) / 2 - breathOffset

        for dy in 0..<height {
            for dx in 0..<width {
                let atlasX = frameX + offsetX + dx
                let atlasY = frameY + offsetY + dy

                // Skip if outside frame bounds
                guard atlasX >= frameX && atlasX < frameX + frameSize &&
                      atlasY >= frameY && atlasY < frameY + frameSize else { continue }

                // Skip legs for certain frames/attacks
                let isLegArea = dy < height / 3
                let isLegFrame = isLegArea && (legPhase == 1 || legPhase == 3)

                // Attack extends forward
                let isAttackArea = isAttacking && dx >= width - 1 && attackFrame >= 1 && attackFrame <= 2

                if isLegFrame && !isAttacking {
                    // Draw leg (darker)
                    let idx = (atlasY * atlasWidth + atlasX) * 4
                    pixels[idx] = UInt8(max(0, Int(baseR) - 30))
                    pixels[idx + 1] = UInt8(max(0, Int(baseG) - 30))
                    pixels[idx + 2] = UInt8(max(0, Int(baseB) - 30))
                    pixels[idx + 3] = baseA
                } else if isAttackArea {
                    // Attack extension (lighter)
                    let idx = (atlasY * atlasWidth + atlasX) * 4
                    let extR = min(255, Int(baseR) + 60)
                    let extG = min(255, Int(baseG) + 60)
                    let extB = min(255, Int(baseB) + 60)
                    pixels[idx] = UInt8(extR)
                    pixels[idx + 1] = UInt8(extG)
                    pixels[idx + 2] = UInt8(extB)
                    pixels[idx + 3] = baseA
                } else {
                    // Main body
                    let idx = (atlasY * atlasWidth + atlasX) * 4
                    pixels[idx] = baseR
                    pixels[idx + 1] = baseG
                    pixels[idx + 2] = baseB
                    pixels[idx + 3] = baseA
                }
            }
        }
    }
}