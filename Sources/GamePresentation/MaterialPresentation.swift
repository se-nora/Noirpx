import SimulationCore

/// How one material looks, glows and is named. One row per Material.
///
/// Every presentation reader (overlay colour, cell palettes, shimmer, emissive
/// light, optics, light category, wand name, accessibility name) derives its
/// values from this table. `row(for:)` has no default case, so a new material
/// fails the build until it has a row.
///
/// Static-init rule: `row(for:)` touches no `FixturePixels` or `MaterialOptics`
/// static, only the `MaterialOptics` initializer, so the lazily built tables
/// that read `all` never form an initialization cycle.
struct MaterialPresentation: Sendable {
    typealias EmissiveLight = (r: Float, g: Float, b: Float, intensity: Float, radius: Float)

    let overlayColor: UInt32            // 0xAABBGGRR, projectiles/debris/flash
    let palette: [UInt32]?              // 4 entries; nil only for .empty
    let burningPalette: [UInt32]?       // a burning cell uses it AND shimmers; nil: burning looks unlit
    let shimmers: Bool
    let emissiveLight: EmissiveLight?   // emitted in any thermal state
    let burningEmissiveLight: EmissiveLight? // emitted while burning; nil: emissiveLight
    let optics: MaterialOptics
    let lightType: RenderLightSource.LightType?
    let wandName: String                // wand, brush title, probe
    let accessibilityName: String       // VoiceOver labels and hints

    init(
        overlayColor: UInt32,
        palette: [UInt32]?,
        burningPalette: [UInt32]? = nil,
        shimmers: Bool = false,
        emissiveLight: EmissiveLight? = nil,
        burningEmissiveLight: EmissiveLight? = nil,
        optics: MaterialOptics,
        lightType: RenderLightSource.LightType? = nil,
        wandName: String,
        accessibilityName: String
    ) {
        self.overlayColor = overlayColor
        self.palette = palette
        self.burningPalette = burningPalette
        self.shimmers = shimmers
        self.emissiveLight = emissiveLight
        self.burningEmissiveLight = burningEmissiveLight
        self.optics = optics
        self.lightType = lightType
        self.wandName = wandName
        self.accessibilityName = accessibilityName
    }

    /// Every row, indexed by Material.rawValue. Preconditions: raw values run
    /// contiguously from 0 in case order; every palette has 4 entries.
    static let all: [MaterialPresentation] = {
        let materials = Material.allCases
        precondition(
            materials.enumerated().allSatisfy { Int($0.element.rawValue) == $0.offset },
            "Material raw values must run contiguously from 0 in case order"
        )
        let rows = materials.map(row(for:))
        precondition(
            rows.allSatisfy { ($0.palette?.count ?? 4) == 4 && ($0.burningPalette?.count ?? 4) == 4 },
            "Every material palette must have 4 entries"
        )
        return rows
    }()

    @inline(__always)
    static func of(_ material: Material) -> MaterialPresentation {
        all[Int(material.rawValue)]
    }

    /// One value per material, indexed by Material.rawValue.
    static func table<Value>(_ value: (MaterialPresentation) -> Value) -> [Value] {
        all.map(value)
    }

