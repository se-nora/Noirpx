#!/usr/bin/env python3
"""
Edit Noirpx.xcodeproj/project.pbxproj:
1. Add AudioEngine.swift, AudioRouter.swift to app target Sources phase
2. Add AppleHostTests target with AudioRouterTests.swift, AudioEngineTests.swift
3. Bump MARKETING_VERSION to 0.74.0 in Noirpx Debug + Release configs
"""
import re

with open("Noirpx.xcodeproj/project.pbxproj", "r") as f:
    content = f.read()

used_ids = set(re.findall(r'[A-Fa-f0-9]{24}', content))

def new_id(prefix, start=17):
    """prefix is 2 chars ('A1','A2','A5',...); total 24 chars."""
    i = start
    while True:
        candidate = f"{prefix}{i:022x}"
        if candidate not in used_ids:
            used_ids.add(candidate)
            return candidate
        i += 1

def section_end(marker):
    pos = content.find(marker)
    assert pos >= 0, f"marker not found: {marker}"
    return pos

def insert_at(marker, text):
    global content
    pos = section_end(marker)
    content = content[:pos] + text + content[pos:]

# -----------------------------------------------------------------------------
# 1. AudioEngine.swift + AudioRouter.swift file refs + build files
# -----------------------------------------------------------------------------
ae_ref = new_id("A2")      # file ref
ar_ref = new_id("A2")      # file ref
ae_bf = new_id("A1")       # build file
ar_bf = new_id("A1")       # build file

# PBXBuildFile entries
build_files = f"""\
		{ae_bf} /* AudioEngine.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {ae_ref} /* AudioEngine.swift */; }};
		{ar_bf} /* AudioRouter.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {ar_ref} /* AudioRouter.swift */; }};
"""
insert_at("/* End PBXBuildFile section */", build_files)

# PBXFileReference entries
file_refs = f"""\
		{ae_ref} /* AudioEngine.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = AudioEngine.swift; sourceTree = "<group>"; }};
		{ar_ref} /* AudioRouter.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = AudioRouter.swift; sourceTree = "<group>"; }};
"""
insert_at("/* End PBXFileReference section */", file_refs)

# AppleHost group children
insert_at("/* End PBXGroup section */", "")  # no-op; handled via regex below

group_pattern = r'(A40000000000000000000002\s*=\s*\{[^}]*children\s*=\s*\()([^\)]+)(\);\s*path = AppleHost;)'
def add_applehost(m):
    return m.group(1) + m.group(2) + f"\n				{ae_ref} /* AudioEngine.swift */,\n				{ar_ref} /* AudioRouter.swift */," + m.group(3)
content = re.sub(group_pattern, add_applehost, content, flags=re.DOTALL)

# Sources phase files
sources_pattern = r'(A60000000000000000000001\s*=\s*\{[^}]*files\s*=\s*\()([^\)]+)(\);\s*runOnlyForDeploymentPostprocessing)'
def add_sources(m):
    return m.group(1) + m.group(2) + f"\n				{ae_bf} /* AudioEngine.swift in Sources */,\n				{ar_bf} /* AudioRouter.swift in Sources */," + m.group(3)
content = re.sub(sources_pattern, add_sources, content, flags=re.DOTALL)

# MARKETING_VERSION bump
assert content.count("MARKETING_VERSION = 0.73.0;") == 2
content = content.replace("MARKETING_VERSION = 0.73.0;", "MARKETING_VERSION = 0.74.0;")

# -----------------------------------------------------------------------------
# 2. AppleHostTests target
# -----------------------------------------------------------------------------
tr_ref = new_id("A2")   # AudioRouterTests file ref
te_ref = new_id("A2")   # AudioEngineTests file ref
tr_bf = new_id("A1")    # build file
te_bf = new_id("A1")    # build file

# Test file refs
test_file_refs = f"""\
		{tr_ref} /* AudioRouterTests.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = AudioRouterTests.swift; sourceTree = "<group>"; }};
		{te_ref} /* AudioEngineTests.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = AudioEngineTests.swift; sourceTree = "<group>"; }};
"""
insert_at("/* End PBXFileReference section */", test_file_refs)

