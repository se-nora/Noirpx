/// What a `DetachedPiece` meets in a cell. `unavailable` is outside the level or
/// in a chunk that is not simulated.
enum DetachedPieceCell {
    case open, blocked, unavailable
}
