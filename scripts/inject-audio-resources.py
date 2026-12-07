#!/usr/bin/env python3
"""Inject 42 creature vocal CAF resources into Noirpx.xcodeproj/project.pbxproj.

Generates deterministic 24-hex IDs and inserts into PBXBuildFile and PBXFileReference
sections, plus the Resources build phase and the main group file list.
"""

import re
import sys
import hashlib

PBXPROJ_PATH = "Noirpx.xcodeproj/project.pbxproj"

# 42 creature vocal files to inject
SPECIES = [
    "crawler", "basher", "scuttler", "bounder", "skitter",
    "emberwing", "slimeskimmer", "crystalstalker",
    "spitling", "chargeshade", "burstback", "turretmoth", "healmender",
    "cowardmite", "suicidegrub", "smallworm", "largeworm",
    "broodmaw", "broodmite", "splitwing", "splitling"
]

FILES = [f"creature-{s}-hurt.caf" for s in SPECIES] + [f"creature-{s}-death.caf" for s in SPECIES]


def deterministic_id(prefix, suffix):
    """Generate a deterministic 24-hex ID from prefix + suffix."""
    # Use SHA-256 of the string, take first 24 hex chars
    h = hashlib.sha256(f"{prefix}{suffix}".encode()).hexdigest()[:24].upper()
    return h


def generate_ids():
    """Generate all IDs for the 42 files."""
    build_file_ids = {}
    file_ref_ids = {}
    for f in FILES:
        base = f.replace(".caf", "")
        build_file_ids[f] = f"A{deterministic_id('BUILD', base)}"
        file_ref_ids[f] = f"A{deterministic_id('REF', base)}"
    return build_file_ids, file_ref_ids


def main():
    with open(PBXPROJ_PATH, "r") as f:
        content = f.read()

    build_file_ids, file_ref_ids = generate_ids()

    # --- 1. PBXBuildFile section ---
    # Insert after the last existing audio CAF build file entry
    # Find the line with "ambient-mine.caf in Resources" (or similar last CAF)
    build_file_pattern = r'(^\s*[A-F0-9]{24} /\* ambient-mine\.caf in Resources \*/ = \{isa = PBXBuildFile; fileRef = [A-F0-9]{24} /\* ambient-mine\.caf \*/; \};)'
    match = re.search(build_file_pattern, content, re.MULTILINE)
    if not match:
        print("ERROR: Could not find insertion point in PBXBuildFile section")
        sys.exit(1)

    insert_pos = match.end()
    build_file_lines = []
    for f in FILES:
        bfid = build_file_ids[f]
        frid = file_ref_ids[f]
        build_file_lines.append(f"\t\t{bfid} /* {f} in Resources */ = {{isa = PBXBuildFile; fileRef = {frid} /* {f} */; }};")

    content = content[:insert_pos] + "\n" + "\n".join(build_file_lines) + "\n" + content[insert_pos:]

    # --- 2. PBXFileReference section ---
    # Insert after the last existing audio CAF file reference
    file_ref_pattern = r'(^\s*[A-F0-9]{24} /\* ambient-mine\.caf \*/ = \{isa = PBXFileReference; lastKnownFileType = file\.caf; path = AppleHost/Resources/Audio/ambient-mine\.caf; sourceTree = "<group>"; \};)'
    match = re.search(file_ref_pattern, content, re.MULTILINE)
    if not match:
        print("ERROR: Could not find insertion point in PBXFileReference section")
        sys.exit(1)

    insert_pos = match.end()
    file_ref_lines = []
    for f in FILES:
        frid = file_ref_ids[f]
        file_ref_lines.append(f'\t\t{frid} /* {f} */ = {{isa = PBXFileReference; lastKnownFileType = file.caf; path = AppleHost/Resources/Audio/{f}; sourceTree = "<group>"; }};')

    content = content[:insert_pos] + "\n" + "\n".join(file_ref_lines) + "\n" + content[insert_pos:]

    # --- 3. Resources build phase (PBXResourcesBuildPhase) ---
    # Find the file list after the existing CAF entries
    # Pattern: look for the list containing "ambient-mine.caf in Resources"
    resources_pattern = r'(^\s*[A-F0-9]{24} /\* ambient-mine\.caf in Resources \*/,)'
    match = re.search(resources_pattern, content, re.MULTILINE)
    if not match:
        print("ERROR: Could not find insertion point in Resources build phase")
        sys.exit(1)

    insert_pos = match.end()
    resource_lines = []
    for f in FILES:
        bfid = build_file_ids[f]
        resource_lines.append(f"\t\t\t\t{bfid} /* {f} in Resources */,")

    content = content[:insert_pos] + "\n" + "\n".join(resource_lines) + "\n" + content[insert_pos:]

    # --- 4. Main group file list (PBXGroup children) ---
    # Find the Resources group children list (single line with comma-separated entries)
    group_pattern = r'(A20000000000000000000023 /\* ambient-mine\.caf \*/,)'
    match = re.search(group_pattern, content)
    if not match:
        print("ERROR: Could not find insertion point in PBXGroup file list")
        sys.exit(1)

    # Insert after "ambient-mine.caf", before the closing ),
    insert_pos = match.end()
    group_entries = []
    for f in FILES:
        frid = file_ref_ids[f]
        group_entries.append(f"{frid} /* {f} */")

    # Replace the single-line list with multi-line format for readability
    # Find the full line and replace
    line_start = content.rfind('\n', 0, match.start()) + 1
    line_end = content.find('\n', match.end())
    if line_end == -1:
        line_end = len(content)
    old_line = content[line_start:line_end]
    
    # Build new line with new entries inserted before ambient-mine.caf
    new_entries_str = ", ".join(group_entries)
    new_line = old_line.replace(
        "A20000000000000000000023 /* ambient-mine.caf */,",
        f"A20000000000000000000023 /* ambient-mine.caf */, {new_entries_str},"
    )
    content = content[:line_start] + new_line + content[line_end:]

    # Write back
    with open(PBXPROJ_PATH, "w") as f:
        f.write(content)

    print(f"Injected {len(FILES)} creature vocal CAF entries into {PBXPROJ_PATH}")
    for f in FILES:
        print(f"  {f}: build={build_file_ids[f]} ref={file_ref_ids[f]}")


if __name__ == "__main__":
    main()