import GamePresentation

/// One captured view of a player's surroundings after lighting: the cells, and
/// the witch and the creatures apart from them, because they are four sub-pixels
/// to a cell and join the picture only after the upscale.
struct LitScene {
    /// One lit RGBA pixel per cell, row 0 on top. Holds her hazard marks, not her.
    var cells: [UInt8]
    let lightMap: [UInt8]
    /// Resolved against everything in front of her in the raster. Whatever is
    /// drawn over `cells` later and hides her must hide her here too.
    var witch: WitchLayer
    /// The creatures, resolved the same way, drawn over the witch.
    var figures: CreatureFigureLayer

    private let columns: Int
    private let rows: Int
    private let ambient: Float

    /// Lights `raster`, which was made with a character, by `lightMap` over `ambient`.
    init(raster: CellRaster, lightMap: [UInt8], viewport: FixtureViewport, ambient: Float) {
        guard let witch = raster.witch else { preconditionFailure("a captured raster has a character") }
        cells = raster.pixels
        self.lightMap = lightMap
        self.witch = witch
        figures = raster.figures
        columns = viewport.columns
        rows = viewport.rows
        self.ambient = ambient
        FixturePixels.applyLightMap(to: &cells, lightMap: lightMap, width: columns, height: rows, ambient: ambient)
    }

    /// The scene at output size, with the figures drawn once, before caption and HUD.
    func image(width: Int, height: Int) -> [UInt8] {
        var pixels = upscaleNearest(cells, fromWidth: columns, fromHeight: rows, toWidth: width, toHeight: height)
        witch.composite(onto: &pixels, width: width, height: height, lightMap: lightMap, ambient: ambient)
        figures.composite(onto: &pixels, width: width, height: height, lightMap: lightMap, ambient: ambient)
        return pixels
    }
}
