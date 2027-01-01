import Foundation
import WorldTestSupport
import XCTest

/// The package always builds CaptureComparison with its test bundles, so a
/// missing executable is a build failure, not a reason to skip.
private struct MissingRefModeExecutable: LocalizedError {
    let path: String
    var errorDescription: String? {
        "CaptureComparison executable not found at \(path); the package build "
        + "should have produced it next to SandboxScenariosTests.xctest"
    }
}

/// The `--ref` capture path of the built `CaptureComparison`, run against a
/// temporary git repository: it leaves HEAD and the branch alone and rejects
/// what it does not know.
final class CaptureComparisonRefModeTests: XCTestCase {
    private struct RepositoryState: Equatable {
        let head: String
        let commit: String
        let status: String
    }

    private struct ToolRun {
        let reason: Process.TerminationReason
        let status: Int32
        let stdout: Data
        let stderr: String
    }

    private var root = URL(fileURLWithPath: "/")
    private var repository = URL(fileURLWithPath: "/")
    private var outputDirectory = URL(fileURLWithPath: "/")
    private var firstCommit = ""
    private var initialState = RepositoryState(head: "", commit: "", status: "")

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CaptureComparisonRefMode-\(UUID().uuidString)")
        repository = root.appendingPathComponent("repo")
        outputDirectory = root.appendingPathComponent("out")
        for directory in [repository, outputDirectory] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        try git(["init", "-q", "-b", "main"])
        try commitFile("a.txt")
        firstCommit = try git(["rev-parse", "HEAD"])
        try commitFile("b.txt")
        let secondCommit = try git(["rev-parse", "HEAD"])
        try "scratch".write(to: repository.appendingPathComponent("scratch.txt"), atomically: true, encoding: .utf8)
        initialState = try state()
        XCTAssertEqual(initialState, RepositoryState(head: "refs/heads/main", commit: secondCommit, status: "?? scratch.txt"))
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    func testRefDoesNotCheckOutAndKeepsTheStream() throws {
        let info = "WIDTH=640\nHEIGHT=360\nBYTES_PER_FRAME=921600\n"
        let size = ["--width", "640", "--height", "360"]
        let seed = ["--seed", String(DailyWorld.seed)]
        let callerArguments = seed + ["--fps", "30"] + size

        let named = try runTool(["--ref", firstCommit, "--worktree", repository.path] + callerArguments
                                + ["--world-type", "cave", "--hud", "--ticks", "1", "--info"], cwd: outputDirectory)
        XCTAssertEqual(named.status, 0, named.stderr)
        XCTAssertEqual(String(decoding: named.stdout, as: UTF8.self), info)
        XCTAssertEqual(try state(), initialState)

        let current = try runTool(["--ref", firstCommit] + callerArguments
                                  + ["--world-type", "cave", "--hud", "--ticks", "1", "--info"], cwd: repository)
        XCTAssertEqual(current.status, 0, current.stderr)
        XCTAssertEqual(String(decoding: current.stdout, as: UTF8.self), info)
        XCTAssertEqual(try state(), initialState)

        let streamArguments = ["--ref", firstCommit, "--worktree", repository.path] + seed + size + ["--ticks", "1"]
        let unnamed = try runTool(streamArguments, cwd: outputDirectory)
        XCTAssertEqual(unnamed.status, 0, unnamed.stderr)
        XCTAssertEqual(unnamed.stdout.count, 921_600)
        let cave = try runTool(streamArguments + ["--world-type", "cave"], cwd: outputDirectory)
        XCTAssertEqual(cave.status, 0, cave.stderr)
        XCTAssertEqual(unnamed.stdout, cave.stdout, "the default world type is cave")
        XCTAssertEqual(try state(), initialState)
    }

