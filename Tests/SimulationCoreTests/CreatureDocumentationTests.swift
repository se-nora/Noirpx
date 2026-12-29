import XCTest
@testable import SimulationCore

/// `docs/interfaces/creatures.md` agrees with the species catalog, the biome
/// rosters, the placement gaps the roster tests pin and the anatomies.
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

    /// The loot cell: the shared tables by name, any other by its species and
    /// the flasks it can drop, then the flask the species carries.
    private func loot(of entry: CreatureSpecies) -> String {
        let table: String
        switch entry.lootTable {
        case .standard: table = "standard"
        case .none: table = "none"
        default:
            let flasks = entry.lootTable.entries.compactMap { lootEntry -> String? in
                guard case .flask(let fill) = lootEntry.drop else { return nil }
                return "\(fill.material) flask"
            }
            table = "\(entry.id) (\(flasks.joined(separator: ", ")))"
        }
        guard let carried = entry.carriedFlask else { return table }
        return "\(table), carries \(carried.cells) \(carried.material)"
    }

    private func status(of kind: Creature.Kind) -> String {
        let marks = Set(levels.map { mark(kind, level: $0) })
        if marks.contains("S") { return "split child" }
        return marks == ["-"] ? "not spawned: no roster row" : "rostered"
    }

    func testSpeciesTableMatchesTheCatalog() throws {
        let species = try table("Species")
        let rows = try rowsByID(species)
        let header = [
            "id", "size", "segments", "health", "movement", "attack", "resistance, armor",
            "faction", "gold", "loot", "detection", "spawn tags", "status",
        ]
        XCTAssertEqual(species.first, header)
        for kind in Creature.Kind.allCases {
            let entry = SimulationCore.species(for: kind)
            let row = try XCTUnwrap(rows[entry.id], "no row for \(entry.id)")
            let faction = try XCTUnwrap(entry.faction, "\(entry.id) has no faction to document")
            let expected = [
                "`\(entry.id)`", "\(entry.width)x\(entry.height)", "\(entry.segmentCount)",
                "\(entry.maxHealth)", entry.movementMode.rawValue, entry.attackMode.rawValue,
                "\(entry.defenseProfile), \(entry.baseArmor)", faction.rawValue,
                "\(entry.goldDropCount)", loot(of: entry), "\(entry.detectionRadius)",
                entry.spawnTags.isEmpty ? "none" : entry.spawnTags.joined(separator: ", "),
                status(of: kind),
            ]
            XCTAssertEqual(expected.count, header.count)
            for (name, cells) in zip(header, zip(row, expected)) {
                XCTAssertEqual(cells.0, cells.1, "\(entry.id) \(name)")
            }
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

    func testAnatomyTableMatchesTheAnatomies() throws {
        let anatomies = try table("Anatomy")
        let rows = try rowsByID(anatomies)
        XCTAssertEqual(anatomies.first, ["id", "plan", "strength", "joints", "working ends"])
        for kind in Creature.Kind.allCases {
            let id = species(for: kind).id
            let anatomy = CreatureAnatomy.anatomy(for: kind)
            let ends = anatomy.joints.filter(\.isWorkingEnd).map { "`\($0.name)`" }
            let row = try XCTUnwrap(rows[id], "no row for \(id)")
            XCTAssertEqual(row, ["`\(id)`", "\(anatomy.plan)", "\(anatomy.strength)", "\(anatomy.joints.count)",
                                 ends.isEmpty ? "none" : ends.joined(separator: ", ")], id)
        }
    }
}
