import Foundation
import SimulationCore

/// Presentation-only optical data of a material: how far light gets into it,
/// which hue it lets through, and how its surface reflects. The CPU light map,
/// the lighting masks, and the Metal `lightingCompute` kernel take every
/// per-material optical value from this type; none of them checks a material.
/// Each material's values are declared once, in its `MaterialPresentation` row.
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
    /// Refractive index of the material's surface; 1 means it does not reflect.
    public let refractiveIndex: Float
    /// RGB tint of the light the surface reflects; zero means it never glints.
    public let reflectionTint: SIMD3<Float>

    init(
        _ penetrationDepth: Float?,
        _ transmission: SIMD3<Float>,
        refractiveIndex: Float = 1,
        reflectionTint: SIMD3<Float> = .zero
    ) {
        self.penetrationDepth = penetrationDepth
        self.transmission = transmission
        self.refractiveIndex = refractiveIndex
        self.reflectionTint = reflectionTint
    }

    /// The material's optics, declared in its `MaterialPresentation` row.
    public static func of(_ material: Material) -> MaterialOptics {
        MaterialPresentation.of(material).optics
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

    /// Schlick reflectance at normal incidence, `((1 - n) / (1 + n))^2`.
    public var reflectanceAtNormalIncidence: Float {
        let ratio = (1 - refractiveIndex) / (1 + refractiveIndex)
        return ratio * ratio
    }

    /// `maskTexel` of every material, indexed by `Material.rawValue`.
    static let maskTexels: [LightAttenuationMask.Texel] = contiguousTable { of($0).maskTexel }

    /// `(reflectanceAtNormalIncidence, reflectionTint)` of every material,
    /// indexed by `Material.rawValue`: the glint term's per-material values.
    static let glintOptics: [SIMD4<Float>] = contiguousTable {
        let optics = of($0)
        let tint = optics.reflectionTint
        return SIMD4(optics.reflectanceAtNormalIncidence, tint.x, tint.y, tint.z)
    }

    /// Whether light crosses the material undimmed (`penetrationDepth == nil`),
    /// indexed by `Material.rawValue`.
    static let isClear: [Bool] = contiguousTable { of($0).penetrationDepth == nil }

    /// Whether the material's surface glints (non-zero `reflectionTint`),
    /// indexed by `Material.rawValue`.
    static let isReflective: [Bool] = contiguousTable { of($0).reflectionTint != .zero }

    private static func contiguousTable<Value>(_ value: (Material) -> Value) -> [Value] {
        let materials = Material.allCases
        precondition(
            materials.enumerated().allSatisfy { Int($0.element.rawValue) == $0.offset },
            "Material raw values must run contiguously from 0 in case order"
        )
        return materials.map(value)
    }

    private static func absorption(_ transmission: Float) -> Float {
        transmission == 1 ? 0 : Float(-log(Double(transmission)))
    }
}
