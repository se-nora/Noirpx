import InputAdapters
import SimulationCore
import WorldTestSupport
import XCTest

final class InputSnapshotTests: XCTestCase {
    /// Every field differs from `.empty`, and every command case appears.
    private let full = InputSnapshot(
        horizontal: -1,
        heldJump: true,
        paintHeld: true,
        paintCell: CellPosition(x: -3, y: 7),
        castHeld: true,
        castAim: CellPosition(x: 40, y: -12),
        brushRadius: 9,
        selectedMaterial: .water,
        explosionBrushSelected: true,
        jump: true,
        paintPressed: true,
        paintPressCell: CellPosition(x: -4, y: -5),
        castPressed: true,
        paintClicks: [
            .init(cell: CellPosition(x: 1, y: 2), material: .lava),
            .init(cell: CellPosition(x: -1, y: -2), material: .empty),
        ],
        paintStrokes: [
            .init(from: CellPosition(x: 0, y: 0), to: CellPosition(x: -8, y: 3), radius: 4, material: .oil),
            .init(from: CellPosition(x: -8, y: 3), to: CellPosition(x: 5, y: -6), radius: 128, material: .ice),
        ],
        fluidActions: [
            .collect(at: CellPosition(x: 1, y: 1)),
            .pour(at: CellPosition(x: -2, y: 2)),
            .throwFlask(at: CellPosition(x: 3, y: -3)),
        ],
        wandSlotDelta: -2,
        craftingActions: [
            .tryCraft,
            .placeInGrid(index: 4, material: .gold),
            .clearGridSlot(index: 8),
            .toggleGrid,
        ],
        runControl: .restart(newSeed: true)
    )

    func testInputSnapshot_codable() throws {
        let fields = Array(Mirror(reflecting: full).children)
        let emptyFields = Array(Mirror(reflecting: InputSnapshot.empty).children)
        XCTAssertEqual(fields.count, 19)
        for (field, emptyField) in zip(fields, emptyFields) {
            XCTAssertNotEqual(String(describing: field.value), String(describing: emptyField.value),
                              "\(field.label ?? "?") is left at its default")
        }
        XCTAssertEqual(Set(full.fluidActions.map(caseIndex)), Set(0..<3))
        XCTAssertEqual(Set(full.craftingActions.map(caseIndex)), Set(0..<4))
        XCTAssertEqual(try roundTrip(full), full)

        let requests: [RunControlRequest] = [
            .restart(newSeed: false),
            .newRun(seed: DailyWorld.seed, modifiers: [.hardcore, .pacifist]),
            .newRun(seed: nil, modifiers: []),
            .nextLevel,
            .exitSanctuary,
            .purchaseSanctuaryOffer(offerId: "heal"),
        ]
        XCTAssertEqual(Set(requests.map(caseIndex)), Set(0..<5))
        for request in requests {
            let snapshot = InputSnapshot(runControl: request)
            XCTAssertEqual(try roundTrip(snapshot), snapshot)
        }

        XCTAssertEqual(try roundTrip(InputSnapshot.empty), .empty)
    }

    func testInputSnapshot_clearOneShotsResetsOnlyOneShots() {
        var cleared = full
        cleared.clearOneShots()

        let heldOnly = InputSnapshot(
            horizontal: full.horizontal,
            heldJump: full.heldJump,
            paintHeld: full.paintHeld,
            paintCell: full.paintCell,
            castHeld: full.castHeld,
            castAim: full.castAim,
            brushRadius: full.brushRadius,
            selectedMaterial: full.selectedMaterial,
            explosionBrushSelected: full.explosionBrushSelected
        )
        XCTAssertEqual(cleared, heldOnly)
    }

    func testInputSnapshot_initClampsHorizontalAndBrushRadius() {
        XCTAssertEqual(InputSnapshot(horizontal: 5).horizontal, 1)
        XCTAssertEqual(InputSnapshot(horizontal: -9).horizontal, -1)
        XCTAssertEqual(InputSnapshot(brushRadius: 0).brushRadius, 1)
        XCTAssertEqual(InputSnapshot(brushRadius: 200).brushRadius, 128)
        XCTAssertEqual(InputSnapshot.maxBrushRadius, 128)
    }

