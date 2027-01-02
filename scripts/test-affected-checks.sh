#!/bin/sh
# Self-test for scripts/affected-checks.py. The selection cases run a copy of the
# script from outside the repository against throwaway git repositories that hold
# the real Package.swift and Xcode project; `swift` there replays one package
# dump taken from the real command on each run. The `reads` cases call that copy
# as a module, so that a source they did not change is scanned once, on the real
# tree and on a copy of it with one thing broken.
set -eu

repo="$(cd "$(dirname "$0")/.." && pwd -P)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

python3 -I - "$repo" "$tmp" <<'EOF'
import contextlib
import importlib.util
import io
import json
import os
import re
import shutil
import subprocess
import sys
import time

repo, tmp = sys.argv[1], os.path.realpath(sys.argv[2])
original = os.path.join(repo, "scripts", "affected-checks.py")
script = os.path.join(tmp, "outside", "affected-checks.py")
os.makedirs(os.path.dirname(script))
shutil.copy(original, script)
PROJECT = "Noirpx.xcodeproj/project.pbxproj"
SCHEME = "Noirpx.xcodeproj/xcshareddata/xcschemes/Noirpx.xcscheme"

failures = []


def expect(condition, message):
    if not condition:
        failures.append(message)


real_environment = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}


def write(root, path, text, mode="w"):
    target = os.path.join(root, path)
    os.makedirs(os.path.dirname(target), exist_ok=True)
    with open(target, mode, encoding="utf-8") as output:
        output.write(text)


def read(root, path):
    with open(os.path.join(root, path), encoding="utf-8") as source:
        return source.read()


def git(root, *arguments):
    environment = dict(real_environment, GIT_CONFIG_GLOBAL="/dev/null", GIT_CONFIG_NOSYSTEM="1")
    command = ["git", "-C", root, "-c", "user.name=test", "-c", "user.email=test@example.invalid",
               *arguments]
    done = subprocess.run(command, env=environment, capture_output=True, check=True)
    return done.stdout


# Seconds for one command: ample on a loaded host, and short of a hang.
LIMIT = 300


def bounded(name, command, env):
    try:
        return subprocess.run(command, env=env, capture_output=True, text=True, timeout=LIMIT)
    except subprocess.TimeoutExpired:
        sys.exit("FAIL: %s did not end within %d s" % (name, LIMIT))


# One real dump, replayed by a fake swift.
dumped = bounded("swift package dump-package",
                 ["swift", "package", "--package-path", repo,
                  "--scratch-path", os.path.join(tmp, "scratch"), "dump-package"], real_environment)
if dumped.returncode != 0:
    sys.exit("FAIL: swift package dump-package: %s" % dumped.stderr[-500:])
dump = os.path.join(tmp, "dump.json")
write(tmp, "dump.json", dumped.stdout)
package = json.loads(dumped.stdout)


def executable(path, text):
    write(os.path.dirname(path), os.path.basename(path), "#!/bin/sh\n" + text)
    os.chmod(path, 0o755)


swift_arguments = os.path.join(tmp, "swift-arguments")
executable(os.path.join(tmp, "bin", "swift"),
           'echo "$*" >"%s"\ncat "$FAKE_DUMP"\n' % swift_arguments)
executable(os.path.join(tmp, "bin-swift-fails", "swift"), "echo broken >&2\nexit 1\n")
executable(os.path.join(tmp, "bin-swift-hangs", "swift"), "exec sleep 30\n")
executable(os.path.join(tmp, "bin-git-fails", "git"), "echo broken >&2\nexit 1\n")


def environment(*folders, **extra):
    path = os.pathsep.join([*(os.path.join(tmp, folder) for folder in (*folders, "bin")),
                            real_environment["PATH"]])
    return dict(real_environment, PATH=path, FAKE_DUMP=dump, **extra)


# The throwaway repository.
work = os.path.join(tmp, "repo")
os.makedirs(work)
for path in ("Package.swift", PROJECT):
    write(work, path, read(repo, path))
