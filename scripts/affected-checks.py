#!/usr/bin/env python3
"""Which checks can a branch's changes reach? For the merge gate and checks.sh.

usage: affected-checks.py gate <worktree>   print `affected` or `full`
       affected-checks.py list <worktree>   each unit test target, long step and
                                            self-test as run or skip, in TSV
       affected-checks.py reads <root>      check the declared-read table

Any doubt runs everything: a path no rule knows, a failing git or package
command, an unreadable Xcode project. `gate` says `affected` only when a unit
test target or a long step can be left out. Targets and their dependencies come
from the package itself, the app's libraries from the Xcode project. The merge
script runs a copy of this file, so it imports nothing from the repository.

READ_ROWS declares the repository files that test sources read, and `reads`
fails on an undeclared one. It cannot see paths built without an anchor, paths
from environment variables, reads inside library code or spawned tools, and
git-ignored files. It looks for a top-level name only at the start of a string
literal and after each interpolation, behind spaces and slashes there. So it
also misses a name after "./" or "../", in the middle of a path or on a later
line of a multi-line literal, and one put together from parts.
"""

import functools
import json
import os
import posixpath
import re
import subprocess
import sys
import tempfile

PACKAGE_TIMEOUT = 120
PROJECT = "Noirpx.xcodeproj/project.pbxproj"
# A change to one of these reaches every unit target and step.
CORE_TARGETS = ("SimulationCore", "GamePersistence")
APP_TARGET = "Noirpx"
HOST_TEST_TARGET = "AppleHostTests"
CHURN_TARGET = "SimBenchmark"
CAPTURE_TARGET = "CaptureComparison"

# Step names as checks.sh passes them to run_step.
CHURN_STEP = "snapshot churn guard"
HOSTED_STEPS = ("hosted tests macOS Release (all AppleHostTests)", "memory headroom gate")
SMOKE_STEP = "headless smoke"
STEPS = (CHURN_STEP, *HOSTED_STEPS, SMOKE_STEP)
SELF_TESTS = (
    "warning gate self-test",
    "checks build gate self-test",
    "test inventory self-test",
    "showcase-videos self-test",
    "run-unit-tests self-test",
    "diagnose-goal-queue self-test",
    "hosted-test-watchdog self-test",
    "memory-headroom-gate self-test",
    "footprint-run self-test",
    "measure-audio-sink-cost self-test",
    "bundle-music-assets self-test",
    "bundle-sfx-assets self-test",
    "bundle audio origin self-test",
    "legacy-input self-test",
)
# What a self-test reads outside scripts/ (any change there selects them all).
SELF_TEST_PATHS = {
    "warning gate self-test": ("Tests/WarningBaseline.txt",),
    "diagnose-goal-queue self-test": ("Goals/",),
}
SELF_TEST_TARGETS = {"showcase-videos self-test": CAPTURE_TARGET}

# Scripts whose change reaches the self-tests and nothing else that can be left
# out: no unit target or long step runs or reads them. Every other path under
# scripts/ reaches everything, apart from the hosted and smoke ones.
SELF_TEST_ONLY_SCRIPTS = frozenset("scripts/" + name for name in """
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
""".split())

# The test sources that read repository files: the file, its number of anchors
# (`#filePath`, `#file`, `currentDirectoryPath`, literals that start with the
# name of a top-level folder or file), and what it reads. A folder ends in "/".
# A row that reads nothing tracked says why; `messages` are literals that only
# appear in text.
def row(file, anchors, reads=(), why="", messages=()):
    return {"file": file, "anchors": anchors, "reads": reads, "why": why, "messages": messages}


