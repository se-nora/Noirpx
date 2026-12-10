import Foundation
import SimulationCore

/// Presentation-only optical data of a material: how far light gets into it
/// and which hue it lets through. The CPU light map, the attenuation mask, and
/// the Metal `lightingCompute` kernel take every per-material optical value
/// from this table; none of them checks a material.
///
/// Along a ray the lighting pass accumulates the effective depth
/// `D = sum(pathLengthInCell / penetrationDepth)` and the optical depth
/// `tau = sum(pathLengthInCell * absorption)` per channel, and transmits
/// `1 / (1 + D^2) * exp(-tau)`. Transmission is hue only: its largest channel
/// is exactly 1, so the absorption of that channel is 0 and all dimming stays
/// in `D`.
public struct MaterialOptics: Equatable, Sendable {
    /// Cells over which the material dims light by one effective-depth unit;
    /// nil means the material does not dim light.
    public let penetrationDepth: Float?
    /// Per-cell RGB transmission (hue only: the largest channel is exactly 1).
    public let transmission: SIMD3<Float>

    private init(_ penetrationDepth: Float?, _ transmission: SIMD3<Float>) {
        self.penetrationDepth = penetrationDepth
        self.transmission = transmission
    }

    public static func of(_ material: Material) -> MaterialOptics {
        switch material {
        case .solid: return MaterialOptics(1, .one)            // rock: light dies a few cells past the face
        case .sanctuaryWall: return MaterialOptics(1, .one)    // built stone, as dense as rock
        case .gold: return MaterialOptics(1, .one)             // dense metal ore
        case .pitch: return MaterialOptics(1, .one)            // black tar absorbs like rock
        case .sand: return MaterialOptics(1.5, .one)           // loose grains leave small gaps
        case .gunpowder: return MaterialOptics(1.5, .one)      // loose powder, like sand
        case .corpse: return MaterialOptics(1.5, .one)         // packed remains, like sand
        case .bone: return MaterialOptics(1.5, .one)           // loose gibs, like sand
        case .ash: return MaterialOptics(2, .one)              // light flakes leave wider gaps
        case .ice: return MaterialOptics(3, SIMD3(0.990, 0.996, 1.000))           // translucent solid
        case .crystal: return MaterialOptics(3, SIMD3(1.000, 0.980, 0.995))       // translucent mineral
        case .lava: return MaterialOptics(4, SIMD3(1.000, 0.850, 0.750))          // thick glowing melt
        case .oil: return MaterialOptics(4, SIMD3(1.000, 0.990, 0.980))           // dark liquid
        case .blood: return MaterialOptics(4, SIMD3(1.000, 0.900, 0.900))         // dark liquid
        case .slime: return MaterialOptics(5, SIMD3(0.982, 1.000, 0.982))         // murky gel
        case .acid: return MaterialOptics(6, SIMD3(0.980, 1.000, 0.980))          // thin chemical liquid
        case .magicLiquid: return MaterialOptics(6, SIMD3(1.000, 0.980, 1.000))   // luminous liquid
        case .water: return MaterialOptics(8, SIMD3(0.981, 0.989, 1.000))         // clearest liquid
        case .empty: return MaterialOptics(nil, .one)          // air
        case .fire: return MaterialOptics(nil, .one)           // flame emits light; it does not block it
        case .steam: return MaterialOptics(nil, SIMD3(0.990, 0.990, 1.000))       // thin vapour: tints, does not dim
        }
    }

    /// Absorption per cell, `-ln(transmission)` per channel: exactly +0 where
    /// the channel transmits fully.
    public var absorption: SIMD3<Float> {
        SIMD3(
            Self.absorption(transmission.x),
            Self.absorption(transmission.y),
            Self.absorption(transmission.z)
        )
    }

    /// The material's attenuation-mask texel: `1 / penetrationDepth` (0 for a
    /// material that does not dim) and the RGB absorption.
    public var maskTexel: LightAttenuationMask.Texel {
        let absorption = absorption
        return LightAttenuationMask.Texel(
            penetrationDepth.map { 1 / $0 } ?? 0,
            absorption.x,
            absorption.y,
            absorption.z
        )
    }

    /// `maskTexel` of every material, indexed by `Material.rawValue`.
    static let maskTexels: [LightAttenuationMask.Texel] = {
        let materials = Material.allCases
        precondition(
            materials.enumerated().allSatisfy { Int($0.element.rawValue) == $0.offset },
            "Material raw values must run contiguously from 0 in case order"
        )
        return materials.map { of($0).maskTexel }
    }()

    private static func absorption(_ transmission: Float) -> Float {
        transmission == 1 ? 0 : Float(-log(Double(transmission)))
    }
}