for path in (
    SCHEME,
    "Sources/GamePresentation/Draw.swift",
    "Sources/SandboxScenarios/Scenarios/One.swift",
    "Sources/InputAdapters/Input.swift",
    "Sources/InputAdapters/Other.swift",
    "Sources/SimulationCore/Core.swift",
    "Sources/GamePersistence/Save.swift",
    "Sources/WorldTestSupport/Support.swift",
    "Sources/SimBenchmark/main.swift",
    "Sources/HUDRender/main.swift",
    "Sources/HUDRender/UICatalog.swift",
    "Sources/CaptureProjectile/main.swift",
    "Sources/CaptureComparison/main.swift",
    "Tests/SandboxScenariosTests/OneTests.swift",
    "Tests/GamePersistenceTests/OneTests.swift",
    "Tests/ScenarioFingerprints/one.txt",
    "Tests/WarningBaseline.txt",
    "AppleHost/Host.swift",
    "AppleHost/Shader.metal",
    "AppleHostTests/HostTests.swift",
    "Assets/one.bin",
    "docs/plain.md",
    "docs/interfaces/creatures.md",
    "Goals/Todo/one.md",
    "README.md",
    "scripts/affected-checks.py",
    "scripts/checks.sh",
    "scripts/headless-smoke.sh",
    "scripts/headless-states/title.script",
    "scripts/legacy-input-check.sh",
):
    write(work, path, "placeholder %s\n" % path)
git(work, "init", "-q", "-b", "main")
git(work, "add", "-A")
git(work, "commit", "-qm", "base")
base = git(work, "rev-parse", "HEAD").decode().strip()


def fresh():
    git(work, "checkout", "-q", "-f", "-B", "work", base)
    git(work, "branch", "-q", "-f", "main", base)
    git(work, "clean", "-qfdx")


def commit():
    git(work, "add", "-A")
    git(work, "commit", "-qm", "change")


def change(*paths):
    for path in paths:
        write(work, path, "changed\n", "a")


# What `list` must name, in its order.
UNITS = {
    "persistence": "GamePersistenceTests",
    "presentation": "GamePresentationTests",
    "hud": "HUDRenderTests",
    "input": "InputAdaptersTests",
    "sandbox": "SandboxScenariosTests",
    "core": "SimulationCoreTests",
}
STEPS = {
    "churn": ("snapshot churn guard",),
    "hosted": ("hosted tests macOS Release (all AppleHostTests)", "memory headroom gate"),
    "smoke": ("headless smoke",),
}
SELF_TESTS = [name + " self-test" for name in (
    "warning gate", "checks build gate", "test inventory", "showcase-videos", "run-unit-tests",
    "diagnose-goal-queue", "hosted-test-watchdog", "memory-headroom-gate", "footprint-run",
    "measure-audio-sink-cost", "bundle-music-assets", "bundle-sfx-assets", "bundle audio origin",
    "legacy-input")]
ORDER = ([("unit", name) for name in UNITS.values()]
         + [("step", name) for names in STEPS.values() for name in names]
         + [("self-test", name) for name in SELF_TESTS])


def invoke(label, command, root, env):
    return bounded("%s: %s" % (label, command), [sys.executable, script, command, root], env)


def listing(label, done):
    """{(kind, name): verb} from a `list` run, checking the format."""
    lines = done.stdout.splitlines()
    if done.returncode != 0 or len(lines) < 2 or lines[0] != "affected-checks 1":
        failures.append("%s: list failed (%d) %s%s"
                        % (label, done.returncode, done.stdout[:200], done.stderr[:200]))
        return {}
    rows = [line.split("\t") for line in lines[1:-1]]
    expect(lines[-1] == "end\t%d" % len(rows), "%s: wrong end line %r" % (label, lines[-1]))
    for row in rows:
        expect(len(row) == 4 and row[1] in ("run", "skip") and row[3]
               and not set("()") & set(row[3]), "%s: malformed line %r" % (label, row))
    expect([(row[0], row[2]) for row in rows] == ORDER, "%s: wrong items or order" % label)
    return {(row[0], row[2]): row[1] for row in rows if len(row) == 4}


def check(label, units=(), steps=(), self_tests=(), gate="affected", root=work, env=None):
    env = env or environment()
    verbs = listing(label, invoke(label, "list", root, env))
    running = {key for key, verb in verbs.items() if verb == "run"}
    wanted = {("unit", UNITS[unit]) for unit in units}
    wanted |= {("step", name) for step in steps for name in STEPS[step]}
    wanted |= {("self-test", name) for name in self_tests}
    expect(running == wanted, "%s: runs %s, missing %s"
           % (label, sorted(name for _, name in running - wanted),
              sorted(name for _, name in wanted - running)))
    answer = invoke(label, "gate", root, env)
    expect(answer.returncode == 0 and answer.stdout == gate + "\n",
           "%s: gate said %r, not %s (%s)"
           % (label, answer.stdout, gate, answer.stderr.strip()[:200]))