    func testDecodingDoesNotClamp() throws {
        let encoded = try JSONEncoder().encode(InputSnapshot.empty)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object["horizontal"] = 5
        object["brushRadius"] = 0
        let decoded = try JSONDecoder().decode(InputSnapshot.self,
                                               from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(decoded.horizontal, 5)
        XCTAssertEqual(decoded.brushRadius, 0)
    }

    func testPaintStroke_initClampsRadius() {
        let cell = CellPosition(x: 0, y: 0)
        XCTAssertEqual(InputSnapshot.PaintStroke(from: cell, to: cell, radius: 0, material: .sand).radius, 1)
        XCTAssertEqual(InputSnapshot.PaintStroke(from: cell, to: cell, radius: 200, material: .sand).radius, 128)
    }

    func testInputSnapshot_emptyDefaults() {
        let empty = InputSnapshot.empty
        XCTAssertEqual(empty.horizontal, 0)
        XCTAssertFalse(empty.heldJump)
        XCTAssertFalse(empty.paintHeld)
        XCTAssertNil(empty.paintCell)
        XCTAssertFalse(empty.castHeld)
        XCTAssertNil(empty.castAim)
        XCTAssertEqual(empty.brushRadius, 1)
        XCTAssertEqual(empty.selectedMaterial, .sand)
        XCTAssertFalse(empty.explosionBrushSelected)
        XCTAssertFalse(empty.jump)
        XCTAssertFalse(empty.paintPressed)
        XCTAssertNil(empty.paintPressCell)
        XCTAssertFalse(empty.castPressed)
        XCTAssertTrue(empty.paintClicks.isEmpty)
        XCTAssertTrue(empty.paintStrokes.isEmpty)
        XCTAssertTrue(empty.fluidActions.isEmpty)
        XCTAssertEqual(empty.wandSlotDelta, 0)
        XCTAssertTrue(empty.craftingActions.isEmpty)
        XCTAssertNil(empty.runControl)
    }

    func testCellPositionAndMaterial_jsonForm() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let cell = try encoder.encode(CellPosition(x: -3, y: 7))
        XCTAssertEqual(String(decoding: cell, as: UTF8.self), #"{"x":-3,"y":7}"#)

        for material in Material.allCases {
            let data = try encoder.encode(material)
            XCTAssertEqual(String(decoding: data, as: UTF8.self), "\(material.rawValue)")
            XCTAssertEqual(try JSONDecoder().decode(Material.self, from: data), material)
        }
        XCTAssertThrowsError(try JSONDecoder().decode(Material.self, from: Data("255".utf8)))
    }

    func testInputCommands_unknownCaseNameFailsToDecode() {
        let data = Data(#"{"explode":{}}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(FluidAction.self, from: data))
        XCTAssertThrowsError(try JSONDecoder().decode(CraftingAction.self, from: data))
        XCTAssertThrowsError(try JSONDecoder().decode(RunControlRequest.self, from: data))
    }

    private func roundTrip(_ snapshot: InputSnapshot) throws -> InputSnapshot {
        try JSONDecoder().decode(InputSnapshot.self, from: JSONEncoder().encode(snapshot))
    }

    private func caseIndex(_ action: FluidAction) -> Int {
        switch action {
        case .collect: 0
        case .pour: 1
        case .throwFlask: 2
        }
    }

    private func caseIndex(_ action: CraftingAction) -> Int {
        switch action {
        case .tryCraft: 0
        case .placeInGrid: 1
        case .clearGridSlot: 2
        case .toggleGrid: 3
        }
    }

    private func caseIndex(_ request: RunControlRequest) -> Int {
        switch request {
        case .restart: 0
        case .newRun: 1
        case .nextLevel: 2
        case .exitSanctuary: 3
        case .purchaseSanctuaryOffer: 4
        }
    }

    func testCharacterInput_mapsMovementFields() {
        let snapshot = InputSnapshot(horizontal: -1, heldJump: true, jump: true)
        XCTAssertEqual(snapshot.characterInput, CharacterInput(horizontal: -1, jump: true, heldJump: true))
        XCTAssertEqual(InputSnapshot(horizontal: 1).characterInput, CharacterInput(horizontal: 1))
        XCTAssertEqual(InputSnapshot.empty.characterInput, CharacterInput())
    }

    func testCharacterInput_clampsHorizontalAssignedAfterInit() {
        var snapshot = InputSnapshot.empty
        snapshot.horizontal = 5
        XCTAssertEqual(snapshot.horizontal, 5)
        XCTAssertEqual(snapshot.characterInput.horizontal, 1)
        snapshot.horizontal = -9
        XCTAssertEqual(snapshot.characterInput.horizontal, -1)
        snapshot.horizontal = Int8.min
        XCTAssertEqual(snapshot.characterInput.horizontal, -1)
    }
}