READ_ROWS = (
    row("Tests/GamePresentationTests/DisplayListTests.swift", 17,
        ("Sources/GamePresentation/", "Sources/HUDRender/main.swift")),
    row("Tests/SimulationCoreTests/CreatureDocumentationTests.swift", 2,
        ("docs/interfaces/creatures.md",)),
    row("Tests/SimulationCoreTests/InitialThermalStateTests.swift", 2,
        ("Sources/SimulationCore/Session/Simulation.swift",)),
    row("Tests/SimulationCoreTests/WitchMotionAllocationTests.swift", 2,
        ("Sources/SimulationCore/Entities/",)),
    row("Tests/SimulationCoreTests/CreatureMotionAllocationTests.swift", 2,
        ("Sources/SimulationCore/Entities/",)),
    row("Tests/SimulationCoreTests/WitchSizeSaveFixtureTests.swift", 1,
        ("Tests/SimulationCoreTests/Fixtures/",)),
    row("Tests/SimulationCoreTests/BiomeRegistryTests.swift", 1,
        why="links the .build/release output of SimulationCore"),
    row("Tests/InputAdaptersTests/PlatformBoundaryTests.swift", 2, ("Sources/",)),
    row("Tests/SandboxScenariosTests/SandboxValidationTests.swift", 3,
        ("Sources/SandboxScenarios/",)),
    row("Tests/SandboxScenariosTests/ScenarioFingerprintTests.swift", 1,
        ("Tests/ScenarioFingerprints/",)),
    row("Tests/SandboxScenariosTests/CaptureComparisonRefModeTests.swift", 0,
        why="runs the built CaptureComparison, a package dependency"),
    row("Tests/SandboxScenariosTests/ScenarioCaptureTests.swift", 0,
        why="runs the built CaptureComparison, a package dependency"),
    row("AppleHostTests/HeadlessStateRouteTests.swift", 2, ("scripts/headless-states/",)),
    row("AppleHostTests/MusicAssetTests.swift", 2, ("Assets/audio/music/",)),
    row("AppleHostTests/SaveFolderIsolationTests.swift", 1,
        why="compares .build/test-saves with the scheme's NOIRPX_SAVE_DIR"),
    row("AppleHostTests/AudioDeterministicGoldenTests.swift", 4,
        why="names files in a failure message",
        messages=(
            "AppleHostTests/AudioDeterministicGoldenTests.swift with the actual hash; see ",
            "docs/audio-deterministic.md. If no audio asset, catalog or mixer change is involved, ",
            "AppleHostTests/AudioDeterministicGoldenTests.swift",
            "docs/audio-deterministic.md",
        )),
)

# How often each self-test steps out of scripts/ to the repository root.
ROOT_ESCAPES = {
    "scripts/test-warning-gate.sh": 1,
    "scripts/test-diagnose-goal-queue.sh": 1,
    "scripts/test-showcase-videos.sh": 1,
}
# The commands behind the items that can be left out, beside the test sources
# and the Xcode schemes: none may call a script of SELF_TEST_ONLY_SCRIPTS.
CALLERS = (
    "scripts/headless-smoke.sh",
    "scripts/run-unit-tests.py",
    "scripts/build-limit.py",
    "scripts/hosted-test-watchdog.py",
    "scripts/memory-headroom-gate.py",
    "Package.swift",
    PROJECT,
)
TEST_SOURCES = ("Tests/", "AppleHostTests/", "Sources/WorldTestSupport/")


class Failure(Exception):
    """Something needed for a selection could not be read or understood."""


def run(arguments):
    """The output of a command, without the caller's GIT_* settings."""
    environment = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
    done = subprocess.run(arguments, env=environment, capture_output=True, timeout=PACKAGE_TIMEOUT)
    if done.returncode != 0:
        lines = done.stderr.decode("utf-8", "replace").strip().splitlines()
        raise Failure("%s failed with exit %d: %s"
                      % (arguments[0], done.returncode, lines[-1] if lines else "no message"))
    return done.stdout


def git(root, *arguments):
    return run(["git", "-C", root, *arguments])


def names(output):
    return [name.decode("utf-8", "surrogateescape") for name in output.split(b"\0") if name]


def read(root, path):
    with open(os.path.join(root, path), encoding="utf-8") as source:
        return source.read()


def covered(path, reads):
    return any(path.startswith(entry) if entry.endswith("/") else path == entry for entry in reads)


# The package and the Xcode project.