def everything(label, **arguments):
    check(label, UNITS, STEPS, SELF_TESTS, "full", **arguments)


def case(label, changes, units=(), steps=(), self_tests=(), gate="affected", committed=False):
    fresh()
    if callable(changes):
        changes()
    else:
        change(*changes)
    if committed:
        commit()
    check(label, units, steps, self_tests, gate)


ALL_BUT_PERSISTENCE = [unit for unit in UNITS if unit != "persistence"]
CAPTURE = ["showcase-videos self-test"]

case("GamePresentation source", ["Sources/GamePresentation/Draw.swift"],
     ALL_BUT_PERSISTENCE, STEPS, CAPTURE)
arguments = open(swift_arguments).read().split()
expect(arguments[:2] == ["package", "--package-path"] and arguments[-1] == "dump-package"
       and "--scratch-path" in arguments
       and not arguments[arguments.index("--scratch-path") + 1].startswith(work),
       "swift was called as %s" % arguments)
case("SandboxScenarios scenario", ["Sources/SandboxScenarios/Scenarios/One.swift"],
     ["sandbox", "input"], ["hosted", "smoke"], CAPTURE, committed=True)
case("InputAdapters", ["Sources/InputAdapters/Input.swift"],
     ["core", "input"], ["hosted", "smoke"])
for source in ("Sources/SimulationCore/Core.swift", "Sources/GamePersistence/Save.swift"):
    case(source, [source], UNITS, STEPS, CAPTURE, "full")
case("one test file", ["Tests/SandboxScenariosTests/OneTests.swift"], ["sandbox"])
case("one persistence test file", ["Tests/GamePersistenceTests/OneTests.swift"], ["persistence"])
case("WorldTestSupport", ["Sources/WorldTestSupport/Support.swift"],
     ALL_BUT_PERSISTENCE, ["hosted"])
case("SimBenchmark", ["Sources/SimBenchmark/main.swift"], ["core", "input"], ["churn"])
case("HUDRender main", ["Sources/HUDRender/main.swift"], ["hud", "presentation", "input"])
case("HUDRender catalog", ["Sources/HUDRender/UICatalog.swift"], ["hud", "input"])
case("CaptureProjectile", ["Sources/CaptureProjectile/main.swift"], ["input"])
case("CaptureComparison", ["Sources/CaptureComparison/main.swift"],
     ["sandbox", "input"], (), CAPTURE)
for source in ("AppleHost/Host.swift", "AppleHost/Shader.metal", "Assets/one.bin"):
    case(source, [source], (), ["hosted", "smoke"])
case("AppleHostTests", ["AppleHostTests/HostTests.swift"], (), ["hosted"])
case("plain documents", ["docs/plain.md", "README.md"])
case("a document a test reads", ["docs/interfaces/creatures.md"], ["core"])
case("scenario fingerprints", ["Tests/ScenarioFingerprints/one.txt"], ["sandbox"])
case("warning baseline", ["Tests/WarningBaseline.txt"], self_tests=["warning gate self-test"])
case("a goal file", ["Goals/Todo/one.md"], self_tests=["diagnose-goal-queue self-test"])


def project(pattern, replacement):
    text, count = re.subn(pattern, replacement, read(work, PROJECT))
    assert count, pattern
    write(work, PROJECT, text)


def bump():
    project(r"MARKETING_VERSION = [^;]+;", "MARKETING_VERSION = 99.0.0;")


case("version-only project change", bump)
case("committed version bump", bump, committed=True)
fresh()
change(PROJECT)
everything("another project change")
fresh()
change(PROJECT)
commit()
write(work, PROJECT, read(repo, PROJECT))
everything("project change committed, reverted in the worktree")
fresh()
bump()
project(r"SWIFT_VERSION = [^;]+;", "SWIFT_VERSION = 99;")
everything("version and build setting")

for path in ("tools/new.txt", "Tests/new.txt", "Package.swift", "scripts/checks.sh",
             "scripts/affected-checks.py", "scripts/new-tool.sh", SCHEME):
    fresh()
    change(path)
    everything(path)

