import XCTest
@testable import SimulationCore

/// Fails when an enum or option set that `SaveCodec` persists changes without a
/// `SaveCodec.rulesVersion` bump. An old save would otherwise decode into the
/// wrong case, or fail its digest, with no error naming the cause.
///
/// Each row pins the ordered case list (with the persisted code where the
/// code can be read through the real encoder or `rawValue`) as explicit
/// literals, never derived from the live enum. Adding, removing, reordering or
/// renaming a case requires a bump, even when the new case is appended.
/// The exception is an appended creature kind (`docs/interfaces/save-format.md`):
/// update its row only.
///
/// Limits: rows 8, 11, 12 and 14 (`CaveRun.Outcome`, `BeaconRun.Outcome`,
/// `BeaconRun.DamageSource`, `WandController.CastState`) pin case names only,
/// not the private code mappings inside `SaveCodec`: a swapped code is not
/// detected, and a harmless declaration reorder fails. `Creature.Kind` and
/// `Creature.State` order also feeds the session digest (`CaveRun.swift`
/// ~654-655). Persisted string IDs (spell `blueprintId`, modifier-queue ids,
/// `biomeName`) are a known gap: they are not pinned here.
///
/// `CaveRun.DamageCause` (`PlayerVitals.DamageCause`) is persisted by the
/// canonical run format and by the streamed run format (NRSW), both through
/// `PlayerVitals.DamageCause.saveCode`, so a code appended there ships with a
/// format version bump of both, which rejects older saves, instead of a rules
/// bump.
final class SaveRulesVersionGuardTests: XCTestCase {

    /// `SaveCodec.rulesVersion` the pinned tables below were last checked against.
    static let recordedRulesVersion: UInt16 = 36

    struct PersistedTable {
        let name: String
        let persistedAs: String
        let pinned: [String]
        let live: [String]
    }

    // MARK: - Guard messages

    static func violation(of table: PersistedTable) -> String? {
        if table.live == table.pinned { return nil }
        return "\(table.name) persisted cases changed (\(table.persistedAs)). "
            + "Pinned at SaveCodec.rulesVersion \(recordedRulesVersion): [\(table.pinned.joined(separator: ", "))]; "
            + "live: [\(table.live.joined(separator: ", "))]. "
            + "A save written before this change may decode into the wrong case or fail its digest: "
            + "bump SaveCodec.rulesVersion, then update the \(table.name) row and recordedRulesVersion in SaveRulesVersionGuardTests."
    }

    static func rulesVersionViolation(enumName: String, current: UInt16) -> String? {
        if current == recordedRulesVersion { return nil }
        return "\(enumName) table was recorded at SaveCodec.rulesVersion \(recordedRulesVersion) "
            + "but SaveCodec.rulesVersion is \(current): re-check the \(enumName) row against SaveCodec, "
            + "then set recordedRulesVersion to \(current)."
    }

    // MARK: - Live probes

    /// Bytes a real `SaveCodec.Encoder` helper writes, as "b0,b1,...".
    private static func code(_ write: (SaveCodec.Encoder) -> Void) -> String {
        let encoder = SaveCodec.Encoder()
        write(encoder)
        return encoder.bytes.map(String.init).joined(separator: ",")
    }

    /// Mirrors SaveCodec's inline cast-state code table (encode ~1633-1643,
    /// decode ~2222-2236). The switch has no default on purpose: a new
    /// `CastState` case stops it compiling (a compile error, not the guard
    /// message). Give the case a code in SaveCodec, bump `SaveCodec.rulesVersion`,
    /// extend this switch and the pinned row.
    private static func castStateEntry(_ state: WandController.CastState) -> String {
        switch state {
        case .idle: return "idle=0"
        case .casting: return "casting=1"
        case .recharging: return "recharging=2"
        }
    }

    /// Mirrors SaveCodec's private drop kind bytes for saved pickups. Like
    /// `castStateEntry`, the switch has no default, so a new `LootDrop` case
    /// stops it compiling.
    private static func lootDropEntry(_ drop: LootDrop) -> String {
        switch drop {
        case .gold: return "gold=1"
        case .flask: return "flask=2"
        case .wandPart: return "wandPart=3"
        }
    }

    // MARK: - Tables