def load_package(root):
    """The folder and dependency closure of every target, the targets of every
    product, and the test targets."""
    with tempfile.TemporaryDirectory(prefix="affected-checks.") as scratch:
        # A private scratch path: a build that holds .build would be waited on.
        output = run(["swift", "package", "--package-path", root, "--scratch-path", scratch,
                      "dump-package"])
    package = json.loads(output)
    targets = {target["name"]: target for target in package["targets"]}
    if len(targets) != len(package["targets"]):
        raise Failure("two package targets share a name")
    products = {product["name"]: tuple(product["targets"]) for product in package["products"]}
    for product, members in products.items():
        if not set(members) <= set(targets):
            raise Failure("product %s names an unknown target" % product)
    folders, direct = {}, {}
    for name, target in targets.items():
        kind = target["type"]
        if kind not in ("regular", "executable", "test"):
            raise Failure("target %s has the unknown type %s" % (name, kind))
        default = ("Tests/" if kind == "test" else "Sources/") + name
        folder = posixpath.normpath(target.get("path") or default)
        if folder == "." or folder.startswith(("/", "..")):
            raise Failure("target %s has the unusable path %s" % (name, folder))
        folders[name] = folder + "/"
        direct[name] = []
        for dependency in target["dependencies"]:
            (form, value), = dependency.items()
            if form in ("byName", "target") and value[0] in targets:
                direct[name].append(value[0])
            elif form == "product" and value[0] in products:
                direct[name].extend(products[value[0]])
            else:
                raise Failure("target %s has an unknown dependency %s %s" % (name, form, value[0]))
    closures = {}
    for name in targets:
        seen, waiting = set(), [name]
        while waiting:
            member = waiting.pop()
            if member not in seen:
                seen.add(member)
                waiting.extend(direct[member])
        closures[name] = frozenset(seen)
    tests = sorted(name for name, target in targets.items() if target["type"] == "test")
    if not tests:
        raise Failure("the package has no test target")
    return {"folders": folders, "closures": closures, "products": products, "tests": tests}


def project_objects(text, section):
    """{id: body} of one section of the Xcode project."""
    found = re.search(r"/\* Begin %s section \*/\n(.*?)/\* End %s section \*/" % (section, section),
                      text, re.S)
    if not found:
        raise Failure("the Xcode project has no %s section" % section)
    return dict(re.findall(r"^\t\t(\w+)(?: /\*[^\n]*?\*/)? = \{\n(.*?)^\t\t\};", found[1],
                           re.M | re.S))


def field(body, key):
    found = re.search(r'^\t\t\t%s = "?([^";\n]+)"?;' % key, body, re.M)
    return found[1] if found else None


def link_sets(root, package):
    """The package targets in the app, and those in the app or its hosted tests."""
    text = read(root, PROJECT)
    natives = {field(body, "name"): body
               for body in project_objects(text, "PBXNativeTarget").values()}
    dependencies = project_objects(text, "XCSwiftPackageProductDependency")

    def linked(target):
        if target not in natives:
            raise Failure("the Xcode project has no target %s" % target)
        found = re.search(r"packageProductDependencies = \(\n(.*?)\);", natives[target], re.S)
        identifiers = re.findall(r"^\s*(\w+)", found[1], re.M) if found else []
        if not identifiers:
            raise Failure("Xcode target %s links no package product" % target)
        result = set()
        for identifier in identifiers:
            product = field(dependencies.get(identifier, ""), "productName")
            if product not in package["products"]:
                raise Failure("Xcode target %s links the unknown product %s"
                              % (target, product or identifier))
            for member in package["products"][product]:
                result |= package["closures"][member]
        return result

    app = linked(APP_TARGET)
    hosted = app | linked(HOST_TEST_TARGET)
    # Package sources the project compiles by itself, beside the products.
    for value in re.findall(r'\bpath = ("(?:[^"\\\n]|\\.)*"|[^;\n]*);', text):
        parts = posixpath.normpath(value.strip('"')).split("/")
        while parts and parts[0] == "..":
            parts = parts[1:]
        if parts[:1] != ["Sources"]:
            continue
        if len(parts) == 1:
            raise Failure("the Xcode project references all of Sources")
        if parts[1] in package["closures"]:
            hosted |= package["closures"][parts[1]]
    return app, hosted


# The selection.

def changed_paths(root):
    """The merge base with main, and every path that differs from it in a
    commit, in the worktree or as an untracked file."""
    if git(root, "rev-parse", "--show-prefix").strip():
        raise Failure("not the top folder of a worktree")
    base = git(root, "merge-base", "refs/heads/main", "HEAD").decode().strip()
    diff = ("diff", "--name-only", "--no-renames", "-z", base)
    paths = set(names(git(root, *diff)))
    paths.update(names(git(root, *diff, "HEAD")))
    paths.update(names(git(root, "ls-files", "--others", "--exclude-standard", "-z")))
    return base, sorted(paths)


def version_only(root, base):
    def blank(project):
        return re.sub(rb'(MARKETING_VERSION = )"?[0-9]+(?:\.[0-9]+)*"?;', rb"\1;", project)

    old = blank(git(root, "show", "%s:%s" % (base, PROJECT)))
    with open(os.path.join(root, PROJECT), "rb") as project:
        return old == blank(project.read()) == blank(git(root, "show", "HEAD:" + PROJECT))


