#if os(macOS)
import Foundation

/// A key the game's key monitor handles (US-layout virtual key codes). Keys
/// the game ignores have no name here, so driving one is an error instead of
/// a silent no-op (or a system beep).
struct HeadlessKey: Equatable {
    let name: String
    let keyCode: UInt16
    let characters: String

    static let all: [HeadlessKey] = {
        let printable: [(String, UInt16)] = [
            ("a", 0), ("d", 2), ("w", 13), ("r", 15), ("n", 45), ("c", 8), ("v", 9), ("b", 11),
            ("t", 17), ("f", 3), ("q", 12), ("m", 46),
            ("e", 14), ("g", 5), ("h", 4), ("j", 38), ("k", 40), ("l", 37), ("u", 32), ("p", 35),
            ("y", 16), ("i", 34), ("o", 31),
            ("1", 18), ("2", 19), ("3", 20), ("4", 21), ("5", 23), ("6", 22), ("7", 26), ("8", 28),
            ("9", 25), ("0", 29),
            ("[", 33), ("]", 30), ("-", 27), ("=", 24), ("^", 50),
        ]
        return printable.map { HeadlessKey(name: $0.0, keyCode: $0.1, characters: $0.0) } + [
            HeadlessKey(name: "escape", keyCode: 53, characters: "\u{1B}"),
            HeadlessKey(name: "tab", keyCode: 48, characters: "\t"),
            HeadlessKey(name: "space", keyCode: 49, characters: " "),
            HeadlessKey(name: "return", keyCode: 36, characters: "\r"),
            HeadlessKey(name: "left", keyCode: 123, characters: "\u{F702}"),
            HeadlessKey(name: "right", keyCode: 124, characters: "\u{F703}"),
            HeadlessKey(name: "up", keyCode: 126, characters: "\u{F700}"),
        ]
    }()

    static func named(_ name: String) -> HeadlessKey? {
        all.first { $0.name == name }
    }

    /// The key that types `character`, if the game handles one.
    static func typing(_ character: Character) -> HeadlessKey? {
        all.first { $0.characters == String(character) }
    }
}

/// What `until` waits for.
enum HeadlessCondition: Equatable {
    case screen(AppScreen)
    /// A run is being played and its first frame has replaced the loading screen.
    case loaded
    /// A run is on screen and its character has lost health.
    case hurt
    /// A run is on screen with its character in a sanctuary of the streamed
    /// world.
    case sanctuary
    /// A run is on screen with its character at this HUD depth or deeper.
    case depth(Int)
    /// A run is on screen with its boss winding up an attack.
    case bossWindup
}

/// One line of the headless control grammar, shared by `--script` and
/// `--serve`. Coordinates are capture pixels, origin top-left.
enum HeadlessCommand: Equatable {
    case size(width: Int, height: Int)
    case frames(Int)
    case wait(milliseconds: Int)
    case until(HeadlessCondition, timeoutMilliseconds: Int)
    case move(CGPoint)
    case click(CGPoint, HeadlessHost.MouseButton)
    case down(CGPoint, HeadlessHost.MouseButton)
    case up(CGPoint, HeadlessHost.MouseButton)
    case drag(from: CGPoint, to: CGPoint, milliseconds: Int, HeadlessHost.MouseButton)
    case key(HeadlessKey, holdMilliseconds: Int?)
    case keyDown(HeadlessKey)
    case keyUp(HeadlessKey)
    case type([HeadlessKey])
    case ui
    case clickTag(String)
    case state
    /// Starts a run on the boss level with the character in the arena.
    case bossArena(seed: UInt64)
    /// Clears a shaft under the character down past the cave's exit band.
    case digToExit
    /// Adds gold to the run in the sanctuary.
    case grantGold(Int)
    /// Carries the headless wand parts in the sanctuary.
    case grantWandParts
    case capture(name: String)
    case recordStart(name: String)
    case recordStop
    case quit

