/// A 16x16-cell area that groups material-contact audio events.
/// The arithmetic shift floors negative coordinates (-1 and -16 lie in bucket -1).
struct ContactBucket: Hashable {
    let x: Int
    let y: Int

    init(containing position: CellPosition) {
        x = position.x >> 4
        y = position.y >> 4
    }
}