fresh()
change("scripts/legacy-input-check.sh")
check("a self-test-only script", self_tests=SELF_TESTS)
fresh()
change("scripts/headless-states/title.script")
check("a headless route", steps=["hosted"], self_tests=SELF_TESTS)
fresh()
change("scripts/headless-smoke.sh")
check("the headless smoke script", steps=["smoke"], self_tests=SELF_TESTS)

case("untracked file", ["Sources/InputAdapters/New.swift"], ["core", "input"], ["hosted", "smoke"])
case("deleted file", lambda: os.remove(os.path.join(work, "Sources/InputAdapters/Other.swift")),
     ["core", "input"], ["hosted", "smoke"])
case("rename into docs",
     lambda: git(work, "mv", "Sources/InputAdapters/Other.swift", "docs/Other.swift"),
     ["core", "input"], ["hosted", "smoke"], committed=True)


def add_then_remove_from_worktree():
    change("Sources/InputAdapters/Input.swift")
    commit()
    write(work, "Sources/InputAdapters/Input.swift",
          "placeholder Sources/InputAdapters/Input.swift\n")


case("committed, reverted in the worktree", add_then_remove_from_worktree,
     ["core", "input"], ["hosted", "smoke"])


def main_moves_on():
    change("docs/plain.md")
    commit()
    git(work, "checkout", "-q", "main")
    change("Sources/SimulationCore/Core.swift")
    commit()
    git(work, "checkout", "-q", "work")


case("main moved on", main_moves_on)
fresh()
change("docs/plain.md")
check("inherited GIT_ settings",
      env=environment(GIT_DIR="/nonexistent", GIT_WORK_TREE="/nonexistent"))

# Doubt runs everything.
fresh()
everything("no change")
change("docs/plain.md")
everything("not the top folder", root=os.path.join(work, "docs"))
git(work, "branch", "-q", "-D", "main")
everything("no main branch")
fresh()
project(r"\n\t\t\tname = Noirpx;", "\n\t\t\tname = Other;")
commit()
git(work, "branch", "-q", "-f", "main", "HEAD")
change("docs/plain.md")
everything("no app target in the project")
fresh()
change("tools/a (b).txt")
everything("a path with parentheses")
fresh()
change("docs/plain.md")
everything("failing git", env=environment("bin-git-fails"))


def package_fails(label, env):
    answer = invoke(label, "gate", work, env)
    expect(answer.returncode == 0 and answer.stdout == "full\n",
           "%s: gate said %r" % (label, answer.stdout))
    done = invoke(label, "list", work, env)
    expect(done.returncode == 1 and not done.stdout and done.stderr,
           "%s: list exited %d with %r" % (label, done.returncode, done.stdout[:200]))


def dump_with(name, edit):
    edited = json.loads(json.dumps(package))
    edit(edited)
    path = os.path.join(tmp, name + ".json")
    with open(path, "w") as output:
        json.dump(edited, output)
    return dict(environment(), FAKE_DUMP=path)


package_fails("failing swift", environment("bin-swift-fails"))
write(tmp, "malformed.json", "{")
package_fails("malformed dump", dict(environment(), FAKE_DUMP=os.path.join(tmp, "malformed.json")))
package_fails("unknown target type",
              dump_with("type", lambda data: data["targets"][0].update(type="plugin")))
package_fails("unknown dependency form", dump_with(
    "form", lambda data: data["targets"][0]["dependencies"].append({"other": ["SimulationCore"]})))
package_fails("unknown dependency name", dump_with(
    "name", lambda data: data["targets"][0]["dependencies"].append({"byName": ["Gone", None]})))
package_fails("no test target", dump_with("tests", lambda data: data.update(
    targets=[target for target in data["targets"] if target["type"] != "test"])))


def without(name):
    def edit(data):
        data["targets"] = [target for target in data["targets"] if target["name"] != name]
        for target in data["targets"]:
            target["dependencies"] = [
                dependency for dependency in target["dependencies"]
                if all(value[0] != name for value in dependency.values())]
        for product in data["products"]:
            product["targets"] = [member for member in product["targets"] if member != name]
    return edit


for name in ("SimBenchmark", "GamePersistence", "CaptureComparison"):
    fresh()
    change("docs/plain.md")
    everything("no %s target" % name, env=dump_with(name, without(name)))

