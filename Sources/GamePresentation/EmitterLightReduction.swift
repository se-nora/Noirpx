import SimulationCore

/// Measurement-only reductions of the per-cell emitter light list, applied
/// between emitter collection and `LightingPass.packedLights`. Only tests and
/// the lighting benchmark call `reduce`; the render path keeps one light per
/// emitting cell (`perCell`).
///
/// An emitter is a source whose (type, colour, radius, intensity, occlusion,
/// softness) equals the light `RenderFrameBuilder` builds for an emitting cell
/// (`FixturePixels.emissiveLight`); every other source (player, spell impact,
/// creature, ambient) passes through unchanged and in order. A non-cell light
/// with exactly that tuple would be treated as an emitter.
///
/// Every reduction is a function of the list alone: no random numbers, no
/// frame index, and no iteration over a dictionary or set.
enum EmitterLightReduction: CaseIterable, Sendable {
    /// The shipping list: one light per emitting cell.
    case perCell
    /// Emitters of one kind in an aligned 2 x 2 world-cell block become one light.
    case block2
    /// Emitters of one kind in an aligned 4 x 4 world-cell block become one light.
    case block4
    /// Emitters whose four edge neighbours are emitters of the same kind are dropped.
    case rimDark
    /// The `rimDark` list; the composite raises emitter texels to `spikeSelfLightFloor`.
    case rimFloor

    /// Self-light floor of `rimFloor`, in light units.
    static let spikeSelfLightFloor: Float = 0.5

    var label: String {
        switch self {
        case .perCell: return "shipping"
        case .block2: return "block2"
        case .block4: return "block4"
        case .rimDark: return "rim-dark"
        case .rimFloor: return "rim-floor"
        }
    }

    /// Edge length in cells of the merge block, or nil for a non-block variant.
    var blockSize: Int? {
        switch self {
        case .block2: return 2
        case .block4: return 4
        case .perCell, .rimDark, .rimFloor: return nil
        }
    }

    /// Light-map floor of emitter texels, or nil when the light map is used as is.
    var selfLightFloor: Float? {
        self == .rimFloor ? Self.spikeSelfLightFloor : nil
    }

    func reduce(_ sources: [RenderLightSource]) -> [RenderLightSource] {
        switch self {
        case .perCell:
            return sources
        case .block2:
            return Self.mergeBlocks(sources, size: 2)
        case .block4:
            return Self.mergeBlocks(sources, size: 4)
        case .rimDark, .rimFloor:
            return Self.dropInterior(sources)
        }
    }

    /// Light-map texel index (`y * width + x`) of every emitter in `sources`, in
    /// input order, projected as `LightingPass.packedLights` projects lights;
    /// emitters outside the `width` x `height` grid are skipped.
    static func emitterTexels(
        of sources: [RenderLightSource],
        camera: RenderCamera,
        width: Int,
        height: Int
    ) -> [Int] {
        let cameraX = Double(camera.position.x.rounded())
        let cameraY = Double(camera.position.y.rounded())
        var texels: [Int] = []
        for source in sources where kindIndex(of: source) != nil {
            let x = Int(Double(source.position.x) - cameraX) + width / 2
            let y = height / 2 - 1 - Int(Double(source.position.y) - cameraY)
            guard x >= 0, x < width, y >= 0, y < height else { continue }
            texels.append(y * width + x)
        }
        return texels
    }

    /// Raises the RGB of each listed texel of an RGBA light map to at least
    /// `floor` (rounded to a byte as the light map rounds) and sets its alpha
    /// to 255.
    static func applySelfLightFloor(_ floor: Float, texels: [Int], to lightMap: inout [UInt8]) {
        let floorByte = UInt8((min(1, max(0, floor)) * 255).rounded(.toNearestOrEven))
        for texel in texels {
            let offset = texel * 4
            for channel in offset..<(offset + 3) {
                lightMap[channel] = max(lightMap[channel], floorByte)
            }
            lightMap[offset + 3] = 255
        }
    }

    // MARK: - Emitter kinds

    /// The light parameters one emitting cell produces.
    private struct EmitterKind: Equatable, Sendable {
        let type: RenderLightSource.LightType
        let color: SIMD3<Float>
        let radius: Float
        let intensity: Float
        let castsOcclusion: Bool
        let shadowSoftness: Float

        init(type: RenderLightSource.LightType, color: SIMD3<Float>, radius: Float, intensity: Float,
             castsOcclusion: Bool, shadowSoftness: Float) {
            self.type = type
            self.color = color
            self.radius = radius
            self.intensity = intensity
            self.castsOcclusion = castsOcclusion
            self.shadowSoftness = shadowSoftness
        }

        init(_ source: RenderLightSource) {
            self.init(type: source.type, color: source.color, radius: source.radius, intensity: source.intensity,
                      castsOcclusion: source.castsOcclusion, shadowSoftness: source.shadowSoftness)
        }
    }

