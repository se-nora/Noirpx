import Foundation

/// Which run a slot holds; the data file's magic names the same kind (NRSV
/// for a Cave Run, NRSW for a streamed run).
public enum SaveSlotRunKind: String, Codable, Sendable, Equatable {
    case cave
    case streamed
}

public struct SaveSlotMetadata: Codable, Equatable, Sendable {
    public var slotIndex: Int
    public var seed: UInt64
    public var level: Int
    public var biomeName: String
    public var depthY: Int
    public var runGold: Int
    public var playTimeTicks: UInt64
    public var saveDate: Date
    public var formatVersion: UInt16
    public var fileSize: Int
    /// Identity of the run this slot holds, minted by the host; never part of the
    /// payload. `nil` (no sidecar key) for a run without one: an older save or a
    /// streamed run.
    public var runIdentity: UUID?
    /// Player hit points at save time, for the slot preview. `nil` writes no sidecar key.
    public var health: Int?
    /// Hit-point ceiling at save time, perk bonus included.
    public var maxHealth: Int?
    /// Active wand in a few words, e.g. "Firebolt +2".
    public var wandSummary: String?
    /// The run kind. A sidecar without the key is a Cave Run, and only
    /// `.streamed` writes the key, so Cave sidecars keep their bytes.
    public let runKind: SaveSlotRunKind
    /// The level the run enters when it leaves the sanctuary it was saved in;
    /// `nil` (no sidecar key) for a run saved anywhere else.
    public var sanctuaryNextLevel: Int?

    public init(
        slotIndex: Int,
        seed: UInt64,
        level: Int,
        biomeName: String,
        depthY: Int,
        runGold: Int,
        playTimeTicks: UInt64,
        saveDate: Date,
        formatVersion: UInt16,
        fileSize: Int,
        runIdentity: UUID? = nil,
        health: Int? = nil,
        maxHealth: Int? = nil,
        wandSummary: String? = nil,
        runKind: SaveSlotRunKind = .cave,
        sanctuaryNextLevel: Int? = nil
    ) {
        self.slotIndex = slotIndex
        self.seed = seed
        self.level = level
        self.biomeName = biomeName
        self.depthY = depthY
        self.runGold = runGold
        self.playTimeTicks = playTimeTicks
        self.saveDate = saveDate
        self.formatVersion = formatVersion
        self.fileSize = fileSize
        self.runIdentity = runIdentity
        self.health = health
        self.maxHealth = maxHealth
        self.wandSummary = wandSummary
        self.runKind = runKind
        self.sanctuaryNextLevel = sanctuaryNextLevel
    }

    private enum CodingKeys: String, CodingKey {
        case slotIndex, seed, level, biomeName, depthY, runGold, playTimeTicks, saveDate, formatVersion, fileSize
        case health, maxHealth, wandSummary, runKind, runIdentity, sanctuaryNextLevel
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        slotIndex = try container.decode(Int.self, forKey: .slotIndex)
        let seedString = try container.decode(String.self, forKey: .seed)
        guard let seedValue = UInt64(seedString) else {
            throw DecodingError.dataCorruptedError(forKey: .seed, in: container, debugDescription: "Seed value '\(seedString)' cannot be parsed as UInt64")
        }
        seed = seedValue
        level = try container.decode(Int.self, forKey: .level)
        biomeName = try container.decode(String.self, forKey: .biomeName)
        depthY = try container.decode(Int.self, forKey: .depthY)
        runGold = try container.decode(Int.self, forKey: .runGold)
        playTimeTicks = try container.decode(UInt64.self, forKey: .playTimeTicks)
        saveDate = try container.decode(Date.self, forKey: .saveDate)
        formatVersion = try container.decode(UInt16.self, forKey: .formatVersion)
        fileSize = try container.decode(Int.self, forKey: .fileSize)
        health = try container.decodeIfPresent(Int.self, forKey: .health)
        maxHealth = try container.decodeIfPresent(Int.self, forKey: .maxHealth)
        wandSummary = try container.decodeIfPresent(String.self, forKey: .wandSummary)
        runKind = try container.decodeIfPresent(SaveSlotRunKind.self, forKey: .runKind) ?? .cave
        runIdentity = try container.decodeIfPresent(UUID.self, forKey: .runIdentity)
        sanctuaryNextLevel = try container.decodeIfPresent(Int.self, forKey: .sanctuaryNextLevel)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(slotIndex, forKey: .slotIndex)
        try container.encode(String(seed), forKey: .seed)
        try container.encode(level, forKey: .level)
        try container.encode(biomeName, forKey: .biomeName)
        try container.encode(depthY, forKey: .depthY)
        try container.encode(runGold, forKey: .runGold)
        try container.encode(playTimeTicks, forKey: .playTimeTicks)
        try container.encode(saveDate, forKey: .saveDate)
        try container.encode(formatVersion, forKey: .formatVersion)
        try container.encode(fileSize, forKey: .fileSize)
        try container.encodeIfPresent(health, forKey: .health)
        try container.encodeIfPresent(maxHealth, forKey: .maxHealth)
        try container.encodeIfPresent(wandSummary, forKey: .wandSummary)
        if runKind != .cave {
            try container.encode(runKind, forKey: .runKind)
        }
        try container.encodeIfPresent(runIdentity, forKey: .runIdentity)
        try container.encodeIfPresent(sanctuaryNextLevel, forKey: .sanctuaryNextLevel)
    }
}