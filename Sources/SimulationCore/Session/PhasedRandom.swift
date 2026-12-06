/// The random draws of the phased material pass.
///
/// The scan schedule hands out draws from one sequential stream, so a draw
/// depends on how many cells drew before it. Workers of the phased schedule
/// visit cells in an order that depends on the worker count, so each draw is
/// instead a pure function of the tick-start random state, the tick, the cell
/// that draws and the index of the draw within that cell's turn: the direction
/// draw is index 0, the behavior's `rng()` calls are 1, 2, ... The mix follows
/// the SplitMix64 finalizer, like the explosion rolls.
enum PhasedRandom {
    static func draw(state: UInt64, tick: UInt64, x: Int, y: Int, index: UInt64) -> UInt64 {
        var value = UInt64(bitPattern: Int64(x))
        value = value &* 0x9e3779b97f4a7c15 &+ UInt64(bitPattern: Int64(y))
        value = value &* 0x9e3779b97f4a7c15 &+ tick
        value = value &* 0x9e3779b97f4a7c15 &+ state
        value = value &* 0x9e3779b97f4a7c15 &+ index
        value ^= value >> 30
        value = value &* 0xbf58476d1ce4e5b9
        value ^= value >> 27
        value = value &* 0x94d049bb133111eb
        value ^= value >> 31
        return value
    }
}