    private static func row(for material: Material) -> MaterialPresentation {
        switch material {
        case .empty:
            return MaterialPresentation(
                overlayColor: 0xffffffff,  // RGB (255, 255, 255)
                palette: nil,
                optics: MaterialOptics(nil, .one),  // air
                wandName: "Erase",
                accessibilityName: "Erase"
            )
        case .solid:
            return MaterialPresentation(
                overlayColor: 0xff808080,  // RGB (128, 128, 128)
                palette: [0xff8b7970, 0xff948279, 0xff7a6d64, 0xff82756c],
                optics: MaterialOptics(1, .one),  // rock: light dies a few cells past the face
                wandName: "Rock",
                accessibilityName: "Solid"
            )
        case .sand:
            return MaterialPresentation(
                overlayColor: 0xff3fd0f4,  // RGB (244, 208, 63)
                palette: [0xff6dc1eb, 0xff7acae6, 0xff5db3dc, 0xff65b8e1],
                optics: MaterialOptics(1.5, .one),  // loose grains leave small gaps
                wandName: "Sand",
                accessibilityName: "Sand"
            )
        case .water:
            return MaterialPresentation(
                overlayColor: 0xffdb9834,  // RGB (52, 152, 219)
                palette: [0xffe09c42, 0xffe8a852, 0xffd48e38, 0xffdc9548],
                shimmers: true,
                optics: MaterialOptics(  // clearest liquid, glints blue
                    8,
                    SIMD3(0.981, 0.989, 1.000),
                    refractiveIndex: 1.33,
                    reflectionTint: SIMD3(0.3, 0.5, 1.0)
                ),
                wandName: "Water",
                accessibilityName: "Water"
            )
        case .fire:
            return MaterialPresentation(
                overlayColor: 0xff3c4ce7,  // RGB (231, 76, 60)
                palette: [0xff3269ff, 0xff4a7aff, 0xff2a5ae6, 0xff3c6eff],
                shimmers: true,
                emissiveLight: (1.00, 0.45, 0.10, 0.08, 8),
                optics: MaterialOptics(nil, .one),  // flame emits light; it does not block it
                lightType: .fire,
                wandName: "Fire",
                accessibilityName: "Fire"
            )
        case .pitch:
            return MaterialPresentation(
                overlayColor: 0xff2c2c2c,  // RGB (44, 44, 44)
                palette: [0xffad5983, 0xffb8648e, 0xffa24e78, 0xffa8567d],
                burningPalette: [0xff44baff, 0xff5ac4ff, 0xff3ab0f0, 0xff4eb3f7],
                burningEmissiveLight: (1.00, 0.60, 0.20, 0.08, 8),
                optics: MaterialOptics(1, .one),  // black tar absorbs like rock
                lightType: .fire,
                wandName: "Pitch",
                accessibilityName: "Pitch"
            )
        case .oil:
            return MaterialPresentation(
                overlayColor: 0xff438c9b,  // RGB (155, 140, 67)
                palette: [0xff438c9b, 0xff4e97a6, 0xff3a8190, 0xff408996],
                burningPalette: [0xff37aaff, 0xff4db4ff, 0xff2da0e6, 0xff42aaff],
                burningEmissiveLight: (1.00, 0.60, 0.20, 0.08, 8),
                optics: MaterialOptics(4, SIMD3(1.000, 0.990, 0.980)),  // dark liquid
                lightType: .fire,
                wandName: "Lamp oil",
                accessibilityName: "Oil"
            )
        case .steam:
            return MaterialPresentation(
                overlayColor: 0xffe8e8ff,  // RGB (255, 232, 232)
                palette: [0xffe8e8ff, 0xfff0f0ff, 0xffdcdcff, 0xffe2e2ff],
                shimmers: true,
                optics: MaterialOptics(nil, SIMD3(0.990, 0.990, 1.000)),  // thin vapour: tints, does not dim
                wandName: "Steam",
                accessibilityName: "Steam"
            )
        case .lava:
            return MaterialPresentation(
                overlayColor: 0xff3344ff,  // RGB (255, 68, 51)
                palette: [0xff3344ff, 0xff4455ff, 0xff2d3de6, 0xff3b4aff],
                shimmers: true,
                emissiveLight: (1.00, 0.35, 0.05, 0.05, 6),
                optics: MaterialOptics(4, SIMD3(1.000, 0.850, 0.750)),  // thick glowing melt
                lightType: .lava,
                wandName: "Lava",
                accessibilityName: "Lava"
            )
        case .acid:
            return MaterialPresentation(
                overlayColor: 0xff33cc55,  // RGB (85, 204, 51)
                palette: [0xff33cc55, 0xff44d466, 0xff2dc34d, 0xff3fc95a],
                shimmers: true,
                optics: MaterialOptics(6, SIMD3(0.980, 1.000, 0.980)),  // thin chemical liquid
                wandName: "Acid",
                accessibilityName: "Acid"
            )
        case .blood:
            return MaterialPresentation(
                overlayColor: 0xff332288,  // RGB (136, 34, 51)
                palette: [0xff332288, 0xff443399, 0xff2d1e7a, 0xff3a2a8f],
                shimmers: true,
                optics: MaterialOptics(4, SIMD3(1.000, 0.900, 0.900)),  // dark liquid
                wandName: "Blood",
                accessibilityName: "Blood"
            )
        case .slime:
            return MaterialPresentation(
                overlayColor: 0xff55dd88,  // RGB (136, 221, 85)
                palette: [0xff55dd88, 0xff66e399, 0xff4dd37e, 0xff5ad885],
                shimmers: true,
                optics: MaterialOptics(5, SIMD3(0.982, 1.000, 0.982)),  // murky gel
                wandName: "Slime",
                accessibilityName: "Slime"
            )
        case .ice:
            return MaterialPresentation(
                overlayColor: 0xffeeddaa,  // RGB (170, 221, 238)
                palette: [0xffeeddaa, 0xfff2e2b3, 0xffe4d2a0, 0xffebdfad],
                optics: MaterialOptics(3, SIMD3(0.990, 0.996, 1.000)),  // translucent solid
                wandName: "Ice",
                accessibilityName: "Ice"
            )
        case .gunpowder:
            return MaterialPresentation(
                overlayColor: 0xff555555,  // RGB (85, 85, 85)
                palette: [0xff555555, 0xff5e5e5e, 0xff4d4d4d, 0xff535353],
                optics: MaterialOptics(1.5, .one),  // loose powder, like sand
                wandName: "Gunpowder",
                accessibilityName: "Gunpowder"
            )
        case .gold:
            return MaterialPresentation(
                overlayColor: 0xff33ccff,  // RGB (255, 204, 51)
                palette: goldPalette,
                optics: MaterialOptics(1, .one),  // dense metal ore
                wandName: "Gold",
                accessibilityName: "Gold"
            )
        case .magicLiquid:
            return MaterialPresentation(
                overlayColor: 0xffcc3399,  // RGB (153, 51, 204)
                palette: [0xffcc3399, 0xffd444a4, 0xffc22e90, 0xffcb3a9c],
                shimmers: true,
                emissiveLight: (0.70, 0.20, 1.00, 0.08, 6),
                optics: MaterialOptics(6, SIMD3(1.000, 0.980, 1.000)),  // luminous liquid
                lightType: .spell,
                wandName: "Magic liquid",
                accessibilityName: "Magic Liquid"
            )
        case .sanctuaryWall:
            return MaterialPresentation(
                overlayColor: 0xff808080,  // RGB (128, 128, 128)
                palette: [0xffa9b4c2, 0xffb3bdca, 0xff98a4b4, 0xffa1acbb],  // pale warm stone, stands out from rock
                optics: MaterialOptics(1, .one),  // built stone, as dense as rock
                wandName: "Sanctuary wall",
                accessibilityName: "Sanctuary Wall"
            )
        case .crystal:
            return MaterialPresentation(
                overlayColor: 0xffff6699,  // RGB (153, 102, 255)
                palette: goldPalette,
                optics: MaterialOptics(3, SIMD3(1.000, 0.980, 0.995)),  // translucent mineral
                wandName: "Crystal",
                accessibilityName: "Crystal"
            )
        case .corpse:
            return MaterialPresentation(
                overlayColor: 0xff3a3a8c,  // RGB (140, 58, 58)
                palette: [0xff3a3a8c, 0xff34347e, 0xff40409a, 0xff383886],
                optics: MaterialOptics(1.5, .one),  // packed remains, like sand
                wandName: "Corpse",
                accessibilityName: "Corpse"
            )
        case .bone:
            return MaterialPresentation(
                overlayColor: 0xffd8e4ec,  // RGB (236, 228, 216)
                palette: [0xffd8e4ec, 0xffcfdce4, 0xffe0eaf0, 0xffd4e0e8],
                optics: MaterialOptics(1.5, .one),  // loose gibs, like sand
                wandName: "Bone",
                accessibilityName: "Bone"
            )
        case .ash:
            return MaterialPresentation(
                overlayColor: 0xff7a7d80,  // RGB (128, 125, 122)
                palette: [0xff7a7d80, 0xff72757a, 0xff82858a, 0xff787b7e],
                optics: MaterialOptics(2, .one),  // light flakes leave wider gaps
                wandName: "Ash",
                accessibilityName: "Ash"
            )
        case .topsoil:
            return MaterialPresentation(
                overlayColor: 0xff2e3d4a,  // RGB (74, 61, 46)
                palette: [0xff2e3d4a, 0xff334455, 0xff27333f, 0xff2a3a48],
                optics: MaterialOptics(1.5, .one),  // loose soil, like sand
                wandName: "Topsoil",
                accessibilityName: "Topsoil"
            )
        case .sandstone:
            return MaterialPresentation(
                overlayColor: 0xff88aacc,  // RGB (204, 170, 136)
                palette: [0xff88aacc, 0xff99bbdd, 0xff7a9bb8, 0xff82a4c8],
                optics: MaterialOptics(1, .one),  // sedimentary rock, like solid
                wandName: "Sandstone",
                accessibilityName: "Sandstone"
            )
        case .denseRock:
            return MaterialPresentation(
                overlayColor: 0xff554433,  // RGB (51, 68, 85)
                palette: [0xff554433, 0xff5f4e3d, 0xff4a3a2a, 0xff524131],
                optics: MaterialOptics(1, .one),  // hard rock, like solid
                wandName: "Dense rock",
                accessibilityName: "Dense Rock"
            )
        case .volcanicRock:
            return MaterialPresentation(
                overlayColor: 0xff55334a,  // RGB (74, 51, 85)
                palette: [0xff55334a, 0xff663d55, 0xff4a2e3d, 0xff583848],
                optics: MaterialOptics(1, .one),  // lava-adjacent rock, like solid
                wandName: "Volcanic rock",
                accessibilityName: "Volcanic Rock"
            )
        case .permafrost:
            return MaterialPresentation(
                overlayColor: 0xffffeecc,  // RGB (204, 238, 255)
                palette: [0xffffeecc, 0xfffff2d5, 0xfff0e6c2, 0xffffeecc],
                optics: MaterialOptics(3, SIMD3(0.990, 0.996, 1.000)),  // frozen ground, like ice
                wandName: "Permafrost",
                accessibilityName: "Permafrost"
            )
        case .coal:
            return MaterialPresentation(
                overlayColor: 0xff1a1a1a,  // RGB (26, 26, 26)
                palette: [0xff1a1a1a, 0xff222222, 0xff141414, 0xff1c1c1c],
                burningEmissiveLight: (1.00, 0.45, 0.10, 0.08, 8),
                optics: MaterialOptics(1.5, .one),  // loose carbon, like ash/sand
                lightType: .fire,
                wandName: "Coal",
                accessibilityName: "Coal"
            )
        case .wood:
            return MaterialPresentation(
                overlayColor: 0xff22334a,  // RGB (74, 51, 34)
                palette: [0xff22334a, 0xff334455, 0xff1e2a3d, 0xff283344],
                burningEmissiveLight: (1.00, 0.45, 0.10, 0.08, 8),
                optics: MaterialOptics(1.5, .one),  // fibrous solid, like corpse/bone
                lightType: .fire,
                wandName: "Wood",
                accessibilityName: "Wood"
            )
        case .metal:
            return MaterialPresentation(
                overlayColor: 0xffcca888,  // RGB (136, 168, 204)
                palette: [0xffcca888, 0xffddbb99, 0xffb89b7a, 0xffc8a482],
                optics: MaterialOptics(1, .one),  // dense metal, like gold
                wandName: "Metal",
                accessibilityName: "Metal"
            )
        case .glass:
            return MaterialPresentation(
                overlayColor: 0xffffffee,  // RGB (238, 255, 255)
                palette: [0xffffffee, 0xfffffff5, 0xffffffe6, 0xffffffee],
                shimmers: true,
                optics: MaterialOptics(4, SIMD3(0.980, 0.990, 1.000)),  // semi-transparent, refracts like water
                wandName: "Glass",
                accessibilityName: "Glass"
            )
        }
    }

    /// Shared by .gold and .crystal.
    private static let goldPalette: [UInt32] = [0xff33ccff, 0xff44d4ff, 0xff2dc3f0, 0xff3fc9f7]
}
