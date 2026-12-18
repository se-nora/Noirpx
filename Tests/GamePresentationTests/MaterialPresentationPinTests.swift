import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// Pins every material's presentation values: overlay colour, cell palettes,
/// shimmer, emissive light, optics, light category and display names. The
/// literals were recorded from the readers before the presentation table
/// existed; they are not derived from any table.
final class MaterialPresentationPinTests: XCTestCase {

    struct Expected {
        let overlayColor: UInt32
        let palette: [UInt32]
        let burningPalette: [UInt32]
        let hasPalettePointer: Bool
        let shimmers: Bool
        let shimmersWhileBurning: Bool
        let light: [Float]?
        let burningLight: [Float]?
        let penetrationDepth: Float?
        let transmission: SIMD3<Float>
        let refractiveIndex: Float
        let reflectionTint: SIMD3<Float>
        let lightType: RenderLightSource.LightType?
        let wandName: String
        let materialName: String
        let accessibilityLabel: String
        let accessibilityHint: String
    }

    static let expected: [Material: Expected] = [
        .empty: Expected(
            overlayColor: 0xffffffff,
            palette: [0x00000000, 0x00000000, 0x00000000, 0x00000000],
            burningPalette: [0x00000000, 0x00000000, 0x00000000, 0x00000000],
            hasPalettePointer: false,
            shimmers: false,
            shimmersWhileBurning: false,
            light: nil,
            burningLight: nil,
            penetrationDepth: nil,
            transmission: SIMD3<Float>(1.0, 1.0, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Erase",
            materialName: "Empty",
            accessibilityLabel: "Erase material",
            accessibilityHint: "Selects Erase as the brush material"
        ),
        .solid: Expected(
            overlayColor: 0xff808080,
            palette: [0xff8b7970, 0xff948279, 0xff7a6d64, 0xff82756c],
            burningPalette: [0xff8b7970, 0xff948279, 0xff7a6d64, 0xff82756c],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: false,
            light: nil,
            burningLight: nil,
            penetrationDepth: 1.0,
            transmission: SIMD3<Float>(1.0, 1.0, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Rock",
            materialName: "Rock",
            accessibilityLabel: "Solid material",
            accessibilityHint: "Selects Solid as the brush material"
        ),
        .sand: Expected(
            overlayColor: 0xff3fd0f4,
            palette: [0xff6dc1eb, 0xff7acae6, 0xff5db3dc, 0xff65b8e1],
            burningPalette: [0xff6dc1eb, 0xff7acae6, 0xff5db3dc, 0xff65b8e1],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: false,
            light: nil,
            burningLight: nil,
            penetrationDepth: 1.5,
            transmission: SIMD3<Float>(1.0, 1.0, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Sand",
            materialName: "Sand",
            accessibilityLabel: "Sand material",
            accessibilityHint: "Selects Sand as the brush material"
        ),
        .water: Expected(
            overlayColor: 0xffdb9834,
            palette: [0xffe09c42, 0xffe8a852, 0xffd48e38, 0xffdc9548],
            burningPalette: [0xffe09c42, 0xffe8a852, 0xffd48e38, 0xffdc9548],
            hasPalettePointer: true,
            shimmers: true,
            shimmersWhileBurning: true,
            light: nil,
            burningLight: nil,
            penetrationDepth: 8.0,
            transmission: SIMD3<Float>(0.981, 0.989, 1.0),
            refractiveIndex: 1.33,
            reflectionTint: SIMD3<Float>(0.3, 0.5, 1.0),
            lightType: nil,
            wandName: "Water",
            materialName: "Water",
            accessibilityLabel: "Water material",
            accessibilityHint: "Selects Water as the brush material"
        ),
        .fire: Expected(
            overlayColor: 0xff3c4ce7,
            palette: [0xff3269ff, 0xff4a7aff, 0xff2a5ae6, 0xff3c6eff],
            burningPalette: [0xff3269ff, 0xff4a7aff, 0xff2a5ae6, 0xff3c6eff],
            hasPalettePointer: true,
            shimmers: true,
            shimmersWhileBurning: true,
            light: [1.0, 0.45, 0.1, 0.08, 8.0],
            burningLight: [1.0, 0.45, 0.1, 0.08, 8.0],
            penetrationDepth: nil,
            transmission: SIMD3<Float>(1.0, 1.0, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: .fire,
            wandName: "Fire",
            materialName: "Fire",
            accessibilityLabel: "Fire material",
            accessibilityHint: "Selects Fire as the brush material"
        ),
        .pitch: Expected(
            overlayColor: 0xff2c2c2c,
            palette: [0xffad5983, 0xffb8648e, 0xffa24e78, 0xffa8567d],
            burningPalette: [0xff44baff, 0xff5ac4ff, 0xff3ab0f0, 0xff4eb3f7],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: true,
            light: nil,
            burningLight: [1.0, 0.6, 0.2, 0.08, 8.0],
            penetrationDepth: 1.0,
            transmission: SIMD3<Float>(1.0, 1.0, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: .fire,
            wandName: "Pitch",
            materialName: "Pitch",
            accessibilityLabel: "Pitch material",
            accessibilityHint: "Selects Pitch as the brush material"
        ),
        .oil: Expected(
            overlayColor: 0xff438c9b,
            palette: [0xff438c9b, 0xff4e97a6, 0xff3a8190, 0xff408996],
            burningPalette: [0xff37aaff, 0xff4db4ff, 0xff2da0e6, 0xff42aaff],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: true,
            light: nil,
            burningLight: [1.0, 0.6, 0.2, 0.08, 8.0],
            penetrationDepth: 4.0,
            transmission: SIMD3<Float>(1.0, 0.99, 0.98),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: .fire,
            wandName: "Lamp oil",
            materialName: "Lamp oil",
            accessibilityLabel: "Oil material",
            accessibilityHint: "Selects Oil as the brush material"
        ),
        .steam: Expected(
            overlayColor: 0xffe8e8ff,
            palette: [0xffe8e8ff, 0xfff0f0ff, 0xffdcdcff, 0xffe2e2ff],
            burningPalette: [0xffe8e8ff, 0xfff0f0ff, 0xffdcdcff, 0xffe2e2ff],
            hasPalettePointer: true,
            shimmers: true,
            shimmersWhileBurning: true,
            light: nil,
            burningLight: nil,
            penetrationDepth: nil,
            transmission: SIMD3<Float>(0.99, 0.99, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Steam",
            materialName: "Steam",
            accessibilityLabel: "Steam material",
            accessibilityHint: "Selects Steam as the brush material"
        ),
        .lava: Expected(
            overlayColor: 0xff3344ff,
            palette: [0xff3344ff, 0xff4455ff, 0xff2d3de6, 0xff3b4aff],
            burningPalette: [0xff3344ff, 0xff4455ff, 0xff2d3de6, 0xff3b4aff],
            hasPalettePointer: true,
            shimmers: true,
            shimmersWhileBurning: true,
            light: [1.0, 0.35, 0.05, 0.05, 6.0],
            burningLight: [1.0, 0.35, 0.05, 0.05, 6.0],
            penetrationDepth: 4.0,
            transmission: SIMD3<Float>(1.0, 0.85, 0.75),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: .lava,
            wandName: "Lava",
            materialName: "Lava",
            accessibilityLabel: "Lava material",
            accessibilityHint: "Selects Lava as the brush material"
        ),
        .acid: Expected(
            overlayColor: 0xff33cc55,
            palette: [0xff33cc55, 0xff44d466, 0xff2dc34d, 0xff3fc95a],
            burningPalette: [0xff33cc55, 0xff44d466, 0xff2dc34d, 0xff3fc95a],
            hasPalettePointer: true,
            shimmers: true,
            shimmersWhileBurning: true,
            light: nil,
            burningLight: nil,
            penetrationDepth: 6.0,
            transmission: SIMD3<Float>(0.98, 1.0, 0.98),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Acid",
            materialName: "Acid",
            accessibilityLabel: "Acid material",
            accessibilityHint: "Selects Acid as the brush material"
        ),
        .blood: Expected(
            overlayColor: 0xff332288,
            palette: [0xff332288, 0xff443399, 0xff2d1e7a, 0xff3a2a8f],
            burningPalette: [0xff332288, 0xff443399, 0xff2d1e7a, 0xff3a2a8f],
            hasPalettePointer: true,
            shimmers: true,
            shimmersWhileBurning: true,
            light: nil,
            burningLight: nil,
            penetrationDepth: 4.0,
            transmission: SIMD3<Float>(1.0, 0.9, 0.9),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Blood",
            materialName: "Blood",
            accessibilityLabel: "Blood material",
            accessibilityHint: "Selects Blood as the brush material"
        ),
        .slime: Expected(
            overlayColor: 0xff55dd88,
            palette: [0xff55dd88, 0xff66e399, 0xff4dd37e, 0xff5ad885],
            burningPalette: [0xff55dd88, 0xff66e399, 0xff4dd37e, 0xff5ad885],
            hasPalettePointer: true,
            shimmers: true,
            shimmersWhileBurning: true,
            light: nil,
            burningLight: nil,
            penetrationDepth: 5.0,
            transmission: SIMD3<Float>(0.982, 1.0, 0.982),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Slime",
            materialName: "Slime",
            accessibilityLabel: "Slime material",
            accessibilityHint: "Selects Slime as the brush material"
        ),
        .ice: Expected(
            overlayColor: 0xffeeddaa,
            palette: [0xffeeddaa, 0xfff2e2b3, 0xffe4d2a0, 0xffebdfad],
            burningPalette: [0xffeeddaa, 0xfff2e2b3, 0xffe4d2a0, 0xffebdfad],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: false,
            light: nil,
            burningLight: nil,
            penetrationDepth: 3.0,
            transmission: SIMD3<Float>(0.99, 0.996, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Ice",
            materialName: "Ice",
            accessibilityLabel: "Ice material",
            accessibilityHint: "Selects Ice as the brush material"
        ),
        .gunpowder: Expected(
            overlayColor: 0xff555555,
            palette: [0xff555555, 0xff5e5e5e, 0xff4d4d4d, 0xff535353],
            burningPalette: [0xff555555, 0xff5e5e5e, 0xff4d4d4d, 0xff535353],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: false,
            light: nil,
            burningLight: nil,
            penetrationDepth: 1.5,
            transmission: SIMD3<Float>(1.0, 1.0, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Gunpowder",
            materialName: "Gunpowder",
            accessibilityLabel: "Gunpowder material",
            accessibilityHint: "Selects Gunpowder as the brush material"
        ),
        .gold: Expected(
            overlayColor: 0xff33ccff,
            palette: [0xff33ccff, 0xff44d4ff, 0xff2dc3f0, 0xff3fc9f7],
            burningPalette: [0xff33ccff, 0xff44d4ff, 0xff2dc3f0, 0xff3fc9f7],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: false,
            light: nil,
            burningLight: nil,
            penetrationDepth: 1.0,
            transmission: SIMD3<Float>(1.0, 1.0, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Gold",
            materialName: "Gold",
            accessibilityLabel: "Gold material",
            accessibilityHint: "Selects Gold as the brush material"
        ),
        .magicLiquid: Expected(
            overlayColor: 0xffcc3399,
            palette: [0xffcc3399, 0xffd444a4, 0xffc22e90, 0xffcb3a9c],
            burningPalette: [0xffcc3399, 0xffd444a4, 0xffc22e90, 0xffcb3a9c],
            hasPalettePointer: true,
            shimmers: true,
            shimmersWhileBurning: true,
            light: [0.7, 0.2, 1.0, 0.08, 6.0],
            burningLight: [0.7, 0.2, 1.0, 0.08, 6.0],
            penetrationDepth: 6.0,
            transmission: SIMD3<Float>(1.0, 0.98, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: .spell,
            wandName: "Magic liquid",
            materialName: "Magic liquid",
            accessibilityLabel: "Magic Liquid material",
            accessibilityHint: "Selects Magic Liquid as the brush material"
        ),
        .sanctuaryWall: Expected(
            overlayColor: 0xff808080,
            palette: [0xffa9b4c2, 0xffb3bdca, 0xff98a4b4, 0xffa1acbb],
            burningPalette: [0xffa9b4c2, 0xffb3bdca, 0xff98a4b4, 0xffa1acbb],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: false,
            light: nil,
            burningLight: nil,
            penetrationDepth: 1.0,
            transmission: SIMD3<Float>(1.0, 1.0, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Sanctuary wall",
            materialName: "Sanctuary wall",
            accessibilityLabel: "Sanctuary Wall material",
            accessibilityHint: "Selects Sanctuary Wall as the brush material"
        ),
        .crystal: Expected(
            overlayColor: 0xffff6699,
            palette: [0xff33ccff, 0xff44d4ff, 0xff2dc3f0, 0xff3fc9f7],
            burningPalette: [0xff33ccff, 0xff44d4ff, 0xff2dc3f0, 0xff3fc9f7],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: false,
            light: nil,
            burningLight: nil,
            penetrationDepth: 3.0,
            transmission: SIMD3<Float>(1.0, 0.98, 0.995),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Crystal",
            materialName: "Crystal",
            accessibilityLabel: "Crystal material",
            accessibilityHint: "Selects Crystal as the brush material"
        ),
        .corpse: Expected(
            overlayColor: 0xff3a3a8c,
            palette: [0xff3a3a8c, 0xff34347e, 0xff40409a, 0xff383886],
            burningPalette: [0xff3a3a8c, 0xff34347e, 0xff40409a, 0xff383886],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: false,
            light: nil,
            burningLight: nil,
            penetrationDepth: 1.5,
            transmission: SIMD3<Float>(1.0, 1.0, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Corpse",
            materialName: "Corpse",
            accessibilityLabel: "Corpse material",
            accessibilityHint: "Selects Corpse as the brush material"
        ),
        .bone: Expected(
            overlayColor: 0xffd8e4ec,
            palette: [0xffd8e4ec, 0xffcfdce4, 0xffe0eaf0, 0xffd4e0e8],
            burningPalette: [0xffd8e4ec, 0xffcfdce4, 0xffe0eaf0, 0xffd4e0e8],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: false,
            light: nil,
            burningLight: nil,
            penetrationDepth: 1.5,
            transmission: SIMD3<Float>(1.0, 1.0, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Bone",
            materialName: "Bone",
            accessibilityLabel: "Bone material",
            accessibilityHint: "Selects Bone as the brush material"
        ),
        .ash: Expected(
            overlayColor: 0xff7a7d80,
            palette: [0xff7a7d80, 0xff72757a, 0xff82858a, 0xff787b7e],
            burningPalette: [0xff7a7d80, 0xff72757a, 0xff82858a, 0xff787b7e],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: false,
            light: nil,
            burningLight: nil,
            penetrationDepth: 2.0,
            transmission: SIMD3<Float>(1.0, 1.0, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Ash",
            materialName: "Ash",
            accessibilityLabel: "Ash material",
            accessibilityHint: "Selects Ash as the brush material"
        ),
        .topsoil: Expected(
            overlayColor: 0xff2e3d4a,
            palette: [0xff4a3d2e, 0xff554433, 0xff3f3327, 0xff483a2a],
            burningPalette: [0xff4a3d2e, 0xff554433, 0xff3f3327, 0xff483a2a],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: false,
            light: nil,
            burningLight: nil,
            penetrationDepth: 1.5,
            transmission: SIMD3<Float>(1.0, 1.0, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Topsoil",
            materialName: "Topsoil",
            accessibilityLabel: "Topsoil material",
            accessibilityHint: "Selects Topsoil as the brush material"
        ),
        .sandstone: Expected(
            overlayColor: 0xffcca888,
            palette: [0xff88aacc, 0xff99bbdd, 0xff7a9bb8, 0xff82a4c8],
            burningPalette: [0xff88aacc, 0xff99bbdd, 0xff7a9bb8, 0xff82a4c8],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: false,
            light: nil,
            burningLight: nil,
            penetrationDepth: 1.0,
            transmission: SIMD3<Float>(1.0, 1.0, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Sandstone",
            materialName: "Sandstone",
            accessibilityLabel: "Sandstone material",
            accessibilityHint: "Selects Sandstone as the brush material"
        ),
        .denseRock: Expected(
            overlayColor: 0xff554433,
            palette: [0xff334455, 0xff3d4e5f, 0xff2a3a4a, 0xff314152],
            burningPalette: [0xff334455, 0xff3d4e5f, 0xff2a3a4a, 0xff314152],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: false,
            light: nil,
            burningLight: nil,
            penetrationDepth: 1.0,
            transmission: SIMD3<Float>(1.0, 1.0, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Dense rock",
            materialName: "Dense rock",
            accessibilityLabel: "Dense Rock material",
            accessibilityHint: "Selects Dense Rock as the brush material"
        ),
        .volcanicRock: Expected(
            overlayColor: 0xff55334a,
            palette: [0xff4a3355, 0xff553d66, 0xff3d2e4a, 0xff483858],
            burningPalette: [0xff4a3355, 0xff553d66, 0xff3d2e4a, 0xff483858],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: false,
            light: nil,
            burningLight: nil,
            penetrationDepth: 1.0,
            transmission: SIMD3<Float>(1.0, 1.0, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Volcanic rock",
            materialName: "Volcanic rock",
            accessibilityLabel: "Volcanic Rock material",
            accessibilityHint: "Selects Volcanic Rock as the brush material"
        ),
        .permafrost: Expected(
            overlayColor: 0xffffeecc,
            palette: [0xffcceeff, 0xffd5f2ff, 0xffc2e6f0, 0xffcceeff],
            burningPalette: [0xffcceeff, 0xffd5f2ff, 0xffc2e6f0, 0xffcceeff],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: false,
            light: nil,
            burningLight: nil,
            penetrationDepth: 3.0,
            transmission: SIMD3<Float>(0.990, 0.996, 1.000),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Permafrost",
            materialName: "Permafrost",
            accessibilityLabel: "Permafrost material",
            accessibilityHint: "Selects Permafrost as the brush material"
        ),
        .coal: Expected(
            overlayColor: 0xff1a1a1a,
            palette: [0xff1a1a1a, 0xff222222, 0xff141414, 0xff1c1c1c],
            burningPalette: [0xff1a1a1a, 0xff222222, 0xff141414, 0xff1c1c1c],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: false,
            light: nil,
            burningLight: [1.0, 0.45, 0.1, 0.08, 8.0],
            penetrationDepth: 1.5,
            transmission: SIMD3<Float>(1.0, 1.0, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: .fire,
            wandName: "Coal",
            materialName: "Coal",
            accessibilityLabel: "Coal material",
            accessibilityHint: "Selects Coal as the brush material"
        ),
        .wood: Expected(
            overlayColor: 0xff22334a,
            palette: [0xff4a3322, 0xff554433, 0xff3d2a1e, 0xff443328],
            burningPalette: [0xff4a3322, 0xff554433, 0xff3d2a1e, 0xff443328],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: false,
            light: nil,
            burningLight: [1.0, 0.45, 0.1, 0.08, 8.0],
            penetrationDepth: 1.5,
            transmission: SIMD3<Float>(1.0, 1.0, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: .fire,
            wandName: "Wood",
            materialName: "Wood",
            accessibilityLabel: "Wood material",
            accessibilityHint: "Selects Wood as the brush material"
        ),
        .metal: Expected(
            overlayColor: 0xffcca888,
            palette: [0xff88aacc, 0xff99bbdd, 0xff7a9bb8, 0xff82a4c8],
            burningPalette: [0xff88aacc, 0xff99bbdd, 0xff7a9bb8, 0xff82a4c8],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: false,
            light: nil,
            burningLight: nil,
            penetrationDepth: 1.0,
            transmission: SIMD3<Float>(1.0, 1.0, 1.0),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Metal",
            materialName: "Metal",
            accessibilityLabel: "Metal material",
            accessibilityHint: "Selects Metal as the brush material"
        ),
        .glass: Expected(
            overlayColor: 0xffffffee,
            palette: [0xffeeffff, 0xfff5ffff, 0xffe6ffff, 0xffeeffff],
            burningPalette: [0xffeeffff, 0xfff5ffff, 0xffe6ffff, 0xffeeffff],
            hasPalettePointer: true,
            shimmers: false,
            shimmersWhileBurning: false,
            light: nil,
            burningLight: nil,
            penetrationDepth: 4.0,
            transmission: SIMD3<Float>(0.980, 0.990, 1.000),
            refractiveIndex: 1.0,
            reflectionTint: SIMD3<Float>(0.0, 0.0, 0.0),
            lightType: nil,
            wandName: "Glass",
            materialName: "Glass",
            accessibilityLabel: "Glass material",
            accessibilityHint: "Selects Glass as the brush material"
        ),
    ]

    static let expectedCellColorGridDigest: UInt64 = 14901185046119784020

    private func expectation(for material: Material) throws -> Expected {
        try XCTUnwrap(Self.expected[material], "no pinned values for \(material)")
    }

    /// The first world x on row 0 whose palette hash selects palette slot `slot`.
    static func position(ofPaletteSlot slot: Int, material: Material) -> Int? {
        (0..<256).first { Int(FixturePixels.paletteHash($0, 0, material) & 3) == slot }
    }

    func testEveryMaterialHasPinnedValues() {
        XCTAssertEqual(Self.expected.count, 30)
        XCTAssertEqual(Self.expected.count, Material.allCases.count)
        for material in Material.allCases {
            XCTAssertNotNil(Self.expected[material], "no pinned values for \(material)")
        }
    }

    func testOverlayColorsArePinned() throws {
        for material in Material.allCases {
            let pinned = try expectation(for: material)
            XCTAssertEqual(FixturePixels.materialColor(material), pinned.overlayColor,
                           "overlay colour of \(material)")
        }
    }

    func testCellPaletteEntriesArePinned() throws {
        XCTAssertEqual(FixturePixels.palettePointers.count, 30)
        for material in Material.allCases {
            let pinned = try expectation(for: material)
            XCTAssertEqual(pinned.palette.count, 4, "\(material) palette")
            XCTAssertEqual(pinned.burningPalette.count, 4, "\(material) burning palette")
            let pointer = FixturePixels.palettePointers[Int(material.rawValue)]
            XCTAssertEqual(pointer == nil, !pinned.hasPalettePointer, "\(material) palette pointer presence")
            if pinned.hasPalettePointer {
                XCTAssertEqual(pointer, pinned.palette, "\(material) palette pointer")
            }
            for slot in 0..<4 {
                guard let x = Self.position(ofPaletteSlot: slot, material: material) else {
                    XCTFail("no x in 0..<256 selects palette slot \(slot) of \(material)")
                    continue
                }
                func color(isBurning: Bool, tick: UInt64) -> UInt32 {
                    FixturePixels.cellColor(material: material, isBurning: isBurning,
                                            worldX: x, worldY: 0, tick: tick)
                }
                XCTAssertEqual(color(isBurning: false, tick: 4), pinned.palette[slot],
                               "\(material) lit slot \(slot) at tick 4")
                XCTAssertEqual(color(isBurning: true, tick: 4), pinned.burningPalette[slot],
                               "\(material) burning slot \(slot) at tick 4")
                let litShift = pinned.shimmers ? 1 : 0
                let burningShift = pinned.shimmersWhileBurning ? 1 : 0
                XCTAssertEqual(color(isBurning: false, tick: 0), pinned.palette[(slot + litShift) & 3],
                               "\(material) lit slot \(slot) at tick 0")
                XCTAssertEqual(color(isBurning: true, tick: 0), pinned.burningPalette[(slot + burningShift) & 3],
                               "\(material) burning slot \(slot) at tick 0")
            }
        }
    }

    func testShimmerFlagsArePinned() throws {
        XCTAssertEqual(FixturePixels.isShimmerMaterial.count, 30)
        for material in Material.allCases {
            let pinned = try expectation(for: material)
            XCTAssertEqual(FixturePixels.isShimmerMaterial[Int(material.rawValue)], pinned.shimmers,
                           "shimmer flag of \(material)")
        }
    }

    func testEmissiveLightIsPinned() throws {
        for material in Material.allCases {
            let pinned = try expectation(for: material)
            for isBurning in [false, true] {
                let light = FixturePixels.emissiveLight(material: material, isBurning: isBurning)
                let components = light.map { [$0.r, $0.g, $0.b, $0.intensity, $0.radius] }
                XCTAssertEqual(components, isBurning ? pinned.burningLight : pinned.light,
                               "emissive light of \(material) burning=\(isBurning)")
            }
        }
    }

    func testOpticsArePinned() throws {
        for material in Material.allCases {
            let pinned = try expectation(for: material)
            let optics = MaterialOptics.of(material)
            XCTAssertEqual(optics.penetrationDepth, pinned.penetrationDepth, "penetration depth of \(material)")
            XCTAssertEqual(optics.transmission, pinned.transmission, "transmission of \(material)")
            XCTAssertEqual(optics.refractiveIndex, pinned.refractiveIndex, "refractive index of \(material)")
            XCTAssertEqual(optics.reflectionTint, pinned.reflectionTint, "reflection tint of \(material)")
        }
    }

    func testLightCategoryIsPinned() throws {
        for material in Material.allCases {
            let pinned = try expectation(for: material)
            XCTAssertEqual(RenderLightSource.LightType.emissiveMaterialType(material), pinned.lightType,
                           "light category of \(material)")
        }
        XCTAssertEqual(RenderLightSource.LightType.emissiveMaterialType(.pitch), .fire)
        XCTAssertEqual(RenderLightSource.LightType.emissiveMaterialType(.oil), .fire)
    }

    func testNamesArePinned() throws {
        for material in Material.allCases {
            let pinned = try expectation(for: material)
            XCTAssertEqual(material.wandName, pinned.wandName, "wand name of \(material)")
            XCTAssertEqual(material.materialName, pinned.materialName, "material name of \(material)")
            XCTAssertEqual(HUDAccessibility.label(for: .selectMaterial(material)), pinned.accessibilityLabel,
                           "accessibility label of \(material)")
            XCTAssertEqual(HUDAccessibility.hint(for: .selectMaterial(material)), pinned.accessibilityHint,
                           "accessibility hint of \(material)")
        }
        for material in MaterialBrush.drawable {
            XCTAssertEqual(MaterialBrush.title(for: material), material.wandName,
                           "brush title of \(material)")
        }
    }

    func testCellColorGridDigestIsPinned() {
        XCTAssertEqual(Self.cellColorGridDigest(), Self.expectedCellColorGridDigest)
    }

    /// FNV-1a 64 over the four little-endian bytes of every `cellColor` result:
    /// each material x isBurning x worldY -9...8 x worldX -9...8 x tick 0..<8,
    /// then three extreme positions at ticks 0 and 4.
    static func cellColorGridDigest() -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        func mix(_ color: UInt32) {
            for shift in stride(from: 0, to: 32, by: 8) {
                hash ^= UInt64((color >> UInt32(shift)) & 0xff)
                hash = hash &* 0x0000_0100_0000_01b3
            }
        }
        let extremes: [(Int, Int)] = [(Int.min, Int.max), (Int.max, Int.min), (1 << 40, -(1 << 40))]
        for material in Material.allCases {
            for isBurning in [false, true] {
                for y in -9...8 {
                    for x in -9...8 {
                        for tick in UInt64(0)..<8 {
                            mix(FixturePixels.cellColor(material: material, isBurning: isBurning,
                                                        worldX: x, worldY: y, tick: tick))
                        }
                    }
                }
                for (x, y) in extremes {
                    for tick in [UInt64(0), 4] {
                        mix(FixturePixels.cellColor(material: material, isBurning: isBurning,
                                                    worldX: x, worldY: y, tick: tick))
                    }
                }
            }
        }
        return hash
    }
}