# Test build files
test_build_files = f"""\
		{tr_bf} /* AudioRouterTests.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {tr_ref} /* AudioRouterTests.swift */; }};
		{te_bf} /* AudioEngineTests.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {te_ref} /* AudioEngineTests.swift */; }};
"""
insert_at("/* End PBXBuildFile section */", test_build_files)

# Test product ref
test_product_ref = new_id("A2")
test_product_ref_block = f"""\
		{test_product_ref} /* AppleHostTests.xctest */ = {{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = AppleHostTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};
"""
insert_at("/* End PBXFileReference section */", test_product_ref_block)

# Test group
test_group_id = new_id("A4")
test_group_block = f"""\
		{test_group_id} /* AppleHostTests */ = {{
			isa = PBXGroup;
			children = (
				{tr_ref} /* AudioRouterTests.swift */,
				{te_ref} /* AudioEngineTests.swift */,
			);
			path = AppleHostTests;
			sourceTree = "<group>";
		}};
"""
insert_at("/* End PBXGroup section */", test_group_block)

# Add test group to main group children
main_group_pattern = r'(A40000000000000000000001\s*=\s*\{[^}]*children\s*=\s*\()([^\)]+)(\);\s*sourceTree = "<group>";)'
def add_main_group(m):
    return m.group(1) + m.group(2) + f"\n				{test_group_id} /* AppleHostTests */," + m.group(3)
content = re.sub(main_group_pattern, add_main_group, content, flags=re.DOTALL)

# Test target + configs
test_target_id = new_id("A5")
test_config_list_id = new_id("A7")
test_debug_cfg = new_id("B1")
test_release_cfg = new_id("B1")

test_target_block = f"""\
		{test_target_id} /* AppleHostTests */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {test_config_list_id} /* Build configuration list for PBXNativeTarget "AppleHostTests" */;
			buildPhases = (
			);
			buildRules = (
			);
			dependencies = (
			);
			name = AppleHostTests;
			packageProductDependencies = (
				A90000000000000000000001 /* SimulationCore */,
				A90000000000000000000002 /* GamePresentation */,
			);
			productName = AppleHostTests;
			productReference = {test_product_ref} /* AppleHostTests.xctest */;
			productType = "com.apple.product-type.bundle.unit-test";
		}};
"""
insert_at("/* End PBXNativeTarget section */", test_target_block)

# Config blocks
test_debug_block = f"""\
		{test_debug_cfg} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				CODE_SIGN_STYLE = Automatic;
				GENERATE_INFOPLIST_FILE = YES;
				INFOPLIST_FILE = AppleHostTests/Info.plist;
				MACOSX_DEPLOYMENT_TARGET = 15.0;
				IPHONEOS_DEPLOYMENT_TARGET = 18.0;
				MARKETING_VERSION = 0.74.0;
				PRODUCT_BUNDLE_IDENTIFIER = com.example.NoirpxTests;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SDKROOT = auto;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
				TEST_HOST = "$(BUILT_PRODUCTS_DIR)/Noirpx.app/Contents/MacOS/Noirpx";
			}};
			name = Debug;
		}};
"""
test_release_block = f"""\
		{test_release_cfg} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				CODE_SIGN_STYLE = Automatic;
				GENERATE_INFOPLIST_FILE = YES;
				INFOPLIST_FILE = AppleHostTests/Info.plist;
				MACOSX_DEPLOYMENT_TARGET = 15.0;
				IPHONEOS_DEPLOYMENT_TARGET = 18.0;
				MARKETING_VERSION = 0.74.0;
				PRODUCT_BUNDLE_IDENTIFIER = com.example.NoirpxTests;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SDKROOT = auto;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
				TEST_HOST = "$(BUILT_PRODUCTS_DIR)/Noirpx.app/Contents/MacOS/Noirpx";
			}};
			name = Release;
		}};
"""
insert_at("/* End XCBuildConfiguration section */", test_debug_block)
insert_at("/* End XCBuildConfiguration section */", test_release_block)

test_config_list_block = f"""\
		{test_config_list_id} /* Build configuration list for PBXNativeTarget "AppleHostTests" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{test_debug_cfg} /* Debug */,
				{test_release_cfg} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
"""
insert_at("/* End XCConfigurationList section */", test_config_list_block)

