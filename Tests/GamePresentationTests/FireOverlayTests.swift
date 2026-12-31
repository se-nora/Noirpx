import XCTest
import GamePresentation
@testable import SimulationCore

final class FireOverlayTests: XCTestCase {
    private let frozen = ChunkRegion(x: 100...100, y: 100...100)

    private static let pitchColdPalette: [[UInt8]] = [
        [131, 89, 173, 255], [142, 100, 184, 255], [120, 78, 162, 255], [125, 86, 168, 255]
    ]
    private static let pitchBurningPalette: [[UInt8]] = [
        [255, 186, 68, 255], [255, 196, 90, 255], [240, 176, 58, 255], [247, 179, 78, 255]
    ]
    private static func isPitchColdPaletteColor(_ pixel: [UInt8]) -> Bool { pitchColdPalette.contains(pixel) }
    private static func isPitchBurningPaletteColor(_ pixel: [UInt8]) -> Bool { pitchBurningPalette.contains(pixel) }

    private func pixel(_ frame: [UInt8], viewport: FixtureViewport, at p: CellPosition) -> [UInt8] {
        let x = p.x - viewport.center.x + viewport.columns / 2
        let y = viewport.rows / 2 - 1 - p.y + viewport.center.y
        let offset = (y * viewport.columns + x) * 4
        return Array(frame[offset..<offset + 4])
    }

