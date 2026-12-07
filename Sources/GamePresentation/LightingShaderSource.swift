import Foundation

/// One packed point light, byte-compatible with the MSL `GPULight` struct in
/// `LightingShaderSource.metal` (stride 48, `shadowSoftness` at offset 32).
///
/// `LightingPass.packedLights(from:camera:width:height:)` is the single gate
/// that validates and clamps `RenderLightSource` values into this record, and
/// both the CPU light map and the Metal `lightingCompute` kernel consume it, so
/// the two paths cannot disagree about which lights exist or where they are.
public struct GPULight: Equatable, Sendable {
    /// x, y: light cell in light-map texel space (integer-valued); z: radius
    /// clamped to the viewport diagonal; w: 1 when the light casts occlusion.
    public var positionRadius: SIMD4<Float>
    /// rgb: linear colour; a: intensity.
    public var colorIntensity: SIMD4<Float>
    /// Disc radius in cells for soft shadows; 0 casts one hard centre ray.
    public var shadowSoftness: Float
    public var padding0: Float
    public var padding1: Float
    public var padding2: Float

    public init(positionRadius: SIMD4<Float>, colorIntensity: SIMD4<Float>, shadowSoftness: Float) {
        self.positionRadius = positionRadius
        self.colorIntensity = colorIntensity
        self.shadowSoftness = shadowSoftness
        self.padding0 = 0
        self.padding1 = 0
        self.padding2 = 0
    }

    /// Placeholder record for an otherwise empty Metal light buffer.
    public static let zero = GPULight(positionRadius: .zero, colorIntensity: .zero, shadowSoftness: 0)
}

/// Metal source and binding indices of the lighting kernel and the lit
/// composite helper.
///
/// The app renderer prepends `metal` to its own shader body and the GPU parity
/// tests compile the same string, so the tested kernel is the shipping kernel.
/// Every numeric constant (sample count, disc offsets, depth cutoff, maximum
/// brightness) is interpolated from `LightingPass` as a Float literal, and the
/// tile size from `LightTileLists`, so the CPU and GPU paths share one
/// definition. The source is Swift text because SwiftPM builds no metallib for
/// a `.metal` resource.
public enum LightingShaderSource {
    public static let kernelFunctionName = "lightingCompute"
    public static let outputTextureIndex = 0
    public static let attenuationTextureIndex = 1
    public static let lightBufferIndex = 0
    /// `LightTileLists.offsets`: `tileCount + 1` prefix sums.
    public static let tileLightOffsetsBufferIndex = 1
    /// `LightTileLists.lightIndices`: per-tile indices into the light buffer.
    public static let tileLightIndicesBufferIndex = 2

    /// Threadgroup for `lightingCompute`: `tileSize` wide and the largest power
    /// of two `h <= tileSize` with `tileSize * h` threads allowed. Threadgroups
    /// start at multiples of their size and `h` divides `tileSize`, so every
    /// threadgroup, partial edge groups included, lies inside one tile and walks
    /// one uniform light list. Nil when fewer than `tileSize` threads fit.
    public static let useSharedAttenuation = true
    public static func threadgroupSize(maxTotalThreadsPerThreadgroup: Int) -> (width: Int, height: Int)? {
        let width = LightTileLists.tileSize
        var height = LightTileLists.tileSize
        while height > 0, width * height > maxTotalThreadsPerThreadgroup {
            height /= 2
        }
        return height > 0 ? (width, height) : nil
    }

