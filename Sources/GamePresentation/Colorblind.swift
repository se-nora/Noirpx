import Foundation
import simd

/// Colorblind simulation modes matching SettingsStore persisted strings.
public enum ColorblindMode: String, Equatable, Sendable, CaseIterable {
    case none
    case protanopia
    case deuteranopia
    case tritanopia
    case achromatopsia
}

/// 5-step text scale enum. Each case maps to a multiplier applied to the base scale.
/// At design height 450, base scale = 1.0, so effective font sizes are:
/// small=0.75 → 9pt, normal=1.0 → 12pt, large=1.25 → 15pt, xLarge=1.5 → 18pt, xxLarge=2.0 → 24pt.
public enum TextScale: Equatable, Sendable, CaseIterable {
    case small      // 0.75
    case normal     // 1.0
    case large      // 1.25
    case xLarge     // 1.5
    case xxLarge    // 2.0

    /// The multiplier applied to the base UI scale factor.
    public var multiplier: Float {
        switch self {
        case .small:    return 0.75
        case .normal:   return 1.0
        case .large:    return 1.25
        case .xLarge:   return 1.5
        case .xxLarge:  return 2.0
        }
    }

    /// Nearest-step mapping from a continuous Float (0.5...3.0) to the 5-step scale.
    /// Ties round up to the larger step.
    public init(snapping float: Float) {
        let clamped = max(0.5, min(3.0, float))
        let steps: [(TextScale, Float)] = [
            (.small, 0.75), (.normal, 1.0), (.large, 1.25), (.xLarge, 1.5), (.xxLarge, 2.0)
        ]
        var best = steps[0]
        var bestDist = abs(clamped - best.1)
        for (scale, mult) in steps.dropFirst() {
            let dist = abs(clamped - mult)
            if dist < bestDist || (dist == bestDist && mult > best.1) {
                best = (scale, mult)
                bestDist = dist
            }
        }
        self = best.0
    }
}

/// CVD matrix transforms for colorblind simulation.
/// Applied in the fragment shader to the composited world color (baseLight), exempting HUD.
public enum Colorblind {
    /// Protanopia (red-blind) — Brettel 1997 matrix.
    private static let protanopiaMatrix = simd_float3x3(
        SIMD3<Float>(0.567, 0.433, 0.000),
        SIMD3<Float>(0.558, 0.442, 0.000),
        SIMD3<Float>(0.000, 0.242, 0.758)
    )

    /// Deuteranopia (green-blind) — Brettel 1997 matrix.
    private static let deuteranopiaMatrix = simd_float3x3(
        SIMD3<Float>(0.625, 0.375, 0.000),
        SIMD3<Float>(0.700, 0.300, 0.000),
        SIMD3<Float>(0.000, 0.300, 0.700)
    )

    /// Tritanopia (blue-blind) — Brettel 1997 matrix.
    private static let tritanopiaMatrix = simd_float3x3(
        SIMD3<Float>(0.950, 0.050, 0.000),
        SIMD3<Float>(0.000, 0.433, 0.567),
        SIMD3<Float>(0.000, 0.475, 0.525)
    )

    /// Achromatopsia (monochrome) — luminance-preserving matrix (ITU-R BT.709).
    private static let achromatopsiaMatrix = simd_float3x3(
        SIMD3<Float>(0.2126, 0.7152, 0.0722),
        SIMD3<Float>(0.2126, 0.7152, 0.0722),
        SIMD3<Float>(0.2126, 0.7152, 0.0722)
    )

    /// Identity matrix for `.none`.
    private static let identityMatrix = simd_float3x3(
        SIMD3<Float>(1, 0, 0),
        SIMD3<Float>(0, 1, 0),
        SIMD3<Float>(0, 0, 1)
    )

    /// Returns the CVD matrix for the given mode.
    /// Unknown modes fall back to identity (same as `.none`).
    public static func matrixFor(_ mode: ColorblindMode) -> simd_float3x3 {
        switch mode {
        case .none:           return identityMatrix
        case .protanopia:     return protanopiaMatrix
        case .deuteranopia:   return deuteranopiaMatrix
        case .tritanopia:     return tritanopiaMatrix
        case .achromatopsia:  return achromatopsiaMatrix
        }
    }

    /// CPU-side transform of a single RGBA UInt32 pixel through the CVD matrix.
    /// Pure function for testing; the runtime path applies the matrix in the fragment shader.
    /// - Parameter color: RGBA little-endian UInt32 (0xAABBGGRR format, byte 0=R, 1=G, 2=B, 3=A).
    /// - Returns: Transformed RGBA UInt32 with alpha preserved.
    public static func transform(_ color: UInt32, mode: ColorblindMode) -> UInt32 {
        guard mode != .none else { return color }
        let m = matrixFor(mode)
        // RGBA little-endian (0xAABBGGRR): byte 0=R, byte 1=G, byte 2=B, byte 3=A
        let r = Float(color & 0xFF) / 255.0          // byte 0 = R
        let g = Float((color >> 8) & 0xFF) / 255.0   // byte 1 = G
        let b = Float((color >> 16) & 0xFF) / 255.0  // byte 2 = B
        let a = (color >> 24) & 0xFF
        let rgb = m * SIMD3<Float>(r, g, b)
        let nr = UInt32(min(255, max(0, Int(rgb.x * 255.0 + 0.5))))
        let ng = UInt32(min(255, max(0, Int(rgb.y * 255.0 + 0.5))))
        let nb = UInt32(min(255, max(0, Int(rgb.z * 255.0 + 0.5))))
        return (a << 24) | (nb << 16) | (ng << 8) | nr
    }
}