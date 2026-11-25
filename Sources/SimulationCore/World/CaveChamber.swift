/// A placed chamber with its interior bounds and biome band index.
public struct CaveChamber: Equatable, Sendable {
    let interior: Rect   // empty interior (excludes 1-cell wall ring)
    let bandIndex: Int   // index into biomeConfig.bands (bottom-to-top)

    var wallRect: Rect {
        Rect(minX: interior.minX - 1, maxX: interior.maxX + 1,
             minY: interior.minY - 1, maxY: interior.maxY + 1)
    }

    var width: Int { interior.width }
    var height: Int { interior.height }
    var area: Int { interior.area }
}
