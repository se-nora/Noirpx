import Foundation
import GamePresentation
@testable import SimulationCore
import XCTest

/// Saves written while the witch was 5 x 9 cells, to show that a build with
/// another body size refuses them instead of putting her into rock.
///
/// Written from base commit bfd64bb9c (rules version 39, streamed format
/// version 10). A build with another body size cannot write them again.
final class WitchSizeSaveFixtureTests: XCTestCase {
    private static let seed: UInt64 = 7
    private static let ticks = 120
    private static let caveRunName = "cave-run-5x9.lzfse"
    private static let streamedRunName = "streamed-run-5x9.lzfse"

    /// Opt-in writer: set NOIRPX_WRITE_SAVE_FIXTURES=<absolute directory>.
    func testWriteSaveFixtures() throws {
        guard let path = ProcessInfo.processInfo.environment["NOIRPX_WRITE_SAVE_FIXTURES"] else {
            throw XCTSkip("Set NOIRPX_WRITE_SAVE_FIXTURES=<absolute directory> to write the saves.")
        }
        XCTAssertEqual(FixtureCharacter.width, 5)
        XCTAssertEqual(FixtureCharacter.height, 9)
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let caveRun = try makeCaveRunSave()
        XCTAssertEqual(try SaveCodec().decodeRun(caveRun.bytes).characterPosition, caveRun.position)
        try write(caveRun.bytes, to: directory.appendingPathComponent(Self.caveRunName))
        print("WITCH_SIZE_FIXTURE cave bytes=\(caveRun.bytes.count) position=\(caveRun.position)")

        let streamedRun = try makeStreamedRunSave()
        XCTAssertEqual(try StreamedRunCodec().decode(streamedRun.bytes).run.character.position, streamedRun.position)
        try write(streamedRun.bytes, to: directory.appendingPathComponent(Self.streamedRunName))
        print("WITCH_SIZE_FIXTURE streamed bytes=\(streamedRun.bytes.count) position=\(streamedRun.position)")
    }

    func testOldCaveRunSaveIsRefused() throws {
        let bytes = try read(Self.caveRunName)
        XCTAssertThrowsError(try SaveCodec().decodeRun(bytes)) {
            XCTAssertEqual($0 as? SaveError, .unsupportedRulesVersion(39))
        }
    }

    /// The format is refused before the terrain is looked at.
    func testOldStreamedSaveIsRefused() throws {
        let bytes = try read(Self.streamedRunName)
        XCTAssertThrowsError(try StreamedRunCodec().decode(bytes)) {
            XCTAssertEqual($0 as? StreamedRunSaveError, .unknownFormatVersion(10))
        }
    }

    private func read(_ name: String) throws -> [UInt8] {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name)")
        return [UInt8](try (Data(contentsOf: file) as NSData).decompressed(using: .lzfse) as Data)
    }

    private func makeCaveRunSave() throws -> (bytes: [UInt8], position: CellPosition) {
        var run = try CaveRun(seed: Self.seed, width: 256, height: 128)
        for tick in 0..<Self.ticks {
            try run.advance(horizontal: (tick / 20) % 2 == 0 ? 1 : -1, jump: tick % 30 == 0)
        }
        XCTAssertEqual(run.outcome, .playing)
        let extents = run.world.extents
        let simulation = run.simulation
        let position = try firstTightCell(
            in: SimulationCore.CellRect(minX: extents.minX, minY: extents.minY, maxX: extents.maxX, maxY: extents.maxY),
            isOpen: { !simulation.material(at: $0).blocksCharacter })
        run.character = FixtureCharacter(position: position)
        let wandRuntimes = run.wands.indices.map { index in
            WandController(wand: run.wands[index], manaPool: ManaPool(),
                           seed: run.seed, wandIndex: index).saveRuntimeState()
        }
        let state = try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntimes))
        return (try SaveCodec().encodeRun(state), position)
    }

    private func makeStreamedRunSave() throws -> (bytes: [UInt8], position: CellPosition) {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed) { camera.residency(focus: $0) }
        for tick in 0..<Self.ticks {
            try run.advance(horizontal: (tick / 20) % 2 == 0 ? 1 : -1, jump: tick % 30 == 0) {
                camera.residency(focus: $0)
            }
        }
        XCTAssertEqual(run.vitals.outcome, .playing)
        let center = run.character.position
        let simulation = run.world.simulation
        let position = try firstTightCell(
            in: SimulationCore.CellRect(minX: center.x - 60, minY: center.y - 60, maxX: center.x + 60, maxY: center.y + 60),
            isOpen: { !simulation.material(at: $0).blocksCharacter })
        let character = FixtureCharacter(position: position)
        var world = run.world
        _ = try world.recenter(on: StreamedRun.focus(forCameraCenter: character.cameraCenter))
        let moved = try StreamedRun(restoring: run.start, world: world, character: character, vitals: run.vitals,
                                    usedSanctuaries: run.usedSanctuaries, gold: run.gold,
                                    killed: run.creaturePopulation.killed)
        let bytes = try StreamedRunCodec().encode(moved, wands: WandController.streamedRunStart(seed: run.seed))
        return (bytes, position)
    }

    /// The first cell, from the bottom row up and left to right, on which a
    /// 5 x 9 body is free of rock and a 7 x 16 body is not.
    private func firstTightCell(in area: SimulationCore.CellRect, isOpen: (CellPosition) -> Bool) throws -> CellPosition {
        let width = area.maxX - area.minX + 1
        let height = area.maxY - area.minY + 1
        var open: [Bool] = []
        for y in area.minY...area.maxY {
            for x in area.minX...area.maxX { open.append(isOpen(CellPosition(x: x, y: y))) }
        }
        let room = BodyRoom(width: width, height: height, open: open)
        let small = room.fits(bodyWidth: 5, bodyHeight: 9)
        let large = room.fits(bodyWidth: 7, bodyHeight: 16)
        // A body that leaves the area is not a body in rock.
        let index = try XCTUnwrap(small.indices.first { index in
            small[index] && !large[index] && index % width <= width - 7 && index / width <= height - 16
        })
        let position = CellPosition(x: area.minX + index % width, y: area.minY + index / width)
        func isFree(bodyWidth: Int, bodyHeight: Int) -> Bool {
            (0..<bodyHeight).allSatisfy { row in
                (0..<bodyWidth).allSatisfy { isOpen(CellPosition(x: position.x + $0, y: position.y + row)) }
            }
        }
        XCTAssertTrue(isFree(bodyWidth: 5, bodyHeight: 9))
        XCTAssertFalse(isFree(bodyWidth: 7, bodyHeight: 16))
        return position
    }

    private func write(_ bytes: [UInt8], to file: URL) throws {
        let compressed = try (Data(bytes) as NSData).compressed(using: .lzfse) as Data
        try compressed.write(to: file)
        XCTAssertEqual([UInt8](try (Data(contentsOf: file) as NSData).decompressed(using: .lzfse) as Data), bytes)
    }
}