    static func persistedTables() -> [PersistedTable] {
        // Option-set bits: an unnamed new bit is not seen here (RunModifiers
        // has no list of its bits), so a new modifier needs its name added to
        // `modifierNames` for this row to notice it.
        let modifierBits: [String] = (0..<16).compactMap { bit in
            let modifiers = RunModifiers(rawValue: UInt16(1) << bit)
            guard let name = modifiers.modifierNames.first else { return nil }
            return "\(name)=\(modifiers.rawValue)"
        }

        let statusSources: [String] = (UInt8.min...UInt8.max).compactMap { raw in
            StatusSource(rawValue: raw).map { "\($0)=\(raw)" }
        }

        let castStates: [WandController.CastState] = [
            .idle,
            .casting(spellIndex: 0, delayRemaining: 0),
            .recharging(remaining: 0),
        ]

        let lootDrops: [LootDrop] = [
            .gold(amount: 1),
            .flask(FlaskFill(material: .water, cells: 1)),
            .wandPart(WandPart(partType: .core, tier: 0, partId: "p")),
        ]

        // Option-set bits: every bit in `allKnown` is listed, so a new one shows
        // up here even before it has a name.
        let flagNames: [(String, WandPartFlags)] = [
            ("alwaysCast", .alwaysCast), ("manaFree", .manaFree),
            ("noSpread", .noSpread), ("chainCast", .chainCast),
        ]
        let partFlagBits: [String] = (0..<8).compactMap { bit in
            let flags = WandPartFlags(rawValue: UInt8(1) << bit)
            guard WandPartFlags.allKnown.contains(flags) else { return nil }
            let name = flagNames.first { $0.1 == flags }?.0 ?? "unnamed"
            return "\(name)=\(flags.rawValue)"
        }

        return [
            PersistedTable(
                name: "Material",
                persistedAs: "u8 rawValue",
                pinned: [
                    "empty=0", "solid=1", "sand=2", "water=3", "fire=4", "pitch=5",
                    "oil=6", "steam=7", "lava=8", "acid=9", "blood=10", "slime=11",
                    "ice=12", "gunpowder=13", "gold=14", "magicLiquid=15",
                    "sanctuaryWall=16", "crystal=17", "corpse=18", "bone=19", "ash=20",
                    "topsoil=21", "sandstone=22", "denseRock=23", "volcanicRock=24",
                    "permafrost=25", "coal=26", "wood=27", "metal=28", "glass=29",
                ],
                live: Material.allCases.map { "\($0)=\($0.rawValue)" }
            ),
            PersistedTable(
                name: "CreatureStatus",
                persistedAs: "u8 rawValue and status slot order (allCases index)",
                pinned: [
                    "burning=0", "wet=1", "frozen=2", "poisoned=3",
                    "electrified=4", "stunned=5", "berserk=6",
                ],
                live: CreatureStatus.allCases.map { "\($0)=\($0.rawValue)" }
            ),
            PersistedTable(
                name: "StatusSource",
                persistedAs: "u8 rawValue, probed over every UInt8 value",
                pinned: [
                    "materialFire=0", "materialLava=1", "materialAcid=2",
                    "materialWater=3", "materialIce=4", "projectile=5",
                    "explosion=6", "contact=7", "spell=8",
                ],
                live: statusSources
            ),
            PersistedTable(
                name: "PerkType",
                persistedAs: "u8 allCases index, bytes from the real SaveCodec.Encoder.writePerkCode",
                pinned: [
                    "fireImmunity=0", "extraLevitation=1", "maxHealth=2",
                    "fasterManaRegen=3", "explosionImmunity=4", "goldMagnet=5",
                    "craftAnywhere=6", "meleeImmunity=7", "spellEfficiency=8",
                    "quickHands=9", "levitationMaster=10", "bloodMoney=11",
                    "glassCannon=12",
                ],
                live: PerkType.allCases.map { perk in
                    "\(perk)=\(code { $0.writePerkCode(perk) })"
                }
            ),
            PersistedTable(
                name: "Creature.Kind",
                persistedAs: "String rawValue; order also feeds the session digest",
                pinned: [
                    "crawler", "basher", "scuttler", "bounder", "skitter",
                    "emberwing", "slimeskimmer", "crystalstalker",
                    "spitling", "chargeshade", "burstback", "turretmoth",
                    "healmender", "cowardmite", "suicidegrub",
                    "smallWorm", "largeWorm",
                    "broodmaw", "broodmite", "splitwing", "splitling",
                    "hexmage",
                    "summoner", "minion",
                ],
                live: Creature.Kind.allCases.map { $0.rawValue }
            ),
            PersistedTable(
                name: "Creature.State",
                persistedAs: "String rawValue; order also feeds the session digest",
                pinned: ["idle", "wander", "chase", "attack", "windingUp", "fleeing", "dead"],
                live: Creature.State.allCases.map { $0.rawValue }
            ),
            PersistedTable(
                name: "BiomeHazard.Kind",
                persistedAs: "String rawValue",
                pinned: ["fallingIce"],
                live: BiomeHazard.Kind.allCases.map { $0.rawValue }
            ),
            // Private codes in SaveCodec: playing=0, died=1.
            PersistedTable(
                name: "CaveRun.Outcome",
                persistedAs: "case set in declaration order only; codes are private to SaveCodec",
                pinned: ["playing", "died"],
                live: CaveRun.Outcome.allCases.map { "\($0)" }
            ),
            PersistedTable(
                name: "CaveRun.DamageCause",
                persistedAs: "u8 code from the real SaveCodec.Encoder.writeDamageCauseCode",
                pinned: [
                    "nil=0", "contact=1", "explosion=2", "fire=3", "lava=4",
                    "acid=5", "fallDamage=6", "fellBelowLimit=7", "fallingIce=8",
                    "creatureProjectile=9", "poison=10",
                ],
                live: ["nil=\(code { $0.writeDamageCauseCode(nil) })"]
                    + CaveRun.DamageCause.allCases.map { cause in
                        "\(cause)=\(code { $0.writeDamageCauseCode(cause) })"
                    }
            ),
            PersistedTable(
                name: "Creature.DamageSource",
                persistedAs: "u8 code from the real SaveCodec.Encoder.writeDamageSourceCode",
                pinned: ["nil=0", "material=1", "projectile=2", "explosion=3", "contact=4"],
                live: ["nil=\(code { $0.writeDamageSourceCode(nil) })"]
                    + Creature.DamageSource.allCases.map { source in
                        "\(source)=\(code { $0.writeDamageSourceCode(source) })"
                    }
            ),
            // Private codes in SaveCodec: playing=0, won=1, fell=2, exhausted=3.
            PersistedTable(
                name: "BeaconRun.Outcome",
                persistedAs: "case set in declaration order only; codes are private to SaveCodec",
                pinned: ["playing", "won", "fell", "exhausted"],
                live: BeaconRun.Outcome.allCases.map { "\($0)" }
            ),
            // Private codes in SaveCodec: none=0, fire=1, vent=2, warden=3.
            PersistedTable(
                name: "BeaconRun.DamageSource",
                persistedAs: "case set in declaration order only; codes are private to SaveCodec",
                pinned: ["fire", "vent", "warden"],
                live: BeaconRun.DamageSource.allCases.map { "\($0)" }
            ),
            PersistedTable(
                name: "RunModifiers",
                persistedAs: "u16 option-set bits, named bits only",
                pinned: ["hardcore=1", "noSanctuary=2", "pacifist=4"],
                live: modifierBits
            ),
            PersistedTable(
                name: "WandController.CastState",
                persistedAs: "exhaustive switch, compile-time; codes are inline in SaveCodec",
                pinned: ["idle=0", "casting=1", "recharging=2"],
                live: castStates.map { castStateEntry($0) }
            ),
            PersistedTable(
                name: "LootDrop",
                persistedAs: "exhaustive switch, compile-time; drop kind bytes are private to SaveCodec",
                pinned: ["gold=1", "flask=2", "wandPart=3"],
                live: lootDrops.map { lootDropEntry($0) }
            ),
            PersistedTable(
                name: "WandPartType",
                persistedAs: "u8 rawValue, in pickup entries and the wand parts block",
                pinned: ["core=0", "grip=1", "emitter=2"],
                live: WandPartType.allCases.map { "\($0)=\($0.rawValue)" }
            ),
            PersistedTable(
                name: "WandPartFlags",
                persistedAs: "u8 option-set bits, known bits only, in pickup entries and the wand parts block",
                pinned: ["alwaysCast=1", "manaFree=2", "noSpread=4", "chainCast=8"],
                live: partFlagBits
            ),
        ]
    }