# Project targets list
project_targets_pattern = r'(targets\s*=\s*\()([^\)]+)(\);\s*\};)'
def add_target_to_project(m):
    return m.group(1) + m.group(2) + f"\n				{test_target_id} /* AppleHostTests */," + m.group(3)
content = re.sub(project_targets_pattern, add_target_to_project, content, flags=re.DOTALL)

# -----------------------------------------------------------------------------
# 3. Test target build phases + frameworks + dependencies (insert after target)
# -----------------------------------------------------------------------------
# Frameworks build phase + its build files
test_fw_phase = new_id("A3")
test_sim_fw_bf = new_id("A1")
test_gp_fw_bf = new_id("A1")

fw_phase_block = f"""\
		{test_fw_phase} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{test_sim_fw_bf} /* SimulationCore in Frameworks */,
				{test_gp_fw_bf} /* GamePresentation in Frameworks */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
"""
insert_at("/* End PBXFrameworksBuildPhase section */", fw_phase_block)

fw_build_files = f"""\
		{test_sim_fw_bf} /* SimulationCore in Frameworks */ = {{isa = PBXBuildFile; productRef = A90000000000000000000001 /* SimulationCore */; }};
		{test_gp_fw_bf} /* GamePresentation in Frameworks */ = {{isa = PBXBuildFile; productRef = A90000000000000000000002 /* GamePresentation */; }};
"""
insert_at("/* End PBXBuildFile section */", fw_build_files)

# Sources build phase
test_src_phase = new_id("A6")
src_phase_block = f"""\
		{test_src_phase} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{tr_bf} /* AudioRouterTests.swift in Sources */,
				{te_bf} /* AudioEngineTests.swift in Sources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
"""
insert_at("/* End PBXSourcesBuildPhase section */", src_phase_block)

# Container item proxy + target dependency
proxy_id = new_id("C1")
dep_id = new_id("C1")

proxy_section = f"""\
/* Begin PBXContainerItemProxy section */
		{proxy_id} /* PBXContainerItemProxy */ = {{
			isa = PBXContainerItemProxy;
			containerPortal = A50000000000000000000002 /* Project object */;
			proxyType = 1;
			remoteGlobalIDString = A50000000000000000000001 /* Noirpx */;
			remoteInfo = Noirpx;
		}};
/* End PBXContainerItemProxy section */

"""
# Insert proxy section before PBXProject section
proj_start = content.find("/* Begin PBXProject section */")
content = content[:proj_start] + proxy_section + content[proj_start:]

dep_section = f"""\
/* Begin PBXTargetDependency section */
		{dep_id} /* PBXTargetDependency */ = {{
			isa = PBXTargetDependency;
			target = A50000000000000000000001 /* Noirpx */;
			targetProxy = {proxy_id} /* PBXContainerItemProxy */;
		}};
/* End PBXTargetDependency section */

"""
content = content[:proj_start] + dep_section + content[proj_start:]

# Patch test target to reference the phases and dependency
content = content.replace(
    f"""\t\t\tbuildPhases = (\n\t\t\t);\n\t\t\tbuildRules = (\n\t\t\t);\n\t\t\tdependencies = (\n\t\t\t);""",
    f"""\t\t\tbuildPhases = (\n\t\t\t\t{test_src_phase} /* Sources */,\n\t\t\t\t{test_fw_phase} /* Frameworks */,\n\t\t\t);\n\t\t\tbuildRules = (\n\t\t\t);\n\t\t\tdependencies = (\n\t\t\t\t{dep_id} /* PBXTargetDependency */,\n\t\t\t);""",
)

with open("Noirpx.xcodeproj/project.pbxproj", "w") as f:
    f.write(content)

print("Done.")
print("IDs:", ae_ref, ar_ref, ae_bf, ar_bf, tr_ref, te_ref, tr_bf, te_bf,
      test_product_ref, test_group_id, test_target_id, test_config_list_id,
      test_debug_cfg, test_release_cfg, test_fw_phase, test_sim_fw_bf,
      test_gp_fw_bf, test_src_phase, proxy_id, dep_id)