def script_class(path):
    """What a changed path under scripts/ reaches beside the self-tests."""
    if path.startswith("scripts/headless-states/"):
        return "hosted"
    if path == "scripts/headless-smoke.sh":
        return "smoke"
    if path in SELF_TEST_ONLY_SCRIPTS:
        return "self-tests only"
    return "everything"


def reached_by_changes(root, package):
    """{(kind, name): the first changed path that reaches it}. Raises Failure
    when everything has to run."""
    app, hosted = link_sets(root, package)
    closures = package["closures"]
    for name in (*CORE_TARGETS, CHURN_TARGET, CAPTURE_TARGET):
        if name not in closures:
            raise Failure("the package has no target %s" % name)
    base, changed = changed_paths(root)
    if not changed:
        raise Failure("no change against main")
    reached = {}

    def reach(kind, names_reached, path):
        for name in names_reached:
            reached.setdefault((kind, name), path)

    def reach_target(target, path):
        if target not in closures:
            raise Failure("%s belongs to no package target" % path)
        reach("unit", [unit for unit in package["tests"] if target in closures[unit]], path)
        if target in closures[CHURN_TARGET]:
            reach("step", [CHURN_STEP], path)
        if target in app:
            reach("step", [SMOKE_STEP], path)
        if target in hosted:
            reach("step", HOSTED_STEPS, path)
        reach("self-test", [step for step, member in SELF_TEST_TARGETS.items()
                            if target in closures[member]], path)

    for path in changed:
        owners = [name for name, folder in package["folders"].items() if path.startswith(folder)]
        if path == "Package.swift":
            raise Failure(path)
        elif path == PROJECT:
            if not version_only(root, base):
                raise Failure(path)
        elif path.startswith("Noirpx.xcodeproj/"):
            raise Failure(path)
        elif owners:
            for owner in owners:
                if owner in CORE_TARGETS:
                    reach("unit", package["tests"], path)
                    reach("step", STEPS, path)
                reach_target(owner, path)
        elif path.startswith(("AppleHost/", "Assets/")):
            reach("step", (*HOSTED_STEPS, SMOKE_STEP), path)
        elif path.startswith("AppleHostTests/"):
            reach("step", HOSTED_STEPS, path)
        elif path.startswith("scripts/"):
            reach("self-test", SELF_TESTS, path)
            kind = script_class(path)
            if kind == "hosted":
                reach("step", HOSTED_STEPS, path)
            elif kind == "smoke":
                reach("step", [SMOKE_STEP], path)
            elif kind == "everything":
                raise Failure(path)
        elif not (path.startswith(("docs/", "Goals/", "Tests/ScenarioFingerprints/"))
                  or path in ("Tests/skip-list.tsv", "Tests/LegacyInputBaseline.txt",
                              "Tests/WarningBaseline.txt")
                  or ("/" not in path and path.endswith(".md"))):
            raise Failure(path)
        # Declared reads count whichever rule matched the path.
        for entry in READ_ROWS:
            if covered(path, entry["reads"]):
                if entry["file"].startswith("AppleHostTests/"):
                    reach("step", HOSTED_STEPS, path)
                else:
                    reach_target(entry["file"].split("/")[1], path)
        reach("self-test", [step for step, reads in SELF_TEST_PATHS.items()
                            if covered(path, reads)], path)
    return reached


def select(root):
    """The (kind, verb, name, reason) lines of `list`, and why everything runs
    if it does. Raises when the package itself cannot be read."""
    package = load_package(root)
    items = ([("unit", name) for name in package["tests"]]
             + [("step", name) for name in STEPS]
             + [("self-test", name) for name in SELF_TESTS])
    try:
        reached = reached_by_changes(root, package)
    except Exception as error:
        cause = describe(error)
        return [(kind, "run", name, cause) for kind, name in items], cause
    lines = []
    for kind, name in items:
        if (kind, name) in reached:
            lines.append((kind, "run", name, printable(reached[(kind, name)])))
        elif kind == "self-test":
            lines.append((kind, "skip", name,
                          "nothing in scripts/ and no other file it reads changed"))
        else:
            lines.append((kind, "skip", name, "no changed file reaches it"))
    return lines, None


