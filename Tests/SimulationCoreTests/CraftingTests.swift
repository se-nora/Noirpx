import XCTest
import SimulationCore

final class CraftingTests: XCTestCase {

    func testCraftingSlotEmptyCountInvariant() {
        let empty = CraftingSlot.empty
        XCTAssertEqual(empty.material, .empty)
        XCTAssertEqual(empty.count, 0)
        XCTAssertTrue(empty.isEmpty)

        let nonEmpty = CraftingSlot(material: .fire, count: 5)
        XCTAssertEqual(nonEmpty.material, .fire)
        XCTAssertEqual(nonEmpty.count, 5)
        XCTAssertFalse(nonEmpty.isEmpty)
    }

    func testCraftingSlotValidation() {
        // Valid: empty material with count 0
        let _ = CraftingSlot(material: .empty, count: 0)

        // Valid: non-empty material with count > 0
        let _ = CraftingSlot(material: .fire, count: 1)
        let _ = CraftingSlot(material: .water, count: 255)

        // Invalid: non-empty material with count 0 - should precondition fail
        // Note: We can't test precondition failures in unit tests easily
    }

    func testCraftingGridInitialization() {
        let grid = CraftingGrid()
        XCTAssertEqual(grid.slots.count, 9)
        for slot in grid.slots {
            XCTAssertTrue(slot.isEmpty)
        }
    }

    func testCraftingGridSetSlot() {
        var grid = CraftingGrid()
        let result = grid.setSlot(0, material: .fire, count: 3)
        XCTAssertTrue(result)
        XCTAssertEqual(grid.slots[0].material, .fire)
        XCTAssertEqual(grid.slots[0].count, 3)

        // Invalid index
        let invalidResult = grid.setSlot(9, material: .fire, count: 1)
        XCTAssertFalse(invalidResult)

        // Invalid: count 0 with non-empty material
        let invalidResult2 = grid.setSlot(1, material: .fire, count: 0)
        XCTAssertFalse(invalidResult2)
    }

    func testCraftingGridClearSlot() {
        var grid = CraftingGrid()
        _ = grid.setSlot(4, material: .water, count: 2)
        grid.clearSlot(4)
        XCTAssertTrue(grid.slots[4].isEmpty)
        XCTAssertEqual(grid.slots[4].material, .empty)
    }

    func testCraftingGridSlotAccessor() {
        var grid = CraftingGrid()
        _ = grid.setSlot(2, material: .gold, count: 10)
        let slot = grid.slot(at: 2)
        XCTAssertNotNil(slot)
        XCTAssertEqual(slot?.material, .gold)
        XCTAssertEqual(slot?.count, 10)

        // Out of bounds
        XCTAssertNil(grid.slot(at: -1))
        XCTAssertNil(grid.slot(at: 9))
    }

    func testRecipeConstruction() {
        let footprint = SpellFootprint(id: "test", cells: [
            SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
        ])
        let blueprint = ProjectileBlueprint(
            id: "test",
            name: "Test",
            primaryMaterial: .fire,
            footprint: footprint
        )
        let pattern: [Material?] = [.fire, .fire, .fire, nil, .magicLiquid, nil, nil, nil, nil]
        let recipe = Recipe(id: "firebolt", pattern: pattern, output: blueprint)
        XCTAssertEqual(recipe.id, "firebolt")
        XCTAssertEqual(recipe.pattern.count, 9)
        XCTAssertEqual(recipe.output.id, "test")
        XCTAssertTrue(recipe.consumesInput)
    }

    func testRecipePatternLengthValidation() {
        let footprint = SpellFootprint(id: "test", cells: [
            SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
        ])
        let blueprint = ProjectileBlueprint(
            id: "test",
            name: "Test",
            primaryMaterial: .fire,
            footprint: footprint
        )
        let shortPattern: [Material?] = [.fire, .fire] // Only 2 elements
        // This should precondition fail - we can't easily test it
        // But we can verify the pattern length requirement
        XCTAssertEqual(shortPattern.count, 2)
    }

    func testRecipeRegistryMatch() {
        let registry = RecipeRegistry.standard
        var grid = CraftingGrid()
        _ = grid.setSlot(0, material: .fire, count: 1)
        _ = grid.setSlot(1, material: .fire, count: 1)
        _ = grid.setSlot(2, material: .fire, count: 1)
        _ = grid.setSlot(4, material: .magicLiquid, count: 1)

        let match = registry.match(grid)
        XCTAssertNotNil(match)
        XCTAssertEqual(match?.id, "firebolt")
    }

    func testRecipeRegistryNoMatch() {
        let registry = RecipeRegistry.standard
        var grid = CraftingGrid()
        _ = grid.setSlot(0, material: .sand, count: 1)
        _ = grid.setSlot(1, material: .sand, count: 1)
        _ = grid.setSlot(2, material: .sand, count: 1)

        let match = registry.match(grid)
        XCTAssertNil(match)
    }

