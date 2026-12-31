import MetalKit
import XCTest
@testable import GamePresentation
@testable import Noirpx
@testable import SimulationCore

/// Prints how long whole lit frames take on the CPU and the GPU with as many
/// creatures in view as a run can hold and with none. The difference is what
/// drawing, hiding and uploading the figures costs.
@MainActor
final class CreatureFigureFrameTimingTests: MetalPictureTestCase {
    func testWholeFrameTiming() async throws {
        guard ProcessInfo.processInfo.environment["NOIRPX_BENCHMARK"] == "1" else {
            throw XCTSkip("Set NOIRPX_BENCHMARK=1 to time whole frames with creature figures.")
        }
        let warmUpFrames = 30, timedFrames = 301
        let stage = try MetalPictureStage.texelPerPixel()
        try stage.startRun(seed: DailyWorld.seed)
        stage.updatesModel = false
        let center = stage.base.character.cameraCenter
        let light = RenderLightSource(
            id: 1, type: .point, position: center, color: SIMD3<Float>(1, 0.8, 0.5), radius: 60, castsOcclusion: true,
            intensity: 0.9, shadowSoftness: RenderLightSource.defaultShadowSoftness)
        let background = try XCTUnwrap(stage.base.renderFrame).background
        var tick = stage.tick
        func bundle(_ creatures: [RenderCreature]) -> SnapshotBundle {
            tick += 1
            return stage.bundle(snapshot: stage.base.snapshot, frame: RenderFrame(
                creatures: creatures, particleEmitters: [], lightSources: [ambient(0.2), light],
                camera: CameraData(targetCenter: SIMD2(Float(center.x), Float(center.y))), tick: tick,
                background: background, witch: RenderWitch(WitchBody(at: stage.base.character.position)),
                playerPosition: stage.base.character.position), camera: nil)
        }

        // 18 by 9 places, 23 by 26 cells apart, all in view. Three of five are worms of several windows.
        let kinds = Creature.Kind.allCases
        let crowd = (0..<StreamedCreatures.maxLiveCreatures).map { index in
            creature(index % 5 < 3 ? .largeWorm : kinds[index % kinds.count], id: UInt64(index) + 1,
                     at: CellPosition(x: center.x - 196 + 23 * (index % 18), y: center.y - 104 + 26 * (index / 18)))
        }
        var slow: [(cpu: Double, gpu: Double)] = []
        for (name, creatures) in [("none", []), ("crowd", crowd)] {
            var cpu: [Double] = [], gpu: [Double] = []
            for frame in 0..<(warmUpFrames + timedFrames) {
                let times = try await stage.render(bundle(creatures))
                if frame >= warmUpFrames {
                    cpu.append(times.cpu * 1000)
                    gpu.append(times.gpu * 1000)
                }
            }
            let windows = try stage.reference(for: bundle(creatures)).resolvedFigures.windows.count
            XCTAssertEqual(windows == 0, creatures.isEmpty)
            if !creatures.isEmpty { XCTAssertGreaterThanOrEqual(windows, 256) }
            cpu.sort()
            gpu.sort()
            slow.append((cpu[timedFrames * 95 / 100], gpu[timedFrames * 95 / 100]))
            print("CREATURE_FIGURE_FRAME_BENCH load=\(name) creatures=\(creatures.count) windows=\(windows)"
                + " cpu_median_ms=\(text(cpu[timedFrames / 2])) cpu_p95_ms=\(text(slow[slow.count - 1].cpu))"
                + " gpu_median_ms=\(text(gpu[timedFrames / 2])) gpu_p95_ms=\(text(slow[slow.count - 1].gpu))"
                + " budget_ms=16.67 frames=\(timedFrames)")
        }
        print("CREATURE_FIGURE_FRAME_BENCH figures_cpu_p95_ms=\(text(slow[1].cpu - slow[0].cpu))"
            + " figures_gpu_p95_ms=\(text(slow[1].gpu - slow[0].gpu))")
        try await stage.assertErrors([])
    }

    private func text(_ milliseconds: Double) -> String { String(format: "%.2f", milliseconds) }
}