def printable(text):
    """A reason for one TSV field that checks.sh puts between parentheses."""
    return re.sub(r"[\t\r\n()]", "?", text).encode("ascii", "backslashreplace").decode()


def describe(error):
    if isinstance(error, Failure):
        return printable(str(error))
    return printable("%s: %s" % (type(error).__name__, error))


# The declared-read check.

@functools.lru_cache(maxsize=None)
def scan_swift(source):
    """(code, uncommented, literals): the source without comments and string
    contents, without comments only, and each piece of each string literal as
    (text, cut): a literal falls into pieces at its interpolations, and cut marks
    a piece that an interpolation follows."""
    code, uncommented, literals = list(source), list(source), []
    size = len(source)
    # Where code stops being plain: a comment, a string or a parenthesis. `first`
    # finds the candidates quickly.
    first = re.compile(r'[/#"()]')
    special = re.compile(r'(//|/\*)|(#*)("""|")|[()]')

    def blank(characters, start, end):
        characters[start:end] = re.sub(r"[^\n]", " ", source[start:end])

    def comment_end(index):
        if source.startswith("//", index):
            end = source.find("\n", index)
            return size if end < 0 else end
        depth = 0
        for found in re.compile(r"/\*|\*/").finditer(source, index):
            depth += 1 if found[0] == "/*" else -1
            if depth == 0:
                return found.end()
        raise Failure("unterminated comment")

    def string_end(found):
        hashes, quote = found[2], found[3]
        closing, escape = quote + hashes, "\\" + hashes
        # A one-line string also stops, as an error, at a newline.
        stop = re.compile("|".join(map(re.escape, (closing, escape)))
                          + ("|\n" if quote == '"' else ""))
        index = start = found.end()
        while True:
            reached = stop.search(source, index)
            if not reached or reached[0] == "\n":
                raise Failure("unterminated string")
            index = reached.start()
            if reached[0] == closing:
                blank(code, start, index)
                literals.append((source[start:index], False))
                return reached.end()
            after = reached.end()
            if source.startswith("(", after):
                literals.append((source[start:index], True))
                blank(code, start, index)
                index = start = code_end(after + 1, True)
            else:
                index = after + 1

    def code_end(index, interpolation):
        depth = 0
        while candidate := first.search(source, index):
            index = candidate.start()
            found = special.match(source, index)
            if not found:
                index += 1
            elif found[1]:
                end = comment_end(index)
                blank(code, index, end)
                blank(uncommented, index, end)
                index = end
            elif found[3]:
                index = string_end(found)
            else:
                index = found.end()
                if found[0] == "(":
                    depth += 1
                elif interpolation and depth == 0:
                    return index
                else:
                    depth -= 1
        if interpolation:
            raise Failure("unterminated interpolation")
        return size

    code_end(0, False)
    return "".join(code), "".join(uncommented), literals


def anchors(source, roots):
    """The number of anchors in a Swift source, and its path literals: the pieces
    that start with one of the top-level names."""
    code, _, literals = scan_swift(source)
    # A `file: StaticString = #filePath` default only labels a test failure.
    code = re.sub(r"StaticString\s*=\s*#file(?:Path)?(?!\w)", "", code)
    count = len(re.findall(r"#file(?:Path)?(?!\w)|\bcurrentDirectoryPath\b", code))
    paths = [(text.lstrip().lstrip("/"), cut) for text, cut in literals]
    named = [(text, cut) for text, cut in paths if text.split("/")[0] in roots]
    return count + len(named), named


def without_comments(path, source):
    if path.endswith(".swift"):
        return scan_swift(source)[1]
    if path.endswith((".sh", ".py")):
        return re.sub(r"^[ \t]*#.*$", "", source, flags=re.M)
    if path.endswith(".xcscheme"):
        return re.sub(r"<!--.*?-->", "", source, flags=re.S)
    return source


def source_problems(root, path, entry, roots):
    """What is wrong with one test source, given its row or None."""
    try:
        count, named = anchors(read(root, path), roots)
    except (Failure, UnicodeDecodeError) as error:
        return ["%s: cannot be scanned: %s" % (path, error)]
    if entry is None:
        return ["%s: has %d anchor(s) and no row in READ_ROWS" % (path, count)] if count else []
    problems = []
    if count != entry["anchors"]:
        problems.append("%s: has %d anchor(s), its row says %d" % (path, count, entry["anchors"]))
    for text, cut in named:
        if not cut and text in entry["messages"]:
            continue
        # Cut off by an interpolation, only the whole folders before it are known.
        shown = (text[:text.rfind("/") + 1] or text) if cut else text
        folder = shown.rstrip("/") + "/"
        declared = any(folder.startswith(read_path) if read_path.endswith("/")
                       else shown == read_path for read_path in entry["reads"])
        if ".." in shown.split("/") or not declared:
            problems.append('%s: reads "%s", which its row does not declare' % (path, shown))
    return problems