    /// Hang guard for an `until` without `timeout=`. Generous because delivery
    /// gates run hosted tests at background priority under heavy load; a wait
    /// returns as soon as its condition holds, so this only bounds a real hang.
    /// Matches `hostTestHangLimit` (AppleHostTests/HostTestWaits.swift).
    static let defaultUntilTimeoutMilliseconds = 600_000
    /// `dig-to-exit` uses the shared hang limit (`defaultUntilTimeoutMilliseconds`).
    static let digToExitTimeoutMilliseconds = defaultUntilTimeoutMilliseconds
    static let millisecondsRange = 0...3_600_000
    static let framesRange = 1...216_000
    static let grantGoldRange = 1...1_000_000
    static let depthRange = 0...1_000_000

    struct ParseError: Error, Equatable, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    /// A script line that holds no command: blank, or starting with `#`.
    static func isIgnorable(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.hasPrefix("#")
    }

    /// Parses a whole script; the first bad line fails the whole script.
    /// Returns each command with its source line.
    static func parseScript(_ text: String) throws -> [(line: String, command: HeadlessCommand)] {
        var commands: [(line: String, command: HeadlessCommand)] = []
        // `isNewline` also splits CRLF, which is one `Character`.
        for (index, raw) in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
            let line = String(raw)
            guard !isIgnorable(line) else { continue }
            do {
                commands.append((line, try parse(line)))
            } catch let error as ParseError {
                throw ParseError("line \(index + 1): \(error.description)")
            }
        }
        return commands
    }

    static func parse(_ line: String) throws -> HeadlessCommand {
        let leading = line.drop { $0 == " " || $0 == "\t" }
        let verb = String(leading.prefix { $0 != " " && $0 != "\t" })
        // `type` takes everything after one separator verbatim (space is a key).
        if verb == "type" {
            let text = leading.dropFirst(verb.count).dropFirst()
            guard !text.isEmpty else { throw ParseError("usage: type TEXT") }
            return .type(try text.map { character in
                guard let key = HeadlessKey.typing(character) else {
                    throw ParseError("type: the game handles no key for \"\(character)\"")
                }
                return key
            })
        }
        var words = leading.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard !words.isEmpty else { throw ParseError("empty command") }
        words.removeFirst()

        func expect(_ count: Int, _ usage: String) throws {
            guard words.count == count else { throw ParseError("usage: \(usage)") }
        }
        func integer(_ text: String, _ range: ClosedRange<Int>, _ what: String) throws -> Int {
            guard let value = Int(text), range.contains(value) else {
                throw ParseError("\(what) must be an integer in \(range): \(text)")
            }
            return value
        }
        func coordinate(_ text: String) throws -> Double {
            guard let value = Double(text), value.isFinite, value >= 0, value < 100_000 else {
                throw ParseError("bad coordinate: \(text)")
            }
            return value
        }
        func point(_ x: Int) throws -> CGPoint {
            CGPoint(x: try coordinate(words[x]), y: try coordinate(words[x + 1]))
        }
        /// Removes a trailing `right` and returns the button.
        func button() -> HeadlessHost.MouseButton {
            guard words.last == "right" else { return .left }
            words.removeLast()
            return .right
        }
        func key(_ name: String) throws -> HeadlessKey {
            guard let key = HeadlessKey.named(name) else {
                throw ParseError("unknown key: \(name) (known: \(HeadlessKey.all.map(\.name).joined(separator: " ")))")
            }
            return key
        }
        func stem(_ name: String) throws -> String {
            let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
            guard !name.isEmpty, name.count <= 100, !name.hasPrefix("."), !name.contains(".."),
                  name.unicodeScalars.allSatisfy(allowed.contains) else {
                throw ParseError("NAME must be a plain file stem (letters, digits, . _ -): \(name)")
            }
            return name
        }

        switch verb {
        case "size":
            try expect(2, "size WIDTH HEIGHT")
            return .size(width: try integer(words[0], HeadlessOptions.sizeRange, "width"),
                         height: try integer(words[1], HeadlessOptions.sizeRange, "height"))
        case "frames":
            try expect(1, "frames N")
            return .frames(try integer(words[0], framesRange, "N"))
        case "wait":
            try expect(1, "wait MS")
            return .wait(milliseconds: try integer(words[0], millisecondsRange, "MS"))
        case "until":
            var timeout = defaultUntilTimeoutMilliseconds
            if words.count == 2, words[1].hasPrefix("timeout=") {
                timeout = try integer(String(words[1].dropFirst("timeout=".count)), millisecondsRange, "timeout")
                words.removeLast()
            }
            try expect(1, "until screen=<name>|loaded|hurt|sanctuary|boss-windup|depth=N [timeout=MS]")
            if words[0] == "loaded" { return .until(.loaded, timeoutMilliseconds: timeout) }
            if words[0] == "hurt" { return .until(.hurt, timeoutMilliseconds: timeout) }
            if words[0] == "sanctuary" { return .until(.sanctuary, timeoutMilliseconds: timeout) }
            if words[0] == "boss-windup" { return .until(.bossWindup, timeoutMilliseconds: timeout) }
            if words[0].hasPrefix("depth=") {
                let depth = try integer(String(words[0].dropFirst("depth=".count)), depthRange, "depth")
                return .until(.depth(depth), timeoutMilliseconds: timeout)
            }
            guard words[0].hasPrefix("screen="),
                  let screen = AppScreen(rawValue: String(words[0].dropFirst("screen=".count))) else {
                let names = AppScreen.allCases.map(\.rawValue).joined(separator: "|")
                throw ParseError("until needs loaded, hurt, sanctuary, boss-windup, depth=N or screen=\(names): \(words[0])")
            }
            return .until(.screen(screen), timeoutMilliseconds: timeout)
        case "move":
            try expect(2, "move X Y")
            return .move(try point(0))
        case "click", "down", "up":
            let pressed = button()
            try expect(2, "\(verb) X Y [right]")
            let target = try point(0)
            switch verb {
            case "click": return .click(target, pressed)
            case "down": return .down(target, pressed)
            default: return .up(target, pressed)
            }
        case "drag":
            let pressed = button()
            try expect(5, "drag X1 Y1 X2 Y2 MS [right]")
            return .drag(from: try point(0), to: try point(2),
                         milliseconds: try integer(words[4], millisecondsRange, "MS"), pressed)
        case "key":
            var hold: Int?
            if words.count == 2, words[1].hasPrefix("hold=") {
                hold = try integer(String(words[1].dropFirst("hold=".count)), millisecondsRange, "hold")
                words.removeLast()
            }
            try expect(1, "key NAME [hold=MS]")
            return .key(try key(words[0]), holdMilliseconds: hold)
        case "keydown":
            try expect(1, "keydown NAME")
            return .keyDown(try key(words[0]))
        case "keyup":
            try expect(1, "keyup NAME")
            return .keyUp(try key(words[0]))
        case "ui":
            try expect(0, "ui")
            return .ui
        case "click-tag":
            try expect(1, "click-tag TAG")
            return .clickTag(words[0])
        case "state":
            try expect(0, "state")
            return .state
        case "boss-arena":
            try expect(1, "boss-arena SEED")
            guard let seed = UInt64(words[0]) else {
                throw ParseError("SEED must be a whole number of 0 or more: \(words[0])")
            }
            return .bossArena(seed: seed)
        case "dig-to-exit":
            try expect(0, "dig-to-exit")
            return .digToExit
        case "grant-gold":
            try expect(1, "grant-gold N")
            return .grantGold(try integer(words[0], grantGoldRange, "N"))
        case "grant-wand-parts":
            try expect(0, "grant-wand-parts")
            return .grantWandParts
        case "capture":
            try expect(1, "capture NAME")
            return .capture(name: try stem(words[0]))
        case "record":
            if words == ["stop"] { return .recordStop }
            try expect(2, "record start NAME | record stop")
            guard words[0] == "start" else { throw ParseError("usage: record start NAME | record stop") }
            return .recordStart(name: try stem(words[1]))
        case "quit":
            try expect(0, "quit")
            return .quit
        default:
            throw ParseError("unknown command: \(verb)")
        }
    }
}
#endif