# A hanging swift: the timeout is a module constant, shortened here.
specification = importlib.util.spec_from_file_location("affected_checks", script)
module = importlib.util.module_from_spec(specification)
specification.loader.exec_module(module)
expect(module.PACKAGE_TIMEOUT == 120, "the package timeout is %s" % module.PACKAGE_TIMEOUT)
fresh()
change("docs/plain.md")
module.PACKAGE_TIMEOUT = 1
saved_path = os.environ["PATH"]
os.environ["PATH"] = environment("bin-swift-hangs")["PATH"]
for command, status, wanted in (("gate", 0, "full\n"), ("list", 1, "")):
    printed, started = io.StringIO(), time.time()
    with contextlib.redirect_stdout(printed), contextlib.redirect_stderr(io.StringIO()):
        got = module.main(["affected-checks.py", command, work])
    expect((got, printed.getvalue()) == (status, wanted) and time.time() - started < 20,
           "hanging swift: %s returned %s %r" % (command, got, printed.getvalue()))
os.environ["PATH"] = saved_path

# The classes of scripts/ paths, against this test's own copy of the names.
SELF_TEST_ONLY = """
    simcore-layout.sh edit-convention-check.sh legacy-input-check.sh check-test-inventory.py
    replay-gate.sh check-bundle-audio-origin.py generate-audio-assets.py
    bundle-music-assets.sh bundle-sfx-assets.sh diagnose-goal-queue.sh footprint-run.py
    footprint-run-fake-app.py noirpx-headless measure-audio-sink-cost.py
    measure-audio-sink-cost-fake-benchmark.py showcase-videos.sh
    test-bundle-music-assets.sh test-bundle-sfx-assets.sh test-check-bundle-audio-origin.sh
    test-check-test-inventory.sh test-checks-build-gate.sh test-diagnose-goal-queue.sh
    test-footprint-run.sh test-hosted-test-watchdog.sh test-legacy-input-check.sh
    test-measure-audio-sink-cost.sh test-memory-headroom-gate.sh test-run-unit-tests.sh
    test-showcase-videos.sh test-warning-gate.sh
""".split()
expect(len(set(SELF_TEST_ONLY)) == 30, "the list holds %d names" % len(set(SELF_TEST_ONLY)))
tracked = git(repo, "ls-files", "-z", "scripts").decode().split("\0")[:-1]
for name in SELF_TEST_ONLY:
    expect("scripts/" + name in tracked, "scripts/%s is not tracked" % name)
for path in tracked + ["scripts/new-tool.sh", "scripts/sub/replay-gate.sh"]:
    if path.startswith("scripts/headless-states/"):
        wanted = "hosted"
    elif path == "scripts/headless-smoke.sh":
        wanted = "smoke"
    elif path.startswith("scripts/") and path[len("scripts/"):] in SELF_TEST_ONLY:
        wanted = "self-tests only"
    else:
        wanted = "everything"
    got = module.script_class(path)
    expect(got == wanted, "%s is %s, expected %s" % (path, got, wanted))

# Every name the script can print is a step of checks.sh that may be left out.
checks = read(repo, "scripts/checks.sh")
NEVER_LEFT_OUT = {
    "hosted tests macOS Release build", "headless smoke app build", "test inventory",
    "declared reads", "replay-gate", "bundle audio origin", "simcore-layout", "edit-convention",
    "legacy-input", "test counts", "affected-checks self-test"}
names = [name for kind, name in ORDER if kind != "unit"]
for name in [*names, *NEVER_LEFT_OUT]:
    expect('run_step "%s" ' % name in checks, "checks.sh runs no step %s" % name)
expect(not NEVER_LEFT_OUT & set(names), "a step that always runs can be left out")

# On the real worktree the copy outside it answers like the original.
for command in ("gate", "list"):
    answers = [bounded("%s of %s" % (command, path), [sys.executable, path, command, repo],
                       environment())
               for path in (original, script)]
    first, second = [(done.returncode, done.stdout, done.stderr) for done in answers]
    expect(first == second and first[0] == 0 and first[1],
           "the copy and the original differ on %s: %r %r" % (command, first, second))


# The declared reads.
def reads(root):
    """The exit status and output of `reads` on a tree."""
    printed = io.StringIO()
    with contextlib.redirect_stdout(printed):
        status = module.main(["affected-checks.py", "reads", root])
    return status, printed.getvalue()


status, printed = reads(repo)
expect(status == 0, "reads fails on the real tree: %s" % printed)