def read_problems(root):
    files = [path for path in names(git(root, "ls-files", "-z", "--cached", "--others",
                                        "--exclude-standard"))
             if os.path.isfile(os.path.join(root, path))]
    roots = {path.split("/")[0] for path in files}
    present = set(files)
    problems = []

    sources = [path for path in files
               if path.startswith(TEST_SOURCES) and path.endswith(".swift")]
    rows = {entry["file"]: entry for entry in READ_ROWS}
    for path in sources:
        problems += source_problems(root, path, rows.get(path), roots)
    for path, entry in rows.items():
        if path not in present:
            problems.append("%s: has a row in READ_ROWS but is gone" % path)
        if not entry["reads"] and not entry["why"]:
            problems.append("%s: reads nothing and its row does not say why" % path)
    declared = [entry for item in (*rows.values(),) for entry in item["reads"]]
    declared += [entry for reads in SELF_TEST_PATHS.values() for entry in reads]
    for read_path in sorted(set(declared)):
        if not any(covered(path, (read_path,)) for path in files):
            problems.append("%s: is declared as read but is gone" % read_path)

    for path in files:
        name = posixpath.basename(path)
        if (posixpath.dirname(path) != "scripts" or not name.startswith("test-")
                or not name.endswith(".sh") or path == "scripts/test-affected-checks.sh"):
            continue
        found = len(re.findall(r"show-toplevel|/\.\.(?![.\w])",
                               without_comments(path, read(root, path))))
        if found != ROOT_ESCAPES.get(path, 0):
            problems.append("%s: leaves scripts/ %d time(s), ROOT_ESCAPES says %d"
                            % (path, found, ROOT_ESCAPES.get(path, 0)))
    problems += ["%s: is in ROOT_ESCAPES but is gone" % path
                 for path in ROOT_ESCAPES if path not in present]

    scripts = sorted(posixpath.basename(path) for path in SELF_TEST_ONLY_SCRIPTS)
    called = [name for name in scripts
              if not (name.startswith("test-") and name.endswith(".sh"))]
    schemes = [path for path in files if path.endswith(".xcscheme")]
    if not schemes:
        problems.append("Noirpx.xcodeproj: has no .xcscheme file")
    for path in (*CALLERS, *schemes, *sources):
        if path not in present:
            problems.append("%s: is named as a caller but is gone" % path)
            continue
        try:
            text = without_comments(path, read(root, path))
        except (Failure, UnicodeDecodeError) as error:
            problems.append("%s: cannot be scanned: %s" % (path, error))
            continue
        problems += ["%s: names %s, which counts as run by self-tests only" % (path, name)
                     for name in called
                     if name in text
                     and re.search(r"(?<![A-Za-z0-9_-])" + re.escape(name), text)]
    return problems


def main(arguments):
    if len(arguments) != 3 or arguments[1] not in ("gate", "list", "reads"):
        print("usage: affected-checks.py gate|list|reads <worktree>", file=sys.stderr)
        return 2
    command, root = arguments[1], arguments[2]
    if command == "reads":
        problems = read_problems(root)
        for problem in problems:
            print(problem)
        return 1 if problems else 0
    if command == "gate":
        try:
            lines, cause = select(root)
            left_out = [name for kind, verb, name, _ in lines
                        if verb == "skip" and kind != "self-test"]
            reason = ("leaves out " + ", ".join(left_out) if left_out
                      else cause or "every unit test target and long step is reached")
        except Exception as error:
            left_out, reason = [], describe(error)
        answer = "affected" if left_out else "full"
        print("%s: %s" % (answer, reason), file=sys.stderr)
        print(answer)
        return 0
    try:
        lines, _ = select(root)
    except Exception as error:
        print("error: %s" % describe(error), file=sys.stderr)
        return 1
    print("affected-checks 1")
    for line in lines:
        print("\t".join(line))
    print("end\t%d" % len(lines))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