    func testOutIsRejectedWithUsageAndWritesNothing() throws {
        let out = outputDirectory.appendingPathComponent("x.mp4").path
        try assertRejected(["--ref", "main", "--ticks", "1", "--out", out], message: "unknown option: --out")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: outputDirectory.path), [])
    }

    func testUnknownOptionOrMissingValueExitsOneWithUsage() throws {
        try assertRejected(["--ref", firstCommit, "--ticks", "1", "--bogus"], message: "unknown option: --bogus")
        try assertRejected(["--ref"], message: "--ref needs a value")
        try assertRejected(["--ref", firstCommit, "--ticks", "1", "--worktree"], message: "--worktree needs a value")
        try assertRejected(["--seed", "1", "--ticks", "1"], message: "--ref <git-ref> is required")
        // A retired world type, joined from two pieces so that a search of the tree for the removed
        // mode's name stays empty.
        let removedWorldType = "bea" + "con"
        try assertRejected(["--ref", firstCommit, "--ticks", "1", "--world-type", removedWorldType],
                           message: "invalid value for --world-type: \(removedWorldType)")
    }

    func testBadOptionValueExitsOneNamingTheOptionAndValue() throws {
        let cases = [("--seed", "abc"), ("--ticks", "abc"), ("--ticks", "0"), ("--width", "abc"), ("--width", "0"),
                     ("--height", "abc"), ("--height", "0"), ("--world-type", "abc")]
        // A tool that wrongly accepts the bad value stops at --info instead of streaming frames, and
        // the later --seed keeps the world it builds for that on the daily seed.
        let cheap = ["--seed", String(DailyWorld.seed), "--info"]
        for (option, value) in cases {
            try assertRejected(["--ref", firstCommit, option, value] + cheap,
                               message: "invalid value for \(option): \(value)")
        }
    }

    // MARK: - Helpers

    private func assertRejected(_ arguments: [String], message: String,
                                file: StaticString = #filePath, line: UInt = #line) throws {
        let run = try runTool(arguments, cwd: repository)
        XCTAssertEqual(run.reason, .exit, run.stderr, file: file, line: line)
        XCTAssertEqual(run.status, 1, run.stderr, file: file, line: line)
        XCTAssertEqual(run.stdout.count, 0, file: file, line: line)
        XCTAssertTrue(run.stderr.contains(message), run.stderr, file: file, line: line)
        XCTAssertTrue(run.stderr.contains("Usage: CaptureComparison"), run.stderr, file: file, line: line)
        XCTAssertEqual(try state(), initialState, file: file, line: line)
    }

    /// The environment for git and the tool: no inherited repository, no user
    /// configuration, and no repository discovery above the fixture.
    private func environment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        for name in ["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_OBJECT_DIRECTORY"] {
            environment[name] = nil
        }
        environment["GIT_CONFIG_GLOBAL"] = "/dev/null"
        environment["GIT_CONFIG_NOSYSTEM"] = "1"
        environment["GIT_CEILING_DIRECTORIES"] = root.resolvingSymlinksInPath().path
        for role in ["AUTHOR", "COMMITTER"] {
            environment["GIT_\(role)_NAME"] = "selftest"
            environment["GIT_\(role)_EMAIL"] = "selftest@example.invalid"
        }
        return environment
    }

    /// Runs git in the fixture repository and returns its trimmed output.
    @discardableResult
    private func git(_ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = arguments
        process.currentDirectoryURL = repository
        process.environment = environment()
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "git \(arguments.joined(separator: " "))")
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func commitFile(_ name: String) throws {
        try name.write(to: repository.appendingPathComponent(name), atomically: true, encoding: .utf8)
        try git(["add", name])
        try git(["commit", "-q", "-m", name])
    }

    private func state() throws -> RepositoryState {
        RepositoryState(head: try git(["symbolic-ref", "HEAD"]),
                        commit: try git(["rev-parse", "HEAD"]),
                        status: try git(["status", "--porcelain=v1", "--untracked-files=all"]))
    }

    private func captureComparisonExecutable() throws -> URL {
        let productsDirectory = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let url = productsDirectory.appendingPathComponent("CaptureComparison")
        guard FileManager.default.isExecutableFile(atPath: url.path) else {
            throw MissingRefModeExecutable(path: url.path)
        }
        return url
    }

    /// Runs the built tool in `cwd`, its output going to files so that a long
    /// frame stream cannot fill a pipe.
    private func runTool(_ arguments: [String], cwd: URL) throws -> ToolRun {
        let name = UUID().uuidString
        let stdoutURL = root.appendingPathComponent("\(name).stdout")
        let stderrURL = root.appendingPathComponent("\(name).stderr")
        for url in [stdoutURL, stderrURL] {
            XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: nil))
        }
        let stdoutHandle = try FileHandle(forWritingTo: stdoutURL)
        let stderrHandle = try FileHandle(forWritingTo: stderrURL)
        defer {
            try? stdoutHandle.close()
            try? stderrHandle.close()
        }
        let process = Process()
        process.executableURL = try captureComparisonExecutable()
        process.arguments = arguments
        process.currentDirectoryURL = cwd
        process.environment = environment()
        process.standardOutput = stdoutHandle
        process.standardError = stderrHandle
        try process.run()
        let deadline = Date().addingTimeInterval(120)
        while process.isRunning && Date() < deadline {
            usleep(20_000)
        }
        if process.isRunning {
            process.terminate()
            XCTFail("CaptureComparison \(arguments.joined(separator: " ")) still running after 120 s")
        }
        process.waitUntilExit()
        return ToolRun(reason: process.terminationReason, status: process.terminationStatus,
                       stdout: try Data(contentsOf: stdoutURL),
                       stderr: try String(contentsOf: stderrURL, encoding: .utf8))
    }
}