    // MARK: - Tests

    func testPersistedEnumTablesMatchRecordedRulesVersion() {
        let tables = Self.persistedTables()
        XCTAssertEqual(tables.count, 17)
        XCTAssertEqual(Set(tables.map { $0.name }).count, tables.count, "table names must be unique")
        for table in tables {
            if let message = Self.violation(of: table) { XCTFail(message) }
            if let message = Self.rulesVersionViolation(enumName: table.name, current: SaveCodec.rulesVersion) {
                XCTFail(message)
            }
        }
    }

    func testGuardMessageNamesEnumAndRulesVersionBump() throws {
        let stale = PersistedTable(
            name: "PerkType",
            persistedAs: "x",
            pinned: ["a=0"],
            live: ["a=0", "b=1"]
        )
        let message = try XCTUnwrap(Self.violation(of: stale))
        XCTAssertTrue(message.contains("PerkType"), message)
        XCTAssertTrue(message.contains("bump SaveCodec.rulesVersion"), message)
        XCTAssertTrue(message.contains("SaveCodec.rulesVersion \(Self.recordedRulesVersion)"), message)
        XCTAssertTrue(message.contains("b=1"), message)

        let matching = PersistedTable(name: "PerkType", persistedAs: "x", pinned: ["a=0"], live: ["a=0"])
        XCTAssertNil(Self.violation(of: matching))

        let mismatchedVersion = Self.recordedRulesVersion + 1
        let versionMessage = try XCTUnwrap(Self.rulesVersionViolation(enumName: "PerkType", current: mismatchedVersion))
        XCTAssertTrue(versionMessage.contains("PerkType"), versionMessage)
        XCTAssertTrue(versionMessage.contains("is \(mismatchedVersion)"), versionMessage)
        XCTAssertNil(Self.rulesVersionViolation(enumName: "PerkType", current: Self.recordedRulesVersion))
    }
}