    /// Returns the MSL source for the lighting kernel.
    /// - Parameters:
    ///   - threadgroupHeight: The height of the threadgroup (e.g., 16, 8, 4, 2, 1).
    ///     Used for the strided shared-memory load loop bound.
    ///   - useSharedAttenuation: Whether to include the threadgroup-shared attenuation
    ///     tile and strided load. When false, the kernel uses texture reads directly.
    public static func metalSource(threadgroupHeight: Int, useSharedAttenuation: Bool = true) -> String {
        let sharedMemoryDecl = useSharedAttenuation
            ? "threadgroup float attenuationTile[NOIRPX_LIGHT_TILE_SIZE][NOIRPX_LIGHT_TILE_SIZE];"
            : ""
        let stridedLoad = useSharedAttenuation
            ? """
        // Strided cooperative load: every thread in the threadgroup loads a subset
        // of the 16x16 tile cells into shared memory, regardless of threadgroup height.
        // Compute local thread ID from grid position since thread_position_in_threadgroup
        // is not available when compiling a library with multiple kernels (probe tests).
        int tileSize = NOIRPX_LIGHT_TILE_SIZE;
        uint2 threadgroupSize = uint2(tileSize, uint(NOIRPX_THREADGROUP_HEIGHT));
        uint2 threadgroupOrigin = (position / threadgroupSize) * threadgroupSize;
        uint2 localId = position - threadgroupOrigin;
        int tid = int(localId.y) * tileSize + int(localId.x);
        int h = NOIRPX_THREADGROUP_HEIGHT; // 16, 8, 4, 2, or 1
        int tileCells = tileSize * tileSize;
        for (int i = tid; i < tileCells; i += tileSize * h) {
            int lx = i % tileSize;
            int ly = i / tileSize;
            int2 loadPos = int2(int(tile.x) * tileSize + lx, int(tile.y) * tileSize + ly);
            float v = 0.0f;
            if (loadPos.x < int(output.get_width()) && loadPos.y < int(output.get_height())) {
                v = attenuation.read(uint2(uint(loadPos.x), uint(loadPos.y))).r;
            }
            attenuationTile[ly][lx] = v;
        }
        threadgroup_barrier(mem_flags::mem_threadgroup);
"""
            : ""
        let attenuationRead = useSharedAttenuation
            ? """
        int tileSize = NOIRPX_LIGHT_TILE_SIZE;
        float atten;
        if (tileOrigin.x <= cellX && cellX < tileOrigin.x + tileSize &&
            tileOrigin.y <= cellY && cellY < tileOrigin.y + tileSize) {
            atten = attenuationTile[cellY - tileOrigin.y][cellX - tileOrigin.x];
        } else {
            atten = attenuation.read(uint2(uint(cellX), uint(cellY))).r;
        }
"""
            : """
        float atten = attenuation.read(uint2(uint(cellX), uint(cellY))).r;
"""
        return """
        #include <metal_stdlib>
        using namespace metal;

        constant uint NOIRPX_LIGHT_TILE_SIZE = \(LightTileLists.tileSize);
        constant uint NOIRPX_THREADGROUP_HEIGHT = \(threadgroupHeight);
        constant float NOIRPX_MAX_BRIGHTNESS = \(literal(LightingPass.maxBrightness));
        constant float NOIRPX_MAX_EFFECTIVE_DEPTH = \(literal(LightingPass.maxEffectiveDepth));
        constant float NOIRPX_RAY_INFINITY = \(literal(LightingPass.rayInfinity));
        constant int NOIRPX_SHADOW_SAMPLE_COUNT = \(LightingPass.shadowSampleCount);
        constant float2 NOIRPX_SHADOW_DISC[\(LightingPass.shadowSampleCount)] = {
        \(discLiterals)
        };

        struct GPULight {
            float4 positionRadius;
            float4 colorIntensity;
            float shadowSoftness;
            float padding0;
            float padding1;
            float padding2;
        };

        // Lit composite: the light map brightens the base colour up to its own
        // value (times NOIRPX_MAX_BRIGHTNESS); it never adds light on top of it.
        float3 noirpxLit(float3 base, float3 light, float ambient) {
            return base * clamp(ambient + light, 0.0f, NOIRPX_MAX_BRIGHTNESS);
        }

        float noirpxTransmission(float effectiveDepth) {
            if (effectiveDepth >= NOIRPX_MAX_EFFECTIVE_DEPTH) {
                return 0.0f;
            }
            return 1.0f / (1.0f + effectiveDepth * effectiveDepth);
        }

        float noirpxPointLightFalloff(float distanceSquared, float radius) {
            if (distanceSquared <= radius * radius) {
                return 1.0f;
            }
            float remaining = (radius * 2.0f - sqrt(distanceSquared)) / radius;
            return remaining * remaining * (3.0f - 2.0f * remaining);
        }

        // Grid walk from `origin` to the centre of `targetCell`, summing
        // pathLength * (1 / lightPenetrationDepth) per cell. Mirrors
        // LightingPass.rayTransmission operation for operation.
        // Reads attenuation from shared memory when the cell is inside the
        // threadgroup's tile; otherwise falls back to texture reads.
        float noirpxRayWalk(
            float2 origin,
            int2 targetCell,
            int2 lightCell,
            float softness,
            int sampleIndex,
            \(useSharedAttenuation ? "threadgroup float attenuationTile[NOIRPX_LIGHT_TILE_SIZE][NOIRPX_LIGHT_TILE_SIZE]," : "")
            texture2d<float, access::read> attenuation,
            int2 tileOrigin,
            int gridWidth,
            int gridHeight
        ) {
            float endX = float(targetCell.x) + 0.5f;
            float endY = float(targetCell.y) + 0.5f;
            float deltaX = endX - origin.x;
            float deltaY = endY - origin.y;
            float rayLength = sqrt(deltaX * deltaX + deltaY * deltaY);
            int cellX = int(floor(origin.x));
            int cellY = int(floor(origin.y));
            int stepX = deltaX > 0.0f ? 1 : (deltaX < 0.0f ? -1 : 0);
            int stepY = deltaY > 0.0f ? 1 : (deltaY < 0.0f ? -1 : 0);
            float tDeltaX = stepX != 0 ? rayLength / abs(deltaX) : NOIRPX_RAY_INFINITY;
            float tDeltaY = stepY != 0 ? rayLength / abs(deltaY) : NOIRPX_RAY_INFINITY;
            float tMaxX = stepX > 0 ? (float(cellX) + 1.0f - origin.x) * tDeltaX
                : (stepX < 0 ? (origin.x - float(cellX)) * tDeltaX : NOIRPX_RAY_INFINITY);
            float tMaxY = stepY > 0 ? (float(cellY) + 1.0f - origin.y) * tDeltaY
                : (stepY < 0 ? (origin.y - float(cellY)) * tDeltaY : NOIRPX_RAY_INFINITY);
            int maxSteps = abs(targetCell.x - cellX) + abs(targetCell.y - cellY) + 2;
            float travelled = 0.0f;
            float depth = 0.0f;
            for (int stepIndex = 0; stepIndex <= maxSteps; ++stepIndex) {
                float tExit = min(min(tMaxX, tMaxY), rayLength);
                bool isLightCell = cellX == lightCell.x && cellY == lightCell.y;
                bool insideGrid = cellX >= 0 && cellY >= 0 && cellX < gridWidth && cellY < gridHeight;
                if (!isLightCell && insideGrid) {
                    \(attenuationRead)
                    depth += (tExit - travelled) * atten;
                    if (depth >= NOIRPX_MAX_EFFECTIVE_DEPTH) {
                        return 0.0f;
                    }
                }
                if (tExit >= rayLength) {
                    break;
                }
                bool moveX = tMaxX <= tMaxY;
                bool moveY = tMaxY <= tMaxX;
                travelled = tExit;
                cellX += moveX ? stepX : 0;
                cellY += moveY ? stepY : 0;
                tMaxX += moveX ? tDeltaX : 0.0f;
                tMaxY += moveY ? tDeltaY : 0.0f;
            }
            return noirpxTransmission(depth);
        }

        float noirpxShadowTransmission(
            GPULight light,
            int2 targetCell,
            \(useSharedAttenuation ? "threadgroup float attenuationTile[NOIRPX_LIGHT_TILE_SIZE][NOIRPX_LIGHT_TILE_SIZE]," : "")
            texture2d<float, access::read> attenuation,
            int2 tileOrigin,
            int gridWidth,
            int gridHeight
        ) {
            int2 lightCell = int2(light.positionRadius.xy);
            float2 lightCentre = light.positionRadius.xy + 0.5f;
            float softness = light.shadowSoftness;
            if (softness <= 0.0f) {
                return noirpxRayWalk(lightCentre, targetCell, lightCell, 0.0f, 0,
                                    \(useSharedAttenuation ? "attenuationTile, " : "")attenuation, tileOrigin, gridWidth, gridHeight);
            }
            float transmissionSum = 0.0f;
            for (int sampleIndex = 0; sampleIndex < NOIRPX_SHADOW_SAMPLE_COUNT; ++sampleIndex) {
                float2 origin = float2(
                    lightCentre.x + NOIRPX_SHADOW_DISC[sampleIndex].x * softness,
                    lightCentre.y + NOIRPX_SHADOW_DISC[sampleIndex].y * softness
                );
                transmissionSum += noirpxRayWalk(origin, targetCell, lightCell, softness, sampleIndex,
                                                \(useSharedAttenuation ? "attenuationTile, " : "")attenuation, tileOrigin, gridWidth, gridHeight);
            }
            return transmissionSum / float(NOIRPX_SHADOW_SAMPLE_COUNT);
        }

        // Walks only the light list of the texel's tile (LightTileLists); the
        // per-texel distance test below still decides which lights contribute.
        kernel void lightingCompute(
            texture2d<float, access::write> output [[texture(\(outputTextureIndex))]],
            texture2d<float, access::read> attenuation [[texture(\(attenuationTextureIndex))]],
            constant GPULight *lights [[buffer(\(lightBufferIndex))]],
            constant uint *tileLightOffsets [[buffer(\(tileLightOffsetsBufferIndex))]],
            constant uint *tileLightIndices [[buffer(\(tileLightIndicesBufferIndex))]],
            uint2 position [[thread_position_in_grid]]
        ) {
            int gridWidth = int(output.get_width());
            int gridHeight = int(output.get_height());

            \(sharedMemoryDecl)

            uint tileColumns = (output.get_width() + NOIRPX_LIGHT_TILE_SIZE - 1) / NOIRPX_LIGHT_TILE_SIZE;
            uint2 tile = position / NOIRPX_LIGHT_TILE_SIZE;
            uint tileIndex = tile.y * tileColumns + tile.x;

            \(stridedLoad)

            // Early-return bounds check AFTER barrier so all threads participate in the load.
            if (position.x >= output.get_width() || position.y >= output.get_height()) {
                return;
            }

            uint listEnd = tileLightOffsets[tileIndex + 1];
            float3 accumulated = float3(0.0f);
            int2 targetCell = int2(position);
            float2 targetPoint = float2(position);
            int2 tileOrigin = int2(int(tile.x) * NOIRPX_LIGHT_TILE_SIZE, int(tile.y) * NOIRPX_LIGHT_TILE_SIZE);
            for (uint entry = tileLightOffsets[tileIndex]; entry < listEnd; ++entry) {
                GPULight light = lights[tileLightIndices[entry]];
                float2 delta = targetPoint - light.positionRadius.xy;
                float distanceSquared = dot(delta, delta);
                float radius = light.positionRadius.z;
                float outerRadius = radius * 2.0f;
                if (distanceSquared >= outerRadius * outerRadius) {
                    continue;
                }
                float transmission = 1.0f;
                if (light.positionRadius.w > 0.5f) {
                    transmission = noirpxShadowTransmission(light, targetCell,
                                                            \(useSharedAttenuation ? "attenuationTile, " : "")attenuation, tileOrigin,
                                                            gridWidth, gridHeight);
                    if (transmission <= 0.0f) {
                        continue;
                    }
                }
                float falloff = noirpxPointLightFalloff(distanceSquared, radius);
                accumulated += light.colorIntensity.rgb * (light.colorIntensity.a * falloff * transmission);
            }
            float3 color = clamp(accumulated, 0.0f, 1.0f);
            float alpha = any(color > 0.0f) ? 1.0f : 0.0f;
            output.write(float4(color, alpha), position);
        }
        """
    }

    /// Backward-compatible property for existing tests that don't specify threadgroup height.
    /// Uses the maximum height (16) which matches Apple Silicon.
    public static var metal: String {
        metalSource(threadgroupHeight: LightTileLists.tileSize)
    }

    /// Shortest round-trip MSL literal for a Swift Float.
    static func literal(_ value: Float) -> String {
        "\(value)f"
    }

    private static var discLiterals: String {
        LightingPass.shadowDiscOffsets
            .map { "    float2(\(literal($0.x)), \(literal($0.y)))" }
            .joined(separator: ",\n")
    }
}