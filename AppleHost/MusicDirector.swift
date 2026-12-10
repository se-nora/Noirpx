import SimulationCore

/// Which exploration track a level plays.
enum MusicVariant {
    /// True for `explore_b`. A SplitMix64 finaliser, not `Hasher`, which is
    /// seeded per process: one seed and level give one answer on every launch.
    static func usesAlternate(seed: UInt64, level: Int) -> Bool {
        var z = seed &+ 0x9E3779B97F4A7C15 &* UInt64(bitPattern: Int64(level))
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return (z ^ (z >> 31)) & 1 == 1
    }
}

/// The fields of an accepted run frame that decide its music.
struct MusicBundleInput: Equatable, Sendable {
    let seed: UInt64
    let level: Int
    /// Display name of the biome.
    let biomeName: String
    let inSanctuary: Bool
    let isStreamed: Bool

    init(seed: UInt64, level: Int, biomeName: String, inSanctuary: Bool, isStreamed: Bool) {
        self.seed = seed
        self.level = level
        self.biomeName = biomeName
        self.inSanctuary = inSanctuary
        self.isStreamed = isStreamed
    }

    init(_ bundle: SnapshotBundle) {
        var inSanctuary = false
        if case .inSanctuary = bundle.sanctuaryState { inSanctuary = true }
        self.init(seed: bundle.seed, level: bundle.level, biomeName: bundle.biomeName,
                  inSanctuary: inSanctuary, isStreamed: bundle.residentChunks != nil)
    }
}

/// Chooses the music for what the host shows. Sandbox, loading, title and death
/// summary screens override the run; pause and settings keep what was playing.
struct MusicDirector {
    private enum ScreenGroup {
        case title, run, died, sandbox
    }

    private struct Arguments: Equatable {
        let screen: AppScreen
        let isLoading: Bool
        let input: MusicBundleInput?
    }

    static let biomeSlugs = [
        "Mossy Surface": "surface",
        "Collapsed Mine": "mine",
        "Coal Works": "coal",
        "Flooded Galleries": "flooded",
        "Frozen Vault": "frozen",
        "Fungal Hollow": "fungal",
        "Ember Shafts": "ember",
        "Crystal Lab": "crystallab",
    ]

    private static let titleCues = [
        single("title/main_theme", asset: "music-title-a"),
        single("title/nocturne", asset: "music-title-b"),
    ]
    private static let loadingCue = single("loading/descent_hum", asset: "music-loading")
    private static let sandboxCues = [
        single("sandbox/workshop_a", asset: "music-sandbox-a"),
        single("sandbox/workshop_b", asset: "music-sandbox-b"),
    ]
    private static let summaryCues = [
        single("run_summary/aftermath", asset: "music-summary-a"),
        single("run_summary/elegy", asset: "music-summary-b"),
    ]
    private static let hearthCue = single("sanctuary/hearth", asset: "music-hearth")

    /// Which title track this launch plays.
    private let titleIndex: Int
    private var previousCue = MusicCue.silence
    /// The slug of the biome whose ambience bed belongs under the screen `cue`
    /// was last asked about; nil for no bed.
    private(set) var bedSlug: String?
    private var lastArguments: Arguments?
    /// The screen group last entered; pause and settings belong to none.
    private var lastGroup: ScreenGroup?
    private var sandboxEntries = 0
    private var diedEntries = 0

    init(titleIndex: Int) {
        self.titleIndex = titleIndex == 1 ? 1 : 0
    }

    /// The music for `screen`. `input` is the last accepted run frame; while a
    /// run has none and is not loading, the previous cue stays.
    mutating func cue(screen: AppScreen, isLoading: Bool, input: MusicBundleInput?) -> MusicCue {
        let arguments = Arguments(screen: screen, isLoading: isLoading, input: input)
        // Called every frame: unchanged arguments build no strings.
        guard arguments != lastArguments else { return previousCue }
        lastArguments = arguments
        countEntry(into: screen)
        previousCue = choose(arguments)
        bedSlug = chooseBed(arguments)
        return previousCue
    }

    /// Counts the entries that alternate between two tracks.
    private mutating func countEntry(into screen: AppScreen) {
        let group: ScreenGroup
        switch screen {
        case .title: group = .title
        case .playing: group = .run
        case .died: group = .died
        case .sandboxList, .sandbox: group = .sandbox
        case .paused, .settings: return
        }
        guard group != lastGroup else { return }
        lastGroup = group
        if group == .sandbox { sandboxEntries += 1 }
        if group == .died { diedEntries += 1 }
    }

    private func choose(_ arguments: Arguments) -> MusicCue {
        // Before loading: a scenario's loading screen keeps the sandbox track.
        if arguments.screen.isSandbox { return Self.sandboxCues[(sandboxEntries - 1) % 2] }
        if arguments.isLoading { return Self.loadingCue }
        switch arguments.screen {
        case .title: return Self.titleCues[titleIndex]
        case .died: return Self.summaryCues[(diedEntries - 1) % 2]
        case .playing: return arguments.input.map(Self.runCue) ?? previousCue
        case .paused, .settings, .sandboxList, .sandbox: return previousCue
        }
    }

    /// A bed plays in a biome run only. Pause, settings and a run without a
    /// frame keep what was there; loading and every other screen have none.
    private func chooseBed(_ arguments: Arguments) -> String? {
        if arguments.isLoading { return nil }
        switch arguments.screen {
        case .playing:
            guard let input = arguments.input else { return bedSlug }
            if input.isStreamed || input.inSanctuary { return nil }
            return Self.biomeSlugs[input.biomeName]
        case .paused, .settings: return bedSlug
        case .title, .died, .sandboxList, .sandbox: return nil
        }
    }

    private static func runCue(_ input: MusicBundleInput) -> MusicCue {
        if input.isStreamed { return .silence }
        if input.inSanctuary { return hearthCue }
        guard let slug = biomeSlugs[input.biomeName] else {
            #if DEBUG
            print("[MusicDirector] no music for biome '\(input.biomeName)'")
            #endif
            return .silence
        }
        if MusicVariant.usesAlternate(seed: input.seed, level: input.level) {
            return single("biome/\(slug)/explore_b", asset: "music-\(slug)-base-b")
        }
        return MusicCue(key: "biome/\(slug)/explore_a",
                        baseAsset: "music-\(slug)-base", layerAsset: "music-\(slug)-layer1")
    }

    private static func single(_ key: String, asset: String) -> MusicCue {
        MusicCue(key: key, baseAsset: asset, layerAsset: nil)
    }
}