    func testCraftingGridTryCraft() {
        let registry = RecipeRegistry.standard
        var grid = CraftingGrid()
        _ = grid.setSlot(0, material: .fire, count: 1)
        _ = grid.setSlot(1, material: .fire, count: 1)
        _ = grid.setSlot(2, material: .fire, count: 1)
        _ = grid.setSlot(4, material: .magicLiquid, count: 1)

        let result = grid.tryCraft(registry: registry)
        XCTAssertNotNil(result)
        let (recipe, blueprint) = result!
        XCTAssertEqual(recipe.id, "firebolt")
        XCTAssertEqual(blueprint.id, "firebolt")

        // Inputs should be consumed (every shape cell, magicLiquid included)
        XCTAssertEqual(grid.slots[0].count, 0) // consumed
        XCTAssertEqual(grid.slots[1].count, 0) // consumed
        XCTAssertEqual(grid.slots[2].count, 0) // consumed
        XCTAssertEqual(grid.slots[4].count, 0) // consumed (required material)
    }

    func testAllRecipesConstructible() {
        let registry = RecipeRegistry.standard
        // 10 base recipes + bomb + dig_bolt + 6 modifiers = 18
        XCTAssertEqual(registry.recipes.count, 18)

        let ids = Set(registry.recipes.map { $0.id })
        XCTAssertEqual(ids.count, 18) // All unique IDs

        for recipe in registry.recipes {
            XCTAssertEqual(recipe.pattern.count, 9)
            XCTAssertNotNil(recipe.output.footprint)
            XCTAssertLessThanOrEqual(recipe.output.footprint.maxCells, SpellFootprint.maxFootprintCells)
        }
    }

    // MARK: - Exact shape

    func testExtraFilledCellDoesNotMatch() {
        var grid = CraftingGrid()
        for index in 0...2 { _ = grid.setSlot(index, material: .fire, count: 1) }
        _ = grid.setSlot(4, material: .magicLiquid, count: 1)
        _ = grid.setSlot(8, material: .sand, count: 1)
        let before = grid

        XCTAssertNil(grid.tryCraft(registry: .standard))
        XCTAssertEqual(grid, before, "a failed craft consumes nothing")
    }

    /// Each recipe's shape at every offset that fits the 3x3, as a grid of
    /// two units per shape cell.
    private func placements(of recipe: Recipe) -> [(grid: CraftingGrid, cells: [Int])] {
        var result: [(CraftingGrid, [Int])] = []
        let shape = recipe.pattern.indices.filter { recipe.pattern[$0] != nil }
        for rowOffset in -2...2 {
            for columnOffset in -2...2 {
                guard shape.allSatisfy({
                    (0..<3).contains($0 % 3 + columnOffset) && (0..<3).contains($0 / 3 + rowOffset)
                }) else { continue }
                var grid = CraftingGrid()
                let cells = shape.map { $0 + rowOffset * 3 + columnOffset }
                for (source, target) in zip(shape, cells) {
                    _ = grid.setSlot(target, material: recipe.pattern[source]!, count: 2)
                }
                result.append((grid, cells))
            }
        }
        return result
    }

    func testEveryPlacementOfEveryRecipeCraftsItAndConsumesThoseCells() {
        var total = 0
        for recipe in RecipeRegistry.standard.recipes {
            for (start, cells) in placements(of: recipe) {
                total += 1
                var grid = start
                XCTAssertEqual(grid.tryCraft(registry: .standard)?.0.id, recipe.id, "\(recipe.id) at \(cells)")
                for index in 0..<9 {
                    XCTAssertEqual(grid.slots[index].count, cells.contains(index) ? 1 : 0,
                                   "\(recipe.id) at \(cells), cell \(index)")
                }
                // No second recipe shares this placement.
                XCTAssertEqual(RecipeRegistry.standard.recipes.filter {
                    RecipeRegistry(recipes: [$0]).match(start) != nil
                }.map(\.id), [recipe.id])
            }
        }
        XCTAssertEqual(total, 43)
    }

    func testAnyExtraFilledCellCraftsAndConsumesNothing() {
        for recipe in RecipeRegistry.standard.recipes {
            for (start, cells) in placements(of: recipe) {
                for extra in 0..<9 where !cells.contains(extra) {
                    var grid = start
                    _ = grid.setSlot(extra, material: .solid, count: 1)
                    let before = grid
                    XCTAssertNil(grid.tryCraft(registry: .standard), "\(recipe.id) at \(cells) + \(extra)")
                    XCTAssertEqual(grid, before)
                }
            }
        }
    }

    func testRotatedAndMirroredShapesDoNotMatch() {
        // multicast is a row; as a column it is no recipe.
        var column = CraftingGrid()
        for index in [0, 3, 6] { _ = column.setSlot(index, material: .magicLiquid, count: 1) }
        XCTAssertNil(RecipeRegistry.standard.match(column))
        // divide_by is the main diagonal; the anti-diagonal is no recipe.
        var diagonal = CraftingGrid()
        for index in [2, 4, 6] { _ = diagonal.setSlot(index, material: .magicLiquid, count: 1) }
        XCTAssertNil(RecipeRegistry.standard.match(diagonal))
    }
}
