import SimulationCore

extension RenderWitch {
    /// The witch drawn where no run publishes one: idle at `position`, facing
    /// right, with her wand.
    static func idle(at position: CellPosition) -> RenderWitch {
        RenderWitch(WitchBody(at: position))
    }

    /// The world cell that holds the tip of the wand in her hand, the cell the
    /// centre of the drawn glow lies in; nil while she holds none.
    var wandTipCell: CellPosition? {
        guard isWandHeld else { return nil }
        let tip = joints[WitchRig.Joint.wandTip.rawValue]
        // The arithmetic shift floors below zero too, as the drawn picture does.
        return CellPosition(x: Int(tip.x >> 8), y: Int(tip.y >> 8))
    }
}

extension RenderLightSource {
    /// Beside the player light (0) and the ambient light (1), below the emissive
    /// cells (1000 and up).
    static let wandLightId: UInt64 = 2
    static let wandLightColor = SIMD3<Float>(0.2, 0.55, 1.0)
    static let wandLightIntensity: Float = 0.4
    static let wandLightRadius: Float = 8

    /// The light at the tip of the wand `witch` holds; nil while she holds none.
    static func wandLight(of witch: RenderWitch) -> RenderLightSource? {
        witch.wandTipCell.map { cell in
            RenderLightSource(
                id: wandLightId,
                type: .player,
                position: cell,
                color: wandLightColor,
                radius: wandLightRadius,
                castsOcclusion: true,
                intensity: wandLightIntensity,
                shadowSoftness: defaultShadowSoftness
            )
        }
    }
}

extension RenderFrame {
    /// `lightSources` with the wand light at the tip of the witch that
    /// `drawnWitch` returns for the same arguments, so light and sprite move
    /// together. Every other light stays at this tick, and a frame without a
    /// wand light gets none.
    public func drawnLightSources(previous: RenderFrame?, alpha: Float) -> [RenderLightSource] {
        guard let index = lightSources.firstIndex(where: {
            $0.id == RenderLightSource.wandLightId && $0.type == .player
        }) else { return lightSources }
        var lights = lightSources
        if let wandLight = RenderLightSource.wandLight(of: drawnWitch(previous: previous, alpha: alpha)) {
            lights[index] = wandLight
        } else {
            lights.remove(at: index)
        }
        return lights
    }
}
