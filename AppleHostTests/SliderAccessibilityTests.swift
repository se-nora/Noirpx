#if os(macOS)
import XCTest
import AppKit
import GamePresentation
@testable import Noirpx

/// The macOS VoiceOver sliders: three `NSAccessibilityElement` children of the
/// Metal view that step the volumes through the HUD action tags.
@MainActor
final class SliderAccessibilityTests: XCTestCase {
    private static let labels = ["Master volume", "Sound effects volume", "Music volume"]

    private func makeModel() -> GameModel {
        GameModel(settingsStorage: InMemorySettingsStorage(),
                  audioEngine: AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                                           engineStartMode: .disabled))
    }

    /// The Master, SFX and Music slider tags as a press at `percent` sends them.
    private func sliderTags(percent: Int) -> [DisplayActionTag] {
        [.adjustMasterVolume(trackX: 0, trackY: 0, trackW: 100, trackH: 8, thumbSize: 10, progress: percent),
         .adjustSfxVolume(trackX: 0, trackY: 0, trackW: 100, trackH: 8, thumbSize: 10, progress: percent),
         .adjustMusicVolume(trackX: 0, trackY: 0, trackW: 100, trackH: 8, thumbSize: 10, progress: percent)]
    }

    private func volumes(of model: GameModel) -> [Float] {
        [model.masterVolume, model.sfxVolume, model.musicVolume]
    }

    /// A model on the Settings screen with the three volumes at `percents`.
    private func settingsModel(percents: [Int] = [50, 50, 50]) -> GameModel {
        let model = makeModel()
        model.handleActionTag(.titleSettings)
        for (slider, percent) in percents.enumerated() {
            model.handleActionTag(sliderTags(percent: percent)[slider])
        }
        return model
    }

    /// Every hit region of the Settings screen, sliders and other controls.
    private func settingsRegions(of model: GameModel) throws -> [HitRegion] {
        let state = try XCTUnwrap(model.displayState)
        return HUDLayout.settingsScreen(width: 480, height: 270, state: state).items.compactMap { item in
            if case .hitRegion(let rect, let tag) = item { return HitRegion(rect: rect, tag: tag) }
            return nil
        }
    }

    private func makeView(model: GameModel) -> InputMetalView {
        let view = InputMetalView(frame: NSRect(x: 0, y: 0, width: 480, height: 270))
        view.accessibilityModel = model
        return view
    }

    private func refresh(_ view: InputMetalView, model: GameModel) throws {
        let regions = try settingsRegions(of: model)
        view.refreshSliderAccessibility(regions: regions, state: { model.displayState })
    }

    private func sliders(of view: InputMetalView) throws -> [SliderAccessibilityElement] {
        try XCTUnwrap(view.accessibilityChildren() as? [SliderAccessibilityElement])
    }

    private func value(of element: SliderAccessibilityElement) -> Int? {
        (element.accessibilityValue() as? NSNumber)?.intValue
    }

    func testSettingsScreenExposesThreeLabelledSliderChildren() throws {
        let model = settingsModel()
        let view = makeView(model: model)
        try refresh(view, model: model)

        let elements = try sliders(of: view)
        XCTAssertEqual(elements.count, 3)
        XCTAssertEqual(elements.map { $0.accessibilityRole() }, [NSAccessibility.Role](repeating: .slider, count: 3))
        XCTAssertEqual(elements.map { $0.accessibilityLabel() }, Self.labels)
        XCTAssertEqual(elements.map { $0.accessibilityHelp() },
                       ["Adjusts master volume", "Adjusts sound effects volume", "Adjusts music volume"])
        XCTAssertTrue(elements.allSatisfy { $0.accessibilityParent() as AnyObject? === view })
        XCTAssertTrue(view.isAccessibilityElement())
        XCTAssertEqual(view.accessibilityRole(), .group)
    }

    func testSliderValueIsProgressWithPercentDescription() throws {
        let model = settingsModel(percents: [25, 53, 75])
        let view = makeView(model: model)
        try refresh(view, model: model)

        let elements = try sliders(of: view)
        XCTAssertEqual(elements.map { value(of: $0) }, [25, 53, 75])
        XCTAssertEqual(elements.map { $0.accessibilityMinValue() as? NSNumber }, [0, 0, 0])
        XCTAssertEqual(elements.map { $0.accessibilityMaxValue() as? NSNumber }, [100, 100, 100])
        XCTAssertEqual(elements.map { $0.accessibilityValueDescription() }, ["25%", "53%", "75%"])
    }

    func testIncrementThenDecrementMovesOnlyThatSlider() throws {
        for slider in 0..<3 {
            let model = settingsModel()
            let view = makeView(model: model)
            // The handler is read when the step is taken, not when the
            // elements are built.
            view.onActionTag = { _ in XCTFail("a stale handler was called") }
            try refresh(view, model: model)
            view.onActionTag = model.handleActionTag
            let element = try sliders(of: view)[slider]

            XCTAssertTrue(element.accessibilityPerformIncrement())
            var expected: [Float] = [0.5, 0.5, 0.5]
            expected[slider] = 0.6
            for (actual, want) in zip(volumes(of: model), expected) {
                XCTAssertEqual(actual, want, accuracy: 0.001, Self.labels[slider])
            }
            XCTAssertEqual(value(of: element), 60)
            XCTAssertEqual(element.accessibilityValueDescription(), "60%")

            try refresh(view, model: model)
            XCTAssertTrue(try sliders(of: view)[slider] === element, "a changed value keeps the element")
            XCTAssertEqual(value(of: element), 60)

            XCTAssertTrue(element.accessibilityPerformDecrement())
            for (actual, want) in zip(volumes(of: model), [0.5, 0.5, 0.5] as [Float]) {
                XCTAssertEqual(actual, want, accuracy: 0.001, Self.labels[slider])
            }
            XCTAssertEqual(value(of: element), 50)
            XCTAssertEqual(element.accessibilityValueDescription(), "50%")
        }
    }

    func testStepsClampAtTheEnds() throws {
        let model = settingsModel(percents: [95, 5, 50])
        let view = makeView(model: model)
        view.onActionTag = model.handleActionTag
        try refresh(view, model: model)
        let elements = try sliders(of: view)

        XCTAssertTrue(elements[0].accessibilityPerformIncrement())
        XCTAssertEqual(model.masterVolume, 1.0, accuracy: 0.001)
        XCTAssertEqual(elements[0].accessibilityValueDescription(), "100%")

        XCTAssertTrue(elements[1].accessibilityPerformDecrement())
        XCTAssertEqual(model.sfxVolume, 0.0, accuracy: 0.001)
        XCTAssertEqual(elements[1].accessibilityValueDescription(), "0%")
    }

    func testStepWithoutHandlerFailsClosed() throws {
        let model = settingsModel()
        let view = makeView(model: model)
        view.onActionTag = nil
        try refresh(view, model: model)
        let element = try sliders(of: view)[0]

        XCTAssertFalse(element.accessibilityPerformIncrement())
        XCTAssertFalse(element.accessibilityPerformDecrement())
        XCTAssertEqual(volumes(of: model), [0.5, 0.5, 0.5])
        XCTAssertEqual(value(of: element), 50)
        XCTAssertEqual(element.accessibilityValueDescription(), "50%")
    }

    func testFrameWithoutSlidersIsNotEvaluated() throws {
        let model = settingsModel()
        let view = makeView(model: model)
        let regions = try settingsRegions(of: model)
        let others = regions.filter { !$0.tag.isSliderDrag }
        XCTAssertFalse(others.isEmpty)

        var evaluations = 0
        view.refreshSliderAccessibility(regions: others, state: { evaluations += 1; return model.displayState })
        XCTAssertEqual(evaluations, 0)
        XCTAssertTrue(try sliders(of: view).isEmpty)
        XCTAssertFalse(view.isAccessibilityElement())

        view.refreshSliderAccessibility(regions: regions, state: { evaluations += 1; return model.displayState })
        XCTAssertEqual(evaluations, 1)
        XCTAssertEqual(try sliders(of: view).count, 3)

        view.refreshSliderAccessibility(regions: others, state: { evaluations += 1; return model.displayState })
        XCTAssertEqual(evaluations, 1)
        XCTAssertTrue(try sliders(of: view).isEmpty)
    }

    func testParentFrameMapsViewPointsIntoViewSpace() {
        let bounds = NSRect(x: 10, y: 20, width: 480, height: 270)
        let rect = DisplayRect(x: 40, y: 50, width: 100, height: 8)

        let flipped = SliderAccessibilityOverlay.parentFrame(for: rect, bounds: bounds, isFlipped: true)
        XCTAssertEqual(flipped, NSRect(x: 50, y: 70, width: 100, height: 8))

        let unflipped = SliderAccessibilityOverlay.parentFrame(for: rect, bounds: bounds, isFlipped: false)
        XCTAssertEqual(unflipped, NSRect(x: 50, y: 232, width: 100, height: 8))
    }

    func testElementFrameIsTheParentFrameOfItsRegion() throws {
        let model = settingsModel()
        let view = makeView(model: model)
        try refresh(view, model: model)
        let regions = try settingsRegions(of: model).filter { $0.tag.isSliderDrag }.sorted { $0.rect.y < $1.rect.y }

        let elements = try sliders(of: view)
        XCTAssertEqual(elements.count, regions.count)
        for (element, region) in zip(elements, regions) {
            XCTAssertEqual(element.accessibilityFrameInParentSpace(),
                           SliderAccessibilityOverlay.parentFrame(for: region.rect, bounds: view.bounds, isFlipped: view.isFlipped))
        }
    }
}
#endif
