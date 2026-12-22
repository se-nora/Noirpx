#if os(macOS)
import XCTest
@testable import Noirpx

/// The headless control grammar and the launch modes that feed it.
final class HeadlessCommandTests: XCTestCase {
    private func key(_ name: String) throws -> HeadlessKey {
        try XCTUnwrap(HeadlessKey.named(name))
    }

    func testAcceptsEveryCommand() throws {
        let a = CGPoint(x: 10, y: 20), b = CGPoint(x: 30.5, y: 40)
        let expected: [(String, HeadlessCommand)] = [
            ("size 800 600", .size(width: 800, height: 600)),
            ("frames 3", .frames(3)),
            ("wait 250", .wait(milliseconds: 250)),
            ("until loaded", .until(.loaded, timeoutMilliseconds: HeadlessCommand.defaultUntilTimeoutMilliseconds)),
            ("until screen=paused timeout=900", .until(.screen(.paused), timeoutMilliseconds: 900)),
            ("until hurt", .until(.hurt, timeoutMilliseconds: HeadlessCommand.defaultUntilTimeoutMilliseconds)),
            ("until hurt timeout=900", .until(.hurt, timeoutMilliseconds: 900)),
            ("until sanctuary timeout=900", .until(.sanctuary, timeoutMilliseconds: 900)),
            ("until depth=4384", .until(.depth(4384), timeoutMilliseconds: HeadlessCommand.defaultUntilTimeoutMilliseconds)),
            ("until boss-windup", .until(.bossWindup, timeoutMilliseconds: HeadlessCommand.defaultUntilTimeoutMilliseconds)),
            ("until boss-windup timeout=900", .until(.bossWindup, timeoutMilliseconds: 900)),
            ("move 10 20", .move(a)),
            ("click 10 20", .click(a, .left)),
            ("click 10 20 right", .click(a, .right)),
            ("down 10 20", .down(a, .left)),
            ("up 10 20 right", .up(a, .right)),
            ("drag 10 20 30.5 40 100", .drag(from: a, to: b, milliseconds: 100, .left)),
            ("drag 10 20 30.5 40 0 right", .drag(from: a, to: b, milliseconds: 0, .right)),
            ("key escape", .key(try key("escape"), holdMilliseconds: nil)),
            ("key d hold=500", .key(try key("d"), holdMilliseconds: 500)),
            ("keydown space", .keyDown(try key("space"))),
            ("keyup space", .keyUp(try key("space"))),
            ("type a 1", .type([try key("a"), try key("space"), try key("1")])),
            ("ui", .ui),
            ("click-tag titleSeedDigit:4", .clickTag("titleSeedDigit:4")),
            ("state", .state),
            ("boss-arena 42", .bossArena(seed: 42)),
            ("boss-arena 18446744073709551615", .bossArena(seed: .max)),
            ("dig-to-exit", .digToExit),
            ("grant-gold 150", .grantGold(150)),
            ("grant-wand-parts", .grantWandParts),
            ("key return", .key(try key("return"), holdMilliseconds: nil)),
            ("key g", .key(try key("g"), holdMilliseconds: nil)),
            ("capture title-1.v2", .capture(name: "title-1.v2")),
            ("record start walk", .recordStart(name: "walk")),
            ("record stop", .recordStop),
            ("quit", .quit),
        ]
        for (line, command) in expected {
            XCTAssertEqual(try HeadlessCommand.parse(line), command, line)
        }
        for screen in AppScreen.allCases {
            XCTAssertEqual(try HeadlessCommand.parse("until screen=\(screen.rawValue) timeout=1"),
                           .until(.screen(screen), timeoutMilliseconds: 1))
        }
        for key in HeadlessKey.all {
            XCTAssertEqual(try HeadlessCommand.parse("keydown \(key.name)"), .keyDown(key))
        }
    }

    func testUntilDefaultCoversTheHostedHangLimit() {
        XCTAssertGreaterThanOrEqual(HeadlessCommand.defaultUntilTimeoutMilliseconds, Int(hostTestHangLimit * 1_000))
        XCTAssertTrue(HeadlessCommand.millisecondsRange.contains(HeadlessCommand.defaultUntilTimeoutMilliseconds))
    }

    func testDigToExitUsesSharedHangLimit() {
        XCTAssertEqual(HeadlessCommand.digToExitTimeoutMilliseconds, HeadlessCommand.defaultUntilTimeoutMilliseconds)
    }

