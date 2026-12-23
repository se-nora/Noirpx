/// A splash that passed the checks of its own turn. Whether its liquid holds is
/// known only after the whole material pass.
struct SplashCandidate: Equatable {
    let contact: ContactCandidate
    let liquidCell: CellPosition
}