copy = os.path.join(tmp, "copy")
files = git(repo, "ls-files", "-z", "--cached", "--others", "--exclude-standard").decode()
for path in files.split("\0")[:-1]:
    source = os.path.join(repo, path)
    if not os.path.isfile(source):
        continue
    os.makedirs(os.path.dirname(os.path.join(copy, path)), exist_ok=True)
    if path.startswith(("Tests/", "AppleHostTests/", "Sources/WorldTestSupport/", "scripts/",
                        "Noirpx.xcodeproj/")) or path == "Package.swift":
        shutil.copyfile(source, os.path.join(copy, path))
    else:
        write(copy, path, "")
git(copy, "init", "-q", "-b", "main")
status, printed = reads(copy)
expect(status == 0, "reads fails on the copy of the tree: %s" % printed)

ROWLESS = "Tests/GamePersistenceTests/Added.swift"
ROW = "Tests/SimulationCoreTests/CreatureDocumentationTests.swift"
AUDIO = "AppleHostTests/AudioDeterministicGoldenTests.swift"

# The command itself prints what is wrong and fails.
write(copy, ROWLESS, 'let page = "docs/other.md"\n')
done = invoke("a failing tree", "reads", copy, real_environment)
expect(done.returncode == 1 and "no row in READ_ROWS" in done.stdout,
       "the reads command exited %d: %s%s" % (done.returncode, done.stdout, done.stderr))


def reads_case(label, path, text, problem):
    """`text` is appended, an (old, new) pair replaced, or None removes the
    file. `problem` must be reported, or nothing when it is None."""
    target = os.path.join(copy, path)
    with open(target, "rb") as source:
        kept = source.read()
    if text is None:
        os.remove(target)
    elif isinstance(text, tuple):
        expect(text[0].encode() in kept, "%s: %s has no %s" % (label, path, text[0]))
        with open(target, "wb") as output:
            output.write(kept.replace(text[0].encode(), text[1].encode(), 1))
    else:
        write(copy, path, text, "a")
    status, printed = reads(copy)
    if problem is None:
        expect(status == 0, "%s: reads failed: %s" % (label, printed))
    else:
        expect(status == 1 and problem in printed,
               "%s: reads exited %d: %s" % (label, status, printed))
    with open(target, "wb") as output:
        output.write(kept)


write(copy, ROWLESS, "// #filePath and \"docs/x.md\" in a comment are no anchor\n"
      "func fail(file: StaticString = #filePath) { /* \"docs\" */ }\n")
status, printed = reads(copy)
expect(status == 0, "comments and StaticString defaults count: %s" % printed)
reads_case("undeclared literal", ROWLESS, 'let page = "docs/other.md"\n',
           "no row in READ_ROWS")
reads_case("literal with a leading slash", ROWLESS, 'let page = root + "/docs/x.md"\n',
           "no row in READ_ROWS")
reads_case("literal behind an interpolation", ROWLESS, 'let page = "\\(root)/docs/x.md"\n',
           "no row in READ_ROWS")
reads_case("top-level files", ROWLESS, 'let a = "README.md", b = "Package.swift"\n',
           "has 2 anchor")
reads_case("undeclared anchor in an interpolation", ROWLESS,
           'let page = "\\(FileManager.default.currentDirectoryPath)/x"\n', "no row in READ_ROWS")
reads_case("raw and multi-line literals", ROWLESS,
           'let a = #"docs/a.md"#\nlet b = """\n    Sources/b\n    """\n', "has 2 anchor")
reads_case("unterminated string", ROWLESS, 'let a = "open\n', "cannot be scanned")
reads_case("changed count", ROW, "let more = #filePath\n", "its row says 2")
reads_case("bare folder literal", ROW, ('"docs/interfaces/creatures.md"', '"docs"'),
           'reads "docs"')
reads_case("bare Sources literal", "Tests/GamePresentationTests/DisplayListTests.swift",
           ('"Sources/HUDRender/main.swift"', '"Sources"'), 'reads "Sources"')
reads_case("literal that leaves its folder", ROW,
           ('"docs/interfaces/creatures.md"', '"docs/../x"'), 'reads "docs/../x"')
reads_case("another literal in the audio test", AUDIO,
           ('"docs/audio-deterministic.md"', '"docs/other.md"'), 'reads "docs/other.md"')