    func testRejectsUnknownAndBadCommands() {
        let bad = [
            "", "bogus", "Quit", "quit now", "ui all", "state x", "dig-to-exit now",
            "grant-gold", "grant-gold 0", "grant-gold -5", "grant-gold 1000001", "grant-gold x", "grant-gold 1 2",
            "grant-wand-parts 1",
            "boss-arena", "boss-arena x", "boss-arena -1", "boss-arena 1 2", "boss-arena 18446744073709551616",
            "until boss-windup now", "until boss",
            "size 800", "size 1 1", "frames 0", "frames x", "wait -1",
            "until", "until screen=nowhere", "until loaded timeout=x",
            "until hurt now", "until hurt timeout=x", "until Hurt",
            "until sanctuary now", "until depth", "until depth=", "until depth=x", "until depth=-1",
            "move 1", "move -1 2", "move nan 2", "click 1 2 middle", "drag 1 2 3 4", "down right",
            "key", "key f13", "key d hold=-1", "keydown", "type", "type z",
            "click-tag", "click-tag a b",
            "capture", "capture a b", "capture ../x", "capture a/b", "capture .hidden", "capture a..b",
            "record", "record start", "record start ../x", "record pause", "record stop now",
        ]
        for line in bad {
            XCTAssertThrowsError(try HeadlessCommand.parse(line), line)
        }
    }

    func testScriptSkipsCommentsAndFailsAsAWholeWithTheLineNumber() throws {
        let commands = try HeadlessCommand.parseScript("# title\n\nstate\r\n  # indented\ncapture a\n")
        XCTAssertEqual(commands.map(\.command), [.state, .capture(name: "a")])
        XCTAssertThrowsError(try HeadlessCommand.parseScript("state\n\nbogus\n")) { error in
            XCTAssertEqual((error as? HeadlessCommand.ParseError)?.description, "line 3: unknown command: bogus")
        }
    }

    func testLaunchNeedsExactlyOneOfScriptAndServe() throws {
        let base = ["Noirpx", "--headless", "--out", "/tmp/out"]
        XCTAssertEqual(try HeadlessOptions.parse(base + ["--serve"]).mode,
                       .serve(idleTimeoutSeconds: HeadlessOptions.defaultIdleTimeoutSeconds))
        XCTAssertEqual(try HeadlessOptions.parse(base + ["--serve", "--idle-timeout", "5"]).mode,
                       .serve(idleTimeoutSeconds: 5))
        XCTAssertEqual(try HeadlessOptions.parse(base + ["--script", "/tmp/a.txt"]).mode,
                       .script(URL(fileURLWithPath: "/tmp/a.txt")))
        for extra in [[], ["--serve", "--script", "/tmp/a.txt"], ["--script", "/tmp/a.txt", "--idle-timeout", "5"],
                      ["--serve", "--idle-timeout", "0"]] {
            XCTAssertThrowsError(try HeadlessOptions.parse(base + extra), "\(extra)")
        }
    }

    func testLaunchAcceptsSoundArguments() throws {
        let base = ["Noirpx", "--headless", "--out", "/tmp/out", "--serve"]
        let plain = try HeadlessOptions.parse(base)
        for extra in ["--muted", "--sound"] {
            XCTAssertEqual(try HeadlessOptions.parse(base + [extra]), plain, extra)
        }
    }

    func testStreamedRunStartIsParsedStrictly() throws {
        let base = ["Noirpx", "--headless", "--out", "/tmp/out", "--serve"]
        XCTAssertNil(try HeadlessOptions.parse(base).streamedRun)
        XCTAssertEqual(try HeadlessOptions.parse(base + ["--streamed-run", "gallery:0"]).streamedRun,
                       "gallery:0")
        XCTAssertEqual(try HeadlessOptions.parse(base + ["--streamed-run", "gallery:7"]).streamedRun,
                       "gallery:7")
        for extra in [["--streamed-run"], ["--streamed-run", "gallery:8"], ["--streamed-run", "gallery:99"],
                      ["--streamed-run", "cave"],
                      ["--streamed-run", "spawn", "--streamed-run", "spawn"]] {
            XCTAssertThrowsError(try HeadlessOptions.parse(base + extra), "\(extra)")
        }
    }
}
#endif
