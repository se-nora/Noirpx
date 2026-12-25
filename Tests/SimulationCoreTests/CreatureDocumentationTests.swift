import XCTest
@testable import SimulationCore

/// `docs/interfaces/creatures.md` agrees with the species catalog, the biome
/// rosters and the placement gaps the roster tests pin.
final class CreatureDocumentationTests: XCTestCase {
    private let levels = 1...CaveBiomeRoster.allSpecsCount

    /// The cells of every row of the first table under `## heading`, the
    /// header row first and the separator row left out.
    private func table(_ heading: String) throws -> [[String]] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let document = try String(contentsOf: root.appendingPathComponent("docs/interfaces/creatures.md"),
                                  encoding: .utf8)
        let lines = document.components(separatedBy: "\n")
        let start = try XCTUnwrap(lines.firstIndex(of: "## \(heading)"), "no section \(heading)")
        let section = lines[(start + 1)...].prefix { !$0.hasPrefix("## ") }
        let rows = section.drop { !$0.hasPrefix("|") }.prefix { $0.hasPrefix("|") }.map { line in
            line.split(separator: "|", omittingEmptySubsequences: false).dropFirst().dropLast()
                .map { $0.trimmingCharacters(in: .whitespaces) }
        }
        XCTAssertGreaterThan(rows.count, 2, "no table under \(heading)")
        return rows.enumerated().filter { $0.offset != 1 }.map(\.element)
    }

    /// The table's rows by species id (a backticked first column), requiring
    /// one row per catalog species and every row as wide as the header.
    private func rowsByID(_ table: [[String]]) throws -> [String: [String]] {
        let header = try XCTUnwrap(table.first)
        var rows: [String: [String]] = [:]
        for row in table.dropFirst() {
            XCTAssertEqual(row.count, header.count, "\(row)")
            let id = try XCTUnwrap(row.first).trimmingCharacters(in: CharacterSet(charactersIn: "`"))
            XCTAssertEqual(row.first, "`\(id)`")
            XCTAssertNil(rows.updateValue(row, forKey: id), "two rows for \(id)")
        }
        XCTAssertEqual(Set(rows.keys), Set(speciesCatalog.map(\.id)))
        return rows
    }

    private func column(_ name: String, of table: [[String]]) throws -> Int {
        try XCTUnwrap(table.first?.firstIndex(of: name), "no column \(name)")
    }

    func testSpeciesTableMatchesTheCatalog() throws {
        let species = try table("Species")
        let rows = try rowsByID(species)
        let size = try column("size", of: species)
        let health = try column("health", of: species)
        let faction = try column("faction", of: species)
        for entry in speciesCatalog {
            let row = try XCTUnwrap(rows[entry.id], "no row for \(entry.id)")
            XCTAssertEqual(row[size], "\(entry.width)x\(entry.height)", "\(entry.id) size")
            XCTAssertEqual(row[health], "\(entry.maxHealth)", "\(entry.id) health")
            XCTAssertEqual(row[faction], entry.faction?.rawValue, "\(entry.id) faction")
        }
    }

    /// `R` places in both modes, `C` Cave Run only, `B` streamed only, `0`
    /// rostered but places in neither, `S` split child only, `-` not rostered.
    private func mark(_ kind: Creature.Kind, level: Int) -> String {
        let rostered = CaveBiomeRoster.config(forLevel: level, height: 512).creatureRoster.map(\.kind)
        if rostered.contains(kind) {
            let caveRunGap = CreatureRosterBreadthTests.caveRunRowGaps.contains(.init(level: level, kind: kind))
            let streamedGap = StreamedCreatureSpawnPlanTests.streamedRowGaps.contains("b\(level - 1) \(kind)")
            switch (caveRunGap, streamedGap) {
            case (false, false): return "R"
            case (false, true): return "C"
            case (true, false): return "B"
            case (true, true): return "0"
            }
        }
        var pending = rostered
        var children: Set<Creature.Kind> = []
        while let parent = pending.popLast() {
            if let child = species(for: parent).splitProfile?.childKind, children.insert(child).inserted {
                pending.append(child)
            }
        }
        return children.contains(kind) ? "S" : "-"
    }

    func testBiomeMatrixMatchesTheRostersAndPlacementGaps() throws {
        let matrix = try table("Biome matrix")
        let rows = try rowsByID(matrix)
        XCTAssertEqual(matrix.first, ["id"] + levels.map { "L\($0)" })
        for kind in Creature.Kind.allCases {
            let id = species(for: kind).id
            let row = try XCTUnwrap(rows[id], "no row for \(id)")
            XCTAssertEqual(Array(row.dropFirst()), levels.map { mark(kind, level: $0) }, id)
        }
    }
}