reads_case("stale row", "Tests/SimulationCoreTests/BiomeRegistryTests.swift", None,
           "has a row in READ_ROWS but is gone")
reads_case("stale read", "docs/interfaces/creatures.md", None, "is declared as read but is gone")
reads_case("smoke calls a self-test-only script", "scripts/headless-smoke.sh",
           "scripts/noirpx-headless goto title\n", "names noirpx-headless")
reads_case("a test names a self-test-only script", ROWLESS,
           'let tool = "replay-gate.sh"\n', "names replay-gate.sh")
reads_case("comments and longer names are no call", "scripts/headless-smoke.sh",
           "# scripts/noirpx-headless\nsh scripts/phased-replay-gate.sh\n", None)
reads_case("a new way out of scripts", "scripts/test-footprint-run.sh",
           'root="$(git rev-parse --show-toplevel)"\n', "leaves scripts/ 1 time")

# summarize-test-logs.py: only a step named by --left-out may lack its log.
summarizer = os.path.join(repo, "scripts", "summarize-test-logs.py")
logs = os.path.join(tmp, "summary-logs")
UNIT_LOG, HOSTED_LOG = "unit-tests.log", "hosted-tests-macOS-Release-all.log"
passed = {UNIT_LOG: "xctest: 2 passed in 1 processes\nswift-testing: 3 tests passed\n",
          HOSTED_LOG: "Executed 4 tests, with 0 failures (0 unexpected)\n"}
failed = {UNIT_LOG: "xctest: 1 failed in 1 processes\n",
          HOSTED_LOG: "Executed 4 tests, with 1 failure (0 unexpected)\n"}


def summary_case(label, present, left_out, status, *lines):
    shutil.rmtree(logs, ignore_errors=True)
    os.makedirs(logs)
    for name, text in present.items():
        write(logs, name, text)
    options = [word for step in left_out for word in ("--left-out", step)]
    done = bounded("summary, %s" % label, [sys.executable, summarizer, logs, *options],
                   real_environment)
    expect(done.returncode == status and all(line in done.stdout for line in lines),
           "summary, %s: status %d, %s %s" % (label, done.returncode, done.stdout, done.stderr))


summary_case("both logs", passed, [], 0, "executed: 5 unit tests", "4 hosted tests")
summary_case("no unit log", {HOSTED_LOG: passed[HOSTED_LOG]}, [], 1,
             "summary: unit-test log has no xctest summary line")
summary_case("no hosted log", {UNIT_LOG: passed[UNIT_LOG]}, [], 1,
             "summary: hosted-test log has no 'Executed N tests' line")
summary_case("unit left out", {UNIT_LOG: failed[UNIT_LOG], HOSTED_LOG: passed[HOSTED_LOG]},
             ["unit"], 0, "executed: 0 unit tests", "4 hosted tests", "left out: unit tests")
summary_case("hosted left out", {UNIT_LOG: passed[UNIT_LOG], HOSTED_LOG: failed[HOSTED_LOG]},
             ["hosted"], 0, "executed: 5 unit tests", "0 hosted tests", "left out: hosted tests")
summary_case("both left out", {}, ["unit", "hosted"], 0,
             "left out: unit tests", "left out: hosted tests")
summary_case("unit left out, no hosted log", {}, ["unit"], 1,
             "summary: hosted-test log has no 'Executed N tests' line")
summary_case("hosted left out, no unit log", {}, ["hosted"], 1,
             "summary: unit-test log has no xctest summary line")
summary_case("hosted left out, unit failed", failed, ["hosted"], 1, "summary: unit tests: ")
summary_case("unit left out, hosted failed", failed, ["unit"], 1, "summary: hosted tests: 1")
summary_case("unknown step", passed, ["smoke"], 2)
for arguments in ([], [logs, "--left-out"], [logs, "--skip", "unit"]):
    done = bounded("summary arguments %s" % arguments, [sys.executable, summarizer, *arguments],
                   real_environment)
    expect(done.returncode == 2 and "usage:" in done.stderr,
           "summary arguments %s: status %d, %s" % (arguments, done.returncode, done.stderr))

if failures:
    for failure in failures[:30]:
        print("FAIL: %s" % failure[:600], file=sys.stderr)
    sys.exit("FAIL: %d affected-checks self-test failure(s)" % len(failures))
print("affected-checks self-test passed")
EOF