    private func contrast(_ a: [UInt8], _ b: [UInt8]) -> Double {
        func luminance(_ color: [UInt8]) -> Double {
            func linear(_ component: UInt8) -> Double {
                let value = Double(component) / 255
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(color[0]) + 0.7152 * linear(color[1]) + 0.0722 * linear(color[2])
        }
        let x = luminance(a), y = luminance(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    private func neighbors(_ cell: CellPosition) -> [CellPosition] {
        [.init(x: cell.x - 1, y: cell.y), .init(x: cell.x + 1, y: cell.y),
         .init(x: cell.x, y: cell.y - 1), .init(x: cell.x, y: cell.y + 1)]
    }

    func testFireAndMovingBurningOilMarkExactPlayerCellsAndQuenchClears() throws {
        let character = FixtureCharacter()
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 1000, drawableHeight: 600,
                                                     center: .init(x: 0, y: 10), longEdgeCells: 200))
        var simulation = Simulation(seed: 42)
        let fire = CellPosition(x: -1, y: 8)
        let oil = CellPosition(x: 1, y: 12)
        let cold = CellPosition(x: 2, y: 10)
        let warmPitch = CellPosition(x: -2, y: 13)
        for (material, position) in [(Material.fire, fire), (.oil, oil), (.oil, cold),
                                     (.pitch, warmPitch)] {
            try simulation.enqueue(.init(tick: 1, position: position, material: material))
        }
        try simulation.advance(activeChunks: frozen)
        try simulation.setThermalState(.init(temperature: 3200, isBurning: true), at: oil)
        try simulation.setThermalState(.init(temperature: 3160), at: cold)
        try simulation.setThermalState(.init(temperature: 3960), at: warmPitch)
        let background: [UInt8] = [15, 20, 31, 255]
        let robe: [UInt8] = [56, 42, 80, 255]
        func frame() -> [UInt8] {
            FixturePixels.rasterize(snapshot: simulation.snapshot, viewport: viewport,
                                    character: character).pixels
        }
        /// What the cell shows without a player.
        func scene(at cell: CellPosition) -> [UInt8] {
            pixel(FixturePixels.rasterize(snapshot: simulation.snapshot, viewport: viewport).pixels,
                  viewport: viewport, at: cell)
        }
        let old = simulation.snapshot
        let isolated = frame()
        for cell in [fire, oil] {
            let mark = pixel(isolated, viewport: viewport, at: cell)
            for neighbor in neighbors(cell) {
                let visible = pixel(isolated, viewport: viewport, at: neighbor)
                XCTAssertEqual(visible, background)
                XCTAssertGreaterThanOrEqual(contrast(mark, visible), 4.5)
            }
            XCTAssertGreaterThanOrEqual(contrast(mark, robe), 4.5)
        }
        for cell in [cold, warmPitch] {
            XCTAssertNotEqual(scene(at: cell), background)
            XCTAssertEqual(pixel(isolated, viewport: viewport, at: cell), scene(at: cell))
        }
        XCTAssertEqual(simulation.snapshot, old)

        try simulation.advance()
        let movedOil = CellPosition(x: 1, y: 11)
        XCTAssertEqual(try simulation.snapshot.material(at: movedOil), .oil)
        XCTAssertTrue(try simulation.snapshot.thermalState(at: movedOil).isBurning)
        for tone in [background, robe] {
            XCTAssertGreaterThanOrEqual(contrast(pixel(frame(), viewport: viewport, at: movedOil), tone), 4.5)
        }
        XCTAssertEqual(pixel(frame(), viewport: viewport, at: oil), scene(at: oil))

        try simulation.enqueue(.init(tick: 3, position: .init(x: 1, y: 12), material: .water))
        try simulation.enqueue(.init(tick: 3, position: fire, material: .empty))
        try simulation.advance()
        // Oil lights at 80 units of 40 temperature steps. Out, it is colder than that.
        let quenched = try simulation.snapshot.thermalState(at: movedOil)
        XCTAssertFalse(quenched.isBurning)
        XCTAssertEqual(quenched.fireElapsed, 0)
        XCTAssertLessThan(quenched.temperature, 80 * 40)
        for cell in [movedOil, fire] {
            XCTAssertEqual(pixel(frame(), viewport: viewport, at: cell), scene(at: cell))
        }
    }

    func testAllAdjacentPitchEdgesAreVisibleWithoutFalsePositives() throws {
        let character = FixtureCharacter()
        let p = character.position
        let edges = [CellPosition(x: p.x - 1, y: p.y + 3),
                     .init(x: p.x + FixtureCharacter.width, y: p.y + 3),
                     .init(x: p.x + 2, y: p.y - 1),
                     .init(x: p.x + 2, y: p.y + FixtureCharacter.height)]
        let outside = [CellPosition(x: p.x - 2, y: p.y + 3),
                       .init(x: p.x + FixtureCharacter.width + 1, y: p.y + 3),
                       .init(x: p.x + 2, y: p.y - 2),
                       .init(x: p.x + 2, y: p.y + FixtureCharacter.height + 1)]
        let cold = CellPosition(x: p.x - 1, y: p.y + 2)
        let corner = CellPosition(x: p.x - 1, y: p.y - 1)
        var simulation = Simulation(seed: 0)
        for cell in edges + [cold, corner] {
            try simulation.enqueue(.init(tick: 1, position: cell, material: .pitch))
        }
        try simulation.advance(activeChunks: frozen)
        for cell in edges + [corner] {
            try simulation.setThermalState(.init(temperature: 4000, isBurning: true), at: cell)
        }
        try simulation.setThermalState(.init(temperature: 3960), at: cold)
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 1000, drawableHeight: 600,
                                                     center: .init(x: 0, y: 10), longEdgeCells: 200))
        let snapshot = simulation.snapshot
        let frame = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport,
                                            character: character).pixels
        for (cell, outer) in zip(edges, outside) {
            let mark = pixel(frame, viewport: viewport, at: cell)
            let visible = neighbors(cell).map { pixel(frame, viewport: viewport, at: $0) }
            XCTAssertGreaterThanOrEqual(visible.map { contrast(mark, $0) }.max()!, 4.5)
            let actualBackground = pixel(frame, viewport: viewport, at: outer)
            XCTAssertEqual(actualBackground, [15, 20, 31, 255])
            XCTAssertGreaterThanOrEqual(contrast(mark, actualBackground), 4.5)
        }
        XCTAssertTrue(Self.isPitchColdPaletteColor(pixel(frame, viewport: viewport, at: cold)))
        XCTAssertTrue(Self.isPitchBurningPaletteColor(pixel(frame, viewport: viewport, at: corner)))
        XCTAssertEqual(pixel(frame, viewport: viewport, at: .init(x: p.x - 1, y: p.y + 4)),
                       [15, 20, 31, 255])
        XCTAssertEqual(simulation.snapshot, snapshot)
        for cell in edges { try simulation.setThermalState(.zero, at: cell) }
        let extinguished = FixturePixels.rasterize(snapshot: simulation.snapshot, viewport: viewport,
                                                   character: character).pixels
        for cell in edges {
            XCTAssertTrue(Self.isPitchColdPaletteColor(pixel(extinguished, viewport: viewport, at: cell)))
        }
    }

    func testFullBodyAndContiguousPitchRemainPatternedAgainstVisibleNeighbors() throws {
        let character = FixtureCharacter()
        let p = character.position
        let body = (0..<FixtureCharacter.height).flatMap { dy in
            (0..<FixtureCharacter.width).map { dx in CellPosition(x: p.x + dx, y: p.y + dy) }
        }
        let pitch = (0..<FixtureCharacter.width).map {
            CellPosition(x: p.x + $0, y: p.y + FixtureCharacter.height)
        }
        var simulation = Simulation(seed: 0)
        for cell in body { try simulation.enqueue(.init(tick: 1, position: cell, material: .fire)) }
        for cell in pitch { try simulation.enqueue(.init(tick: 1, position: cell, material: .pitch)) }
        try simulation.advance(activeChunks: frozen)
        for cell in pitch { try simulation.setThermalState(.init(temperature: 4000, isBurning: true), at: cell) }
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 1000, drawableHeight: 600,
                                                     center: .init(x: 0, y: 10), longEdgeCells: 200))
        let frame = FixturePixels.rasterize(snapshot: simulation.snapshot, viewport: viewport,
                                            character: character).pixels
        let marked = Set(body + pitch)
        let interior = Set(marked.filter { neighbors($0).allSatisfy { marked.contains($0) } })
        XCTAssertFalse(interior.isEmpty)
        for cell in marked {
            let color = pixel(frame, viewport: viewport, at: cell)
            XCTAssertTrue(color == [0, 0, 0, 255] || color == [255, 255, 255, 255])
            for other in neighbors(cell) where !marked.contains(other) {
                let background = pixel(frame, viewport: viewport, at: other)
                XCTAssertEqual(background, [15, 20, 31, 255])
                XCTAssertGreaterThanOrEqual(contrast(color, background), 4.5)
            }
            if interior.contains(cell) {
                for other in neighbors(cell) where interior.contains(other) {
                    XCTAssertGreaterThanOrEqual(contrast(color, pixel(frame, viewport: viewport, at: other)), 20.9)
                }
            }
        }
        let scene = CellPosition(x: p.x - 1, y: p.y + FixtureCharacter.height)
        let background = pixel(frame, viewport: viewport, at: scene)
        XCTAssertEqual(background, [15, 20, 31, 255])
        XCTAssertTrue(pitch.contains {
            let above = CellPosition(x: $0.x, y: $0.y + 1)
            return pixel(frame, viewport: viewport, at: above) == background
                && contrast(pixel(frame, viewport: viewport, at: $0),
                            pixel(frame, viewport: viewport, at: above)) >= 4.5
        })
    }

    func testTwoAdjacentPitchCellsBothContrastWithActualDarkBoundary() throws {
        let character = FixtureCharacter(position: .init(x: -2, y: -1))
        let pitch = [CellPosition(x: 0, y: 8), .init(x: 1, y: 8)]
        var simulation = Simulation(seed: 0)
        for cell in pitch { try simulation.enqueue(.init(tick: 1, position: cell, material: .pitch)) }
        try simulation.advance(activeChunks: frozen)
        for cell in pitch { try simulation.setThermalState(.init(temperature: 4000, isBurning: true), at: cell) }
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 1000, drawableHeight: 600,
                                                     center: .init(x: 0, y: 3), longEdgeCells: 200))
        let frame = FixturePixels.rasterize(snapshot: simulation.snapshot, viewport: viewport,
                                            character: character).pixels
        for cell in pitch {
            let above = CellPosition(x: cell.x, y: cell.y + 1)
            let background = pixel(frame, viewport: viewport, at: above)
            XCTAssertEqual(background, [15, 20, 31, 255])
            XCTAssertGreaterThanOrEqual(contrast(pixel(frame, viewport: viewport, at: cell), background), 4.5)
        }
    }
}
