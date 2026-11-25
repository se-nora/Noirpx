/// Shared placement ledger with per-band quotas and global caps.
struct PlacementBudget {
    /// Per-band material placement counts.
    private var materialCounts: [[Material: Int]]
    /// Per-band pool counts.
    private var poolCounts: [Int]
    /// Per-band pocket counts.
    private var pocketCounts: [Int]
    /// Per-band vein counts.
    private var veinCounts: [Int]
    /// Global material caps by band.
    private var globalQuotas: [Material: [Int]]

    private init(numBands: Int) {
        materialCounts = Array(repeating: [:], count: numBands)
        poolCounts = Array(repeating: 0, count: numBands)
        pocketCounts = Array(repeating: 0, count: numBands)
        veinCounts = Array(repeating: 0, count: numBands)
        globalQuotas = [:]
    }

    /// Initialize global quotas distributed by band height with minimum 1 per band.
    mutating func initializeGlobalQuotas(bands: [CaveBiomeBand], width: Int, height: Int, globalCaps: [Material: Int]) {
        for (material, cap) in globalCaps {
            let totalArea = bands.reduce(0) { $0 + $1.rowRange.count }
            var remaining = cap
            var quotas: [Int] = []
            for band in bands {
                let share = max(1, (cap * band.rowRange.count) / totalArea)
                quotas.append(min(share, remaining))
                remaining -= quotas.last!
            }
            // Distribute any remainder round-robin from band 0 upward.
            var idx = 0
            while remaining > 0 {
                quotas[idx] += 1
                remaining -= 1
                idx = (idx + 1) % bands.count
            }
            globalQuotas[material] = quotas
        }
    }

    /// Whether `material` still has quota in `band`.
    func hasQuota(material: Material, band: Int) -> Bool {
        guard var quotas = globalQuotas[material] else { return true }
        return quotas[band] > 0
    }

    /// Consume one quota unit for `material` in `band`.
    mutating func consumeQuota(material: Material, band: Int) {
        globalQuotas[material]?[band] -= 1
    }

    /// Record a placement of `material` in `band` (for per-band cap tracking).
    mutating func record(material: Material, band: Int) {
        materialCounts[band][material, default: 0] += 1
    }

    /// Current count of `material` placements in `band`.
    func materialCount(_ material: Material, band: Int) -> Int {
        materialCounts[band][material, default: 0]
    }

    mutating func recordPool(band: Int) { poolCounts[band] += 1 }
    func poolCount(band: Int) -> Int { poolCounts[band] }
    mutating func recordPocket(band: Int) { pocketCounts[band] += 1 }
    func pocketCount(band: Int) -> Int { pocketCounts[band] }
    mutating func recordVein(band: Int) { veinCounts[band] += 1 }
    func veinCount(band: Int) -> Int { veinCounts[band] }

    static func make(numBands: Int) -> PlacementBudget {
        PlacementBudget(numBands: numBands)
    }
}
