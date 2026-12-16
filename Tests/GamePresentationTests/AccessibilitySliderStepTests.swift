import XCTest
@testable import GamePresentation
import SimulationCore

/// The shared VoiceOver slider logic: the step, the element-spec traits, the
/// reconcile decision, and the element set both platform overlays run.
final class AccessibilitySliderStepTests: XCTestCase {

    private func makeState(volume: Float = 0.5) -> DisplayListState {
        DisplayListState(
            version: "0.44.0", worldKind: .cave, seed: 42, worldWidth: 256, worldHeight: 128,
            position: CellPosition(x: 40, y: 60), tick: 100, outcome: .playing,
            health: 2, maxHealth: 3, energy: 2, maxEnergy: 3, selectedMaterial: .sand,
            wand: Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil]),
            manaPool: ManaPool(startingMana: 80), showCraftingGrid: false, craftingAllowed: false,
            craftingGrid: CraftingGrid(), pauseOpen: false, settingsOpen: true, settingsTab: .audio,
            masterVolume: volume, sfxVolume: volume, musicVolume: volume, isMuted: false)
    }

    private func settingsRegions(volume: Float) -> [HitRegion] {
        let state = makeState(volume: volume)
        return HUDLayout.settingsScreen(width: 480, height: 270, state: state).items.compactMap { item in
            guard case .hitRegion(let rect, let tag) = item else { return nil }
            return HitRegion(rect: rect, tag: tag)
        }
    }

    private func settingsSpecs(volume: Float) -> [AccessibilityElementSpec] {
        HUDAccessibility.elementSpecs(for: settingsRegions(volume: volume), state: makeState(volume: volume))
    }

    private func sliderSpecs(volume: Float) -> [AccessibilityElementSpec] {
        settingsSpecs(volume: volume).filter { spec in
            if case .adjustable = spec.traits { return true }
            return false
        }
    }

    /// Which of the three slider cases a tag is.
    private func kind(_ tag: DisplayActionTag) -> String? {
        switch tag {
        case .adjustMasterVolume: return "master"
        case .adjustSfxVolume: return "sfx"
        case .adjustMusicVolume: return "music"
        default: return nil
        }
    }

    private func sliderTag(of spec: AccessibilityElementSpec) -> DisplayActionTag? {
        if case .adjustable(let tag) = spec.traits { return tag }
        return nil
    }

    private func button(_ label: String, value: String? = nil, hint: String? = nil, x: Int = 10) -> AccessibilityElementSpec {
        AccessibilityElementSpec(rect: DisplayRect(x: x, y: 10, width: 50, height: 20), label: label,
                                 hint: hint, traits: .button, value: value)
    }

    private func slider(trackW: Int = 200, progress: Int) -> AccessibilityElementSpec {
        let tag = DisplayActionTag.adjustMasterVolume(trackX: 100, trackY: 50, trackW: trackW, trackH: 8, thumbSize: 12, progress: progress)
        return AccessibilityElementSpec(rect: DisplayRect(x: 100, y: 40, width: trackW, height: 28),
                                        label: "Master volume", hint: "Adjusts master volume",
                                        traits: .adjustable(tag), value: HUDAccessibility.sliderValue(progress: progress))
    }

    // MARK: - Step

    func testThreeSlidersAppearAsAdjustableInSettings() {
        let sliders = sliderSpecs(volume: 0.5)
        XCTAssertEqual(sliders.compactMap { sliderTag(of: $0).flatMap(kind) }, ["master", "sfx", "music"])
    }

    func testIncrementFrom95ClampsTo100ForEachSlider() {
        for spec in sliderSpecs(volume: 0.95) {
            let result = spec.adjusted(.increment)
            XCTAssertEqual(result?.spec.value, "100%")
            XCTAssertEqual(result?.tag.sliderProgress, 100)
            XCTAssertEqual(result?.tag, result?.spec.traits.adjustableTag)
        }
    }

    func testDecrementFrom5ClampsTo0ForEachSlider() {
        for spec in sliderSpecs(volume: 0.05) {
            let result = spec.adjusted(.decrement)
            XCTAssertEqual(result?.spec.value, "0%")
            XCTAssertEqual(result?.tag.sliderProgress, 0)
        }
    }

    func test50StepsTo60And40ForEachSlider() {
        for spec in sliderSpecs(volume: 0.5) {
            XCTAssertEqual(spec.adjusted(.increment)?.spec.value, "60%")
            XCTAssertEqual(spec.adjusted(.increment)?.tag.sliderProgress, 60)
            XCTAssertEqual(spec.adjusted(.decrement)?.spec.value, "40%")
            XCTAssertEqual(spec.adjusted(.decrement)?.tag.sliderProgress, 40)
        }
    }

    func testAtTheBoundsTheStepStillReturnsTheSameSlider() {
        for spec in sliderSpecs(volume: 1.0) {
            let result = spec.adjusted(.increment)
            XCTAssertEqual(result?.spec, spec)
            XCTAssertEqual(result?.tag, sliderTag(of: spec))
        }
        for spec in sliderSpecs(volume: 0.0) {
            XCTAssertEqual(spec.adjusted(.decrement)?.spec, spec)
        }
    }

    func testAStepKeepsTheSliderCaseGeometryRectLabelAndHint() {
        for spec in sliderSpecs(volume: 0.5) {
            guard let original = sliderTag(of: spec), let result = spec.adjusted(.increment) else {
                return XCTFail("a slider spec is adjustable")
            }
            XCTAssertEqual(kind(result.tag), kind(original))
            XCTAssertEqual(result.tag, original.sliderTag(progress: 60))
            XCTAssertEqual(result.tag.sliderTag(progress: 0), original.sliderTag(progress: 0), "same geometry")
            XCTAssertEqual(result.spec.rect, spec.rect)
            XCTAssertEqual(result.spec.label, spec.label)
            XCTAssertEqual(result.spec.hint, spec.hint)
        }
    }

    func testStepsOnOneSliderNeverProduceAnotherKind() {
        for spec in sliderSpecs(volume: 0.5) {
            guard let original = sliderTag(of: spec) else { return XCTFail("a slider spec is adjustable") }
            var current = spec
            for adjustment in [AccessibilityAdjustment.increment, .increment, .decrement, .decrement, .decrement] {
                guard let result = current.adjusted(adjustment) else { return XCTFail("a slider adjusts") }
                XCTAssertEqual(kind(result.tag), kind(original))
                current = result.spec
            }
        }
    }

    func testTenIncrementsFromZeroReachAHundredAndStay() {
        for spec in sliderSpecs(volume: 0.0) {
            var current = spec
            var steps = 0
            while current.value != "100%" {
                guard let next = current.adjusted(.increment) else { return XCTFail("a slider adjusts") }
                current = next.spec
                steps += 1
            }
            XCTAssertEqual(steps, 10)
            XCTAssertEqual(current.adjusted(.increment)?.spec.value, "100%")
        }
    }

    func testButtonsAndStaticTextDoNotAdjust() {
        let staticText = AccessibilityElementSpec(rect: DisplayRect(x: 0, y: 0, width: 10, height: 10),
                                                  label: "Title", hint: nil, traits: .staticText, value: nil)
        XCTAssertNil(button("Restart").adjusted(.increment))
        XCTAssertNil(button("Restart").adjusted(.decrement))
        XCTAssertNil(staticText.adjusted(.increment))
        XCTAssertNil(staticText.adjusted(.decrement))
    }

    func testAnAdjustableTraitOnANonSliderTagDoesNotAdjust() {
        let notASlider = AccessibilityElementSpec(rect: DisplayRect(x: 0, y: 0, width: 10, height: 10),
                                                  label: "Mute", hint: nil, traits: .adjustable(.settingsToggleMute), value: nil)
        XCTAssertNil(notASlider.adjusted(.increment))
    }

    func testSliderTagProgressRejectsNonSlidersAndClamps() {
        XCTAssertNil(DisplayActionTag.settingsToggleMute.sliderProgress)
        XCTAssertNil(DisplayActionTag.settingsToggleMute.sliderTag(progress: 50))
        XCTAssertNil(DisplayActionTag.restart.sliderProgress)
        let tag = DisplayActionTag.adjustSfxVolume(trackX: 100, trackY: 200, trackW: 300, trackH: 8, thumbSize: 24, progress: 40)
        XCTAssertEqual(tag.sliderProgress, 40)
        XCTAssertEqual(tag.sliderTag(progress: -5)?.sliderProgress, 0)
        XCTAssertEqual(tag.sliderTag(progress: 130)?.sliderProgress, 100)
        XCTAssertEqual(tag.sliderTag(progress: 40), tag)
    }

    // MARK: - Element specs

    func testElementSpecsMarkOnlySlidersAdjustable() {
        let regions = settingsRegions(volume: 0.5)
        let state = makeState()
        let specs = HUDAccessibility.elementSpecs(for: regions, state: state)
        // The panel and the dismiss scrim (the canvas-wide Close region) get no element.
        let scrim = DisplayRect(x: 0, y: 0, width: 480, height: 270)
        let visible = regions.filter { $0.tag != .hudPanel && !($0.tag == .settingsClose && $0.rect == scrim) }
        XCTAssertEqual(specs.count, visible.count)
        var sliders = 0
        for spec in specs {
            if case .adjustable(let tag) = spec.traits {
                sliders += 1
                XCTAssertTrue(tag.isSliderDrag)
                XCTAssertEqual(spec.value, HUDAccessibility.sliderValue(progress: tag.sliderProgress ?? -1))
                XCTAssertEqual(spec.value, "50%")
            } else {
                XCTAssertEqual(spec.traits, .button)
            }
        }
        XCTAssertEqual(sliders, 3)
    }

    // MARK: - Reconcile

    func testReconcileRebuildsWithoutOldSpecs() {
        XCTAssertEqual(HUDAccessibility.reconcile(old: nil, new: []), .rebuild)
        XCTAssertEqual(HUDAccessibility.reconcile(old: nil, new: [button("A")]), .rebuild)
    }

    func testReconcileEqualSpecsAreUnchanged() {
        let specs = [button("A"), slider(progress: 50)]
        XCTAssertEqual(HUDAccessibility.reconcile(old: specs, new: specs), .unchanged)
        XCTAssertEqual(HUDAccessibility.reconcile(old: [], new: []), .unchanged)
    }

    func testReconcileUpdatesInPlaceForValueOnlyChanges() {
        XCTAssertEqual(HUDAccessibility.reconcile(old: [button("A"), slider(progress: 50)],
                                                  new: [button("A"), slider(progress: 60)]), .updateInPlace)
        XCTAssertEqual(HUDAccessibility.reconcile(old: [button("Reduced motion", value: "Off")],
                                                  new: [button("Reduced motion", value: "On")]), .updateInPlace)
        XCTAssertEqual(HUDAccessibility.reconcile(old: [button("A", hint: "Old")],
                                                  new: [button("A", hint: "New")]), .updateInPlace)
    }

    func testReconcileRebuildsWhenTheElementStructureChanges() {
        XCTAssertEqual(HUDAccessibility.reconcile(old: [button("A")], new: [button("B")]), .rebuild, "label")
        XCTAssertEqual(HUDAccessibility.reconcile(old: [button("A")], new: [button("A", x: 11)]), .rebuild, "rect")
        XCTAssertEqual(HUDAccessibility.reconcile(old: [button("A")], new: [button("A"), button("B")]), .rebuild, "count")

        let asSlider = slider(progress: 50)
        let asButton = AccessibilityElementSpec(rect: asSlider.rect, label: asSlider.label, hint: asSlider.hint,
                                                traits: .button, value: asSlider.value)
        XCTAssertEqual(HUDAccessibility.reconcile(old: [asButton], new: [asSlider]), .rebuild, "button vs adjustable")
        XCTAssertEqual(HUDAccessibility.reconcile(old: [asSlider], new: [asButton]), .rebuild, "adjustable vs button")

        let narrowSlider = slider(trackW: 180, progress: 50)
        let sameFrameNarrower = AccessibilityElementSpec(rect: asSlider.rect, label: asSlider.label, hint: asSlider.hint,
                                                         traits: narrowSlider.traits, value: narrowSlider.value)
        XCTAssertEqual(HUDAccessibility.reconcile(old: [asSlider], new: [sameFrameNarrower]), .rebuild, "trackW")
    }

    // MARK: - Element set

    private final class FakeElement {
        var spec: AccessibilityElementSpec
        init(_ spec: AccessibilityElementSpec) { self.spec = spec }
    }

    func testElementSetBuildsOnFirstUpdate() {
        var set = AccessibilityElementSet<FakeElement>()
        var made = 0
        let specs = [button("A"), button("B", x: 80), slider(progress: 50)]
        let result = set.update(specs: specs, make: { made += 1; return FakeElement($0) }, apply: { $0.spec = $1 })
        XCTAssertEqual(result, .rebuild)
        XCTAssertEqual(made, 3)
        XCTAssertEqual(set.elements.map(\.spec), specs)
    }

    func testElementSetUpdatesInPlaceKeepingIdentitiesAndFullSpec() {
        var set = AccessibilityElementSet<FakeElement>()
        set.update(specs: [button("Mute", value: "Off", hint: "Old"), slider(progress: 50)],
                   make: FakeElement.init, apply: { $0.spec = $1 })
        let before = set.elements
        var made = 0
        let next = [button("Mute", value: "On", hint: "New"), slider(progress: 60)]
        let result = set.update(specs: next, make: { made += 1; return FakeElement($0) }, apply: { $0.spec = $1 })
        XCTAssertEqual(result, .updateInPlace)
        XCTAssertEqual(made, 0)
        XCTAssertEqual(set.elements.count, before.count)
        for (element, original) in zip(set.elements, before) {
            XCTAssertTrue(element === original)
        }
        XCTAssertEqual(set.elements.map(\.spec), next, "hint and value reach the element")
    }

    func testElementSetUnchangedCallsNothing() {
        var set = AccessibilityElementSet<FakeElement>()
        let specs = [button("A"), slider(progress: 50)]
        set.update(specs: specs, make: FakeElement.init, apply: { $0.spec = $1 })
        var made = 0
        var applied = 0
        let result = set.update(specs: specs, make: { made += 1; return FakeElement($0) }, apply: { _, _ in applied += 1 })
        XCTAssertEqual(result, .unchanged)
        XCTAssertEqual(made, 0)
        XCTAssertEqual(applied, 0)
    }

    func testElementSetRebuildsOnStructureChangeAndAfterInvalidate() {
        var set = AccessibilityElementSet<FakeElement>()
        let specs = [button("A")]
        set.update(specs: specs, make: FakeElement.init, apply: { $0.spec = $1 })
        let first = set.elements[0]

        XCTAssertEqual(set.update(specs: [button("B")], make: FakeElement.init, apply: { $0.spec = $1 }), .rebuild)
        XCTAssertFalse(set.elements[0] === first)

        let second = set.elements[0]
        set.invalidate()
        var made = 0
        let result = set.update(specs: [button("B")], make: { made += 1; return FakeElement($0) }, apply: { $0.spec = $1 })
        XCTAssertEqual(result, .rebuild)
        XCTAssertEqual(made, 1)
        XCTAssertFalse(set.elements[0] === second)
    }
}

private extension AccessibilityTraits {
    /// The slider tag of an adjustable trait; nil for the others.
    var adjustableTag: DisplayActionTag? {
        if case .adjustable(let tag) = self { return tag }
        return nil
    }
}
