#if os(macOS)
import GamePersistence
import XCTest
@testable import Noirpx

/// Drives every route in `scripts/headless-states/` on the windowless host, so
/// the menu paths agents follow to reach a game state cannot silently rot.
@MainActor
final class HeadlessStateRouteTests: XCTestCase {
    private struct Route {
        let name: String
        let screen: AppScreen
        let streamedRun: String?
        let lines: [String]
    }

    private func routes() throws -> [Route] {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("scripts/headless-states")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        return try files.sorted { $0.path < $1.path }.map { file in
            let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map(String.init)
            func header(_ key: String) -> String? {
                lines.first { $0.hasPrefix("# \(key): ") }.map { String($0.dropFirst(key.count + 4)) }
            }
            XCTAssertNotNil(header("shows"), "\(file.lastPathComponent) does not say what it shows")
            let screen = try XCTUnwrap(header("screen").flatMap(AppScreen.init(rawValue:)), file.lastPathComponent)
            return Route(name: file.deletingPathExtension().lastPathComponent, screen: screen,
                         streamedRun: header("args").map { String($0.dropFirst("--streamed-run ".count)) },
                         lines: lines.filter { !HeadlessCommand.isIgnorable($0) })
        }
    }

    func testEveryAppScreenHasARoute() throws {
        XCTAssertEqual(Set(try routes().map(\.screen)), Set(AppScreen.allCases))
    }

    func testEveryRouteReachesItsScreen() async throws {
        let previousSaveDirectory = ProcessInfo.processInfo.environment[SaveStore.directoryEnvironmentKey]
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("headless-routes-\(UUID().uuidString)", isDirectory: true)
        SaveStore.setSharedForTesting(SaveStore(directory: root.appendingPathComponent("test-saves")))
        defer {
            if let previousSaveDirectory {
                setenv(SaveStore.directoryEnvironmentKey, previousSaveDirectory, 1)
            } else {
                unsetenv(SaveStore.directoryEnvironmentKey)
            }
            SaveStore.setSharedForTesting(nil)
            try? FileManager.default.removeItem(at: root)
        }
        for route in try routes() {
            let directory = root.appendingPathComponent(route.name, isDirectory: true)
            var options = HeadlessOptions(outputDirectory: directory, mode: .serve(idleTimeoutSeconds: 60))
            // `click x y` counts capture pixels, so such a route needs the scale `goto` runs at.
            options.scale = route.lines.contains { $0.hasPrefix("click ") } ? HeadlessOptions.defaultScale : 1
            options.streamedRun = route.streamedRun
            let trace = try HeadlessSession.claimTrace(in: directory)
            let host = try HeadlessHost(options: options)
            defer { host.shutdown() }
            let session = HeadlessSession(host: host, trace: trace)
            await host.step(frames: HeadlessHost.titleSettleFrames)
            for line in route.lines {
                let reply = await session.execute(line)
                XCTAssertTrue(reply.ok, "\(route.name): \(line): \(reply.json)")
                if !reply.ok { break }
            }
            XCTAssertEqual(host.model.appScreen, route.screen, route.name)
            let state = await session.execute("state").fields
            let inRun = [AppScreen.playing, .paused, .died].contains(route.screen)
            XCTAssertEqual(state["position"] is [String: Any], inRun, "\(route.name): position")
            let streamed = route.streamedRun != nil || route.lines.contains("click-tag titleStreamedRun")
            XCTAssertEqual(state["world"] as? String, inRun ? (streamed ? "streamed" : "cave") : nil, route.name)
            if route.name == "seed-entry" {
                let tags = session.clickableElements().map(\.tag)
                XCTAssertTrue(tags.contains(.titleSeedRandom))
                XCTAssertFalse(tags.contains(.titleDailyRun), "title buttons stay clickable under the seed keypad")
            }
            if route.name == "sanctuary" {
                // Its screen is `playing`, as for a run that never got there.
                XCTAssertTrue(session.clickableElements().map(\.tag).contains(.exitSanctuary))
            }
        }
    }
}
#endif
