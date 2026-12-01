import XCTest
@testable import Noirpx
@testable import SimulationCore

/// Tests for `LoadingProgressReducer`: monotonic stage ordering, mapping,
/// audio stage placement, and dismiss behavior.
final class LoadingProgressTests: XCTestCase {

    /// SimulationProgress(.worldGen, 1, 4, "x") maps to LoadingProgress
    /// stage .worldGen / current 1 / total 4 / message "x".
    func testMapSimulationProgressToLoadingProgress() {
        var reducer = LoadingProgressReducer()
        let sim = SimulationProgress(stage: .worldGen, current: 1, total: 4, message: "x")
        let p = reducer.apply(sim)

        XCTAssertNotNil(p)
        XCTAssertEqual(p?.stage, .worldGen)
        XCTAssertEqual(p?.current, 1)
        XCTAssertEqual(p?.total, 4)
        XCTAssertEqual(p?.message, "x")
        XCTAssertEqual(reducer.current?.stage, .worldGen)
        XCTAssertEqual(reducer.stageOrder, 0)
    }

    /// worldGen then another worldGen is fine; worldGen then audioSetup
    /// then worldGen returns nil (dropped) and stageOrder not decreased.
    func testMonotonicOrderClamp() {
        var reducer = LoadingProgressReducer()

        // worldGen accepted
        XCTAssertNotNil(reducer.apply(.init(stage: .worldGen, current: 1, total: 4, message: "a")))
        XCTAssertEqual(reducer.stageOrder, 0)

        // creaturePlacement accepted after worldGen
        XCTAssertNotNil(reducer.apply(.init(stage: .creaturePlacement, current: 0, total: 2, message: "b")))
        XCTAssertEqual(reducer.stageOrder, 1)

        // audioSetup accepted after creaturePlacement
        XCTAssertNotNil(reducer.applyAudioStage(message: "Loading audio…"))
        XCTAssertEqual(reducer.stageOrder, 2)

        // worldGen after audioSetup is dropped
        let dropped = reducer.apply(.init(stage: .worldGen, current: 0, total: 4, message: "late"))
        XCTAssertNil(dropped)
        XCTAssertEqual(reducer.stageOrder, 2)
        XCTAssertEqual(reducer.current?.stage, .audioSetup)
    }

    /// error always accepted last (after any prior stage).
    func testErrorAcceptedLast() {
        var reducer = LoadingProgressReducer()
        XCTAssertNotNil(reducer.apply(.init(stage: .worldGen, current: 2, total: 4)))
        XCTAssertEqual(reducer.stageOrder, 0)

        let error = reducer.apply(.init(stage: .error, message: "boom"))
        XCTAssertNotNil(error)
        XCTAssertEqual(error?.stage, .error)
        XCTAssertEqual(error?.message, "boom")
        XCTAssertEqual(reducer.stageOrder, 3)

        // after error, nothing else accepted
        XCTAssertNil(reducer.apply(.init(stage: .worldGen, current: 0, total: 4)))
        XCTAssertNil(reducer.applyAudioStage(message: "x"))
    }

    /// dismiss() resets current to nil and stageOrder to -1.
    func testDismissResets() {
        var reducer = LoadingProgressReducer()
        XCTAssertNotNil(reducer.apply(.init(stage: .creaturePlacement, current: 2, total: 2)))
        XCTAssertEqual(reducer.stageOrder, 1)

        reducer.dismiss()
        XCTAssertNil(reducer.current)
        XCTAssertEqual(reducer.stageOrder, -1)

        // after dismiss, worldGen is accepted again
        XCTAssertNotNil(reducer.apply(.init(stage: .worldGen, current: 0, total: 4)))
        XCTAssertEqual(reducer.stageOrder, 0)
    }
}