    /// Every distinct emitter kind, first seen over `Material.allCases` x
    /// not burning, burning.
    private static let kinds: [EmitterKind] = {
        var kinds: [EmitterKind] = []
        for material in Material.allCases {
            for burning in [false, true] {
                guard let emission = FixturePixels.emissiveLight(material: material, isBurning: burning) else {
                    continue
                }
                let kind = EmitterKind(
                    type: RenderLightSource.LightType.emissiveMaterialType(material) ?? .point,
                    color: SIMD3<Float>(emission.r, emission.g, emission.b),
                    radius: emission.radius,
                    intensity: emission.intensity,
                    castsOcclusion: true,
                    shadowSoftness: RenderLightSource.defaultShadowSoftness
                )
                if !kinds.contains(kind) {
                    kinds.append(kind)
                }
            }
        }
        return kinds
    }()

    private static func kindIndex(of source: RenderLightSource) -> Int? {
        kinds.firstIndex(of: EmitterKind(source))
    }

    // MARK: - Blocks

    /// Merges emitters of one kind inside each aligned `size` x `size` world-cell
    /// block into one light, emitted where the block's first member stood in
    /// the list, with that member's id: position the centroid rounded per axis,
    /// intensity the sum over members, radius the kind's radius plus the
    /// largest distance from that position to a member cell.
    private static func mergeBlocks(_ sources: [RenderLightSource], size: Int) -> [RenderLightSource] {
        struct BlockKey: Hashable {
            let kind: Int
            let x: Int
            let y: Int
        }
        struct Group {
            let kind: Int
            let firstSource: Int
            var members: [CellPosition]
            var sumX: Int
            var sumY: Int
            var intensity: Float
        }
        var groups: [Group] = []
        var groupOfKey: [BlockKey: Int] = [:]
        var groupOfSource = [Int?](repeating: nil, count: sources.count)
        for (index, source) in sources.enumerated() {
            guard let kind = kindIndex(of: source) else { continue }
            let position = source.position
            let key = BlockKey(kind: kind, x: floorDivide(position.x, size), y: floorDivide(position.y, size))
            if let group = groupOfKey[key] {
                groups[group].members.append(position)
                groups[group].sumX += position.x
                groups[group].sumY += position.y
                groups[group].intensity += source.intensity
                groupOfSource[index] = group
            } else {
                groupOfKey[key] = groups.count
                groupOfSource[index] = groups.count
                groups.append(Group(
                    kind: kind,
                    firstSource: index,
                    members: [position],
                    sumX: position.x,
                    sumY: position.y,
                    intensity: source.intensity
                ))
            }
        }

        var merged: [RenderLightSource] = []
        merged.reserveCapacity(sources.count)
        for (index, source) in sources.enumerated() {
            guard let groupIndex = groupOfSource[index] else {
                merged.append(source)
                continue
            }
            let group = groups[groupIndex]
            guard group.firstSource == index else { continue }
            let count = group.members.count
            let center = CellPosition(
                x: floorDivide(2 * group.sumX + count, 2 * count),
                y: floorDivide(2 * group.sumY + count, 2 * count)
            )
            var reach: Float = 0
            for member in group.members {
                let deltaX = Float(member.x - center.x)
                let deltaY = Float(member.y - center.y)
                reach = max(reach, (deltaX * deltaX + deltaY * deltaY).squareRoot())
            }
            let kind = kinds[group.kind]
            merged.append(RenderLightSource(
                id: source.id,
                type: kind.type,
                position: center,
                color: kind.color,
                radius: kind.radius + reach,
                castsOcclusion: kind.castsOcclusion,
                intensity: group.intensity,
                shadowSoftness: kind.shadowSoftness
            ))
        }
        return merged
    }

    /// `value / divisor` rounded toward negative infinity; `divisor` > 0.
    private static func floorDivide(_ value: Int, _ divisor: Int) -> Int {
        let quotient = value / divisor
        return value % divisor < 0 ? quotient - 1 : quotient
    }

    // MARK: - Rim

    /// Drops each emitter whose four edge neighbours are emitters of the same
    /// kind in `sources`; a neighbour missing from the list keeps the light.
    private static func dropInterior(_ sources: [RenderLightSource]) -> [RenderLightSource] {
        let sourceKinds = sources.map(kindIndex(of:))
        var kindAt: [CellPosition: Int] = [:]
        for (index, source) in sources.enumerated() {
            guard let kind = sourceKinds[index], kindAt[source.position] == nil else { continue }
            kindAt[source.position] = kind
        }
        var kept: [RenderLightSource] = []
        kept.reserveCapacity(sources.count)
        for (index, source) in sources.enumerated() {
            if let kind = sourceKinds[index] {
                let position = source.position
                let neighbours = [
                    CellPosition(x: position.x - 1, y: position.y),
                    CellPosition(x: position.x + 1, y: position.y),
                    CellPosition(x: position.x, y: position.y - 1),
                    CellPosition(x: position.x, y: position.y + 1)
                ]
                if neighbours.allSatisfy({ kindAt[$0] == kind }) { continue }
            }
            kept.append(source)
        }
        return kept
    }
}
