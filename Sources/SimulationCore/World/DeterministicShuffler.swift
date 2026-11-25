/// Deterministic shuffler using the same hash function.
struct DeterministicShuffler: RandomNumberGenerator {
    var seed: UInt64
    var counter: UInt64 = 0

    mutating func next() -> UInt64 {
        var z = seed &+ counter &* 0x9e3779b97f4a7c15
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        counter &+= 1
        return z ^ (z >> 31)
    }
}

extension Array {
    mutating func shuffle(using rng: inout DeterministicShuffler) {
        var n = count
        while n > 1 {
            let i = Int(rng.next() % UInt64(n))
            n -= 1
            swapAt(i, n)
        }
    }
}