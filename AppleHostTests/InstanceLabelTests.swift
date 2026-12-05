import XCTest
@testable import Noirpx

final class InstanceLabelTests: XCTestCase {
    private func resolve(_ arguments: [String] = [],
                         environment: [String: String] = [:],
                         branch: String? = nil,
                         warnings: inout [String]) -> String? {
        InstanceLabel.resolve(arguments: arguments, environment: environment,
                              stampedBranch: branch, warn: { warnings.append($0) })
    }

    private func resolve(_ arguments: [String] = [],
                         environment: [String: String] = [:],
                         branch: String? = nil) -> String? {
        var warnings: [String] = []
        return resolve(arguments, environment: environment, branch: branch, warnings: &warnings)
    }

    func testGoalBranchShowsGoalNameWithoutAgentPrefix() {
        XCTAssertEqual(resolve(branch: "agent/fix-rendering"), "fix-rendering")
    }

    func testNonGoalBranchShownAsIs() {
        XCTAssertEqual(resolve(branch: "main"), "main")
        XCTAssertEqual(resolve(branch: "fix/save-v4-digest"), "fix/save-v4-digest")
    }

    func testNoLabelWithoutAnySource() {
        XCTAssertNil(resolve())
        XCTAssertNil(resolve(branch: "  "))
    }

    func testArgumentBeatsEnvironmentAndBranch() {
        XCTAssertEqual(resolve(["--instance-label", "probe A"],
                               environment: ["NOIRPX_INSTANCE_LABEL": "env"],
                               branch: "agent/x"), "probe A")
        XCTAssertEqual(resolve(["--instance-label=probe-B"], branch: "agent/x"), "probe-B")
    }

    func testEnvironmentBeatsBranch() {
        XCTAssertEqual(resolve(environment: ["NOIRPX_INSTANCE_LABEL": "env"],
                               branch: "agent/x"), "env")
    }

    func testLastArgumentWins() {
        XCTAssertEqual(resolve(["--instance-label", "a", "--instance-label=b"]), "b")
    }

    func testExplicitlyEmptyArgumentSuppressesBranchLabel() {
        XCTAssertNil(resolve(["--instance-label="], branch: "agent/x"))
    }

    func testDanglingArgumentWarnsAndFallsBackToBranch() {
        var warnings: [String] = []
        XCTAssertEqual(resolve(["--instance-label"], branch: "agent/x", warnings: &warnings), "x")
        XCTAssertEqual(warnings.count, 1)
    }

    func testDoesNotTreatXcodeDebuggerArgumentsAsLabel() {
        XCTAssertEqual(resolve(["-NSDocumentRevisionsDebugMode", "YES"], branch: "main"), "main")
    }

    func testWindowTitle() {
        XCTAssertEqual(InstanceLabel.windowTitle(appName: "Noirapixel", label: "fix-rendering",
                                                 isDebugBuild: false),
                       "Noirapixel — fix-rendering")
        XCTAssertEqual(InstanceLabel.windowTitle(appName: "Noirapixel", label: nil, isDebugBuild: false),
                       "Noirapixel")
    }

    func testDebugBuildTitleHasDebugPrefix() {
        XCTAssertEqual(InstanceLabel.windowTitle(appName: "Noirapixel", label: "main", isDebugBuild: true),
                       "[Debug] Noirapixel — main")
        XCTAssertEqual(InstanceLabel.windowTitle(appName: "Noirapixel", label: nil, isDebugBuild: true),
                       "[Debug] Noirapixel")
    }

    func testIsDebugBuildMatchesCompilationCondition() {
        #if DEBUG
        XCTAssertTrue(InstanceLabel.isDebugBuild)
        #else
        XCTAssertFalse(InstanceLabel.isDebugBuild)
        #endif
    }
}
