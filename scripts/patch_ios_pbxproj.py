"""Adds the PacketTunnel extension, Swift sources, resources and static link flags to Runner.xcodeproj."""
import hashlib
import sys

PATH = sys.argv[1]


def oid(name):
    return hashlib.sha1(("vision-ios:" + name).encode()).hexdigest()[:24].upper()


text = open(PATH, encoding="utf-8").read()
assert "PacketTunnelProvider.swift" not in text, "pbxproj already patched"

ids = {
    "browser_src": oid("browser_src"),
    "adblock_src": oid("adblock_src"),
    "hosts_res": oid("hosts_res"),
    "urls_res": oid("urls_res"),
    "cosmetic_res": oid("cosmetic_res"),
    "browser_ref": oid("browser_ref"),
    "adblock_ref": oid("adblock_ref"),
    "hosts_ref": oid("hosts_ref"),
    "urls_ref": oid("urls_ref"),
    "cosmetic_ref": oid("cosmetic_ref"),
    "runner_ent_ref": oid("runner_ent_ref"),
    "engine_lib_ref": oid("engine_lib_ref"),
    "ffi_lib_ref": oid("ffi_lib_ref"),
    "engine_h_ref": oid("engine_h_ref"),
    "libraries_group": oid("libraries_group"),
    "pt_group": oid("pt_group"),
    "pt_provider_ref": oid("pt_provider_ref"),
    "pt_ent_ref": oid("pt_ent_ref"),
    "pt_info_ref": oid("pt_info_ref"),
    "pt_provider_build": oid("pt_provider_build"),
    "pt_target": oid("pt_target"),
    "pt_product": oid("pt_product"),
    "pt_sources": oid("pt_sources"),
    "pt_frameworks": oid("pt_frameworks"),
    "pt_resources": oid("pt_resources"),
    "pt_conflist": oid("pt_conflist"),
    "pt_debug": oid("pt_debug"),
    "pt_release": oid("pt_release"),
    "pt_profile": oid("pt_profile"),
    "pt_proxy": oid("pt_proxy"),
    "pt_dep": oid("pt_dep"),
    "pt_embed": oid("pt_embed"),
    "pt_appex_build": oid("pt_appex_build"),
}

# --- PBXBuildFile ---
add = f"""\t\t{ids['browser_src']} /* BrowserView.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {ids['browser_ref']} /* BrowserView.swift */; }};
\t\t{ids['adblock_src']} /* AdBlocker.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {ids['adblock_ref']} /* AdBlocker.swift */; }};
\t\t{ids['hosts_res']} /* adblock_hosts.txt in Resources */ = {{isa = PBXBuildFile; fileRef = {ids['hosts_ref']} /* adblock_hosts.txt */; }};
\t\t{ids['urls_res']} /* adblock_urls.txt in Resources */ = {{isa = PBXBuildFile; fileRef = {ids['urls_ref']} /* adblock_urls.txt */; }};
\t\t{ids['cosmetic_res']} /* adblock_cosmetic.txt in Resources */ = {{isa = PBXBuildFile; fileRef = {ids['cosmetic_ref']} /* adblock_cosmetic.txt */; }};
\t\t{ids['pt_provider_build']} /* PacketTunnelProvider.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {ids['pt_provider_ref']} /* PacketTunnelProvider.swift */; }};
\t\t{ids['pt_appex_build']} /* PacketTunnel.appex in Embed App Extensions */ = {{isa = PBXBuildFile; fileRef = {ids['pt_product']} /* PacketTunnel.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};
"""
text = text.replace("/* End PBXBuildFile section */", add + "/* End PBXBuildFile section */", 1)

# --- PBXContainerItemProxy ---
add = f"""\t\t{ids['pt_proxy']} /* PBXContainerItemProxy */ = {{
\t\t\tisa = PBXContainerItemProxy;
\t\t\tcontainerPortal = 97C146E61CF9000F007C117D /* Project object */;
\t\t\tproxyType = 1;
\t\t\tremoteGlobalIDString = {ids['pt_target']};
\t\t\tremoteInfo = PacketTunnel;
\t\t}};
"""
text = text.replace("/* End PBXContainerItemProxy section */", add + "/* End PBXContainerItemProxy section */", 1)

# --- PBXCopyFilesBuildPhase ---
add = f"""\t\t{ids['pt_embed']} /* Embed App Extensions */ = {{
\t\t\tisa = PBXCopyFilesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tdstPath = "";
\t\t\tdstSubfolderSpec = 13;
\t\t\tfiles = (
\t\t\t\t{ids['pt_appex_build']} /* PacketTunnel.appex in Embed App Extensions */,
\t\t\t);
\t\t\tname = "Embed App Extensions";
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
"""
text = text.replace("/* End PBXCopyFilesBuildPhase section */", add + "/* End PBXCopyFilesBuildPhase section */", 1)

# --- PBXFileReference ---
add = f"""\t\t{ids['browser_ref']} /* BrowserView.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = BrowserView.swift; sourceTree = "<group>"; }};
\t\t{ids['adblock_ref']} /* AdBlocker.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = AdBlocker.swift; sourceTree = "<group>"; }};
\t\t{ids['hosts_ref']} /* adblock_hosts.txt */ = {{isa = PBXFileReference; lastKnownFileType = text; path = Resources/adblock_hosts.txt; sourceTree = "<group>"; }};
\t\t{ids['urls_ref']} /* adblock_urls.txt */ = {{isa = PBXFileReference; lastKnownFileType = text; path = Resources/adblock_urls.txt; sourceTree = "<group>"; }};
\t\t{ids['cosmetic_ref']} /* adblock_cosmetic.txt */ = {{isa = PBXFileReference; lastKnownFileType = text; path = Resources/adblock_cosmetic.txt; sourceTree = "<group>"; }};
\t\t{ids['runner_ent_ref']} /* Runner.entitlements */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = Runner.entitlements; sourceTree = "<group>"; }};
\t\t{ids['engine_lib_ref']} /* libvpnengine.a */ = {{isa = PBXFileReference; lastKnownFileType = archive.ar; path = libvpnengine.a; sourceTree = "<group>"; }};
\t\t{ids['ffi_lib_ref']} /* libvpn_ffi.a */ = {{isa = PBXFileReference; lastKnownFileType = archive.ar; path = libvpn_ffi.a; sourceTree = "<group>"; }};
\t\t{ids['engine_h_ref']} /* libvpnengine.h */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.c.h; path = libvpnengine.h; sourceTree = "<group>"; }};
\t\t{ids['pt_provider_ref']} /* PacketTunnelProvider.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = PacketTunnelProvider.swift; sourceTree = "<group>"; }};
\t\t{ids['pt_ent_ref']} /* PacketTunnel.entitlements */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = PacketTunnel.entitlements; sourceTree = "<group>"; }};
\t\t{ids['pt_info_ref']} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; }};
\t\t{ids['pt_product']} /* PacketTunnel.appex */ = {{isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = PacketTunnel.appex; sourceTree = BUILT_PRODUCTS_DIR; }};
"""
text = text.replace("/* End PBXFileReference section */", add + "/* End PBXFileReference section */", 1)

# --- PBXGroup ---
add = f"""\t\t{ids['libraries_group']} /* Libraries */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{ids['engine_lib_ref']} /* libvpnengine.a */,
\t\t\t\t{ids['ffi_lib_ref']} /* libvpn_ffi.a */,
\t\t\t\t{ids['engine_h_ref']} /* libvpnengine.h */,
\t\t\t);
\t\t\tpath = Libraries;
\t\t\tsourceTree = "<group>";
\t\t}};
\t\t{ids['pt_group']} /* PacketTunnel */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{ids['pt_provider_ref']} /* PacketTunnelProvider.swift */,
\t\t\t\t{ids['pt_ent_ref']} /* PacketTunnel.entitlements */,
\t\t\t\t{ids['pt_info_ref']} /* Info.plist */,
\t\t\t);
\t\t\tpath = PacketTunnel;
\t\t\tsourceTree = "<group>";
\t\t}};
"""
# main group children
text = text.replace(
    "\t\t\t\t97C146F01CF9000F007C117D /* Runner */,\n\t\t\t\t97C146EF1CF9000F007C117D /* Products */,\n\t\t\t\t331C8082294A63A400263BE5 /* RunnerTests */,\n",
    "\t\t\t\t97C146F01CF9000F007C117D /* Runner */,\n\t\t\t\t97C146EF1CF9000F007C117D /* Products */,\n\t\t\t\t331C8082294A63A400263BE5 /* RunnerTests */,\n\t\t\t\t" + ids["pt_group"] + " /* PacketTunnel */,\n\t\t\t\t" + ids["libraries_group"] + " /* Libraries */,\n",
    1,
)
# products children
text = text.replace(
    "\t\t\t\t97C146EE1CF9000F007C117D /* Runner.app */,\n\t\t\t\t331C8081294A63A400263BE5 /* RunnerTests.xctest */,\n",
    "\t\t\t\t97C146EE1CF9000F007C117D /* Runner.app */,\n\t\t\t\t331C8081294A63A400263BE5 /* RunnerTests.xctest */,\n\t\t\t\t" + ids["pt_product"] + " /* PacketTunnel.appex */,\n",
    1,
)
# Runner group children
text = text.replace(
    "\t\t\t\t7884E8672EC3CC0400C636F2 /* SceneDelegate.swift */,\n\t\t\t\t74858FAD1ED2DC5600515810 /* Runner-Bridging-Header.h */,\n",
    "\t\t\t\t7884E8672EC3CC0400C636F2 /* SceneDelegate.swift */,\n\t\t\t\t74858FAD1ED2DC5600515810 /* Runner-Bridging-Header.h */,\n"
    f"\t\t\t\t{ids['browser_ref']} /* BrowserView.swift */,\n"
    f"\t\t\t\t{ids['adblock_ref']} /* AdBlocker.swift */,\n"
    f"\t\t\t\t{ids['runner_ent_ref']} /* Runner.entitlements */,\n"
    f"\t\t\t\t{ids['hosts_ref']} /* adblock_hosts.txt */,\n"
    f"\t\t\t\t{ids['urls_ref']} /* adblock_urls.txt */,\n"
    f"\t\t\t\t{ids['cosmetic_ref']} /* adblock_cosmetic.txt */,\n",
    1,
)
text = text.replace("/* End PBXGroup section */", add + "/* End PBXGroup section */", 1)

# --- PBXNativeTarget ---
add = f"""\t\t{ids['pt_target']} /* PacketTunnel */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {ids['pt_conflist']} /* Build configuration list for PBXNativeTarget "PacketTunnel" */;
\t\t\tbuildPhases = (
\t\t\t\t{ids['pt_sources']} /* Sources */,
\t\t\t\t{ids['pt_frameworks']} /* Frameworks */,
\t\t\t\t{ids['pt_resources']} /* Resources */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t);
\t\t\tname = PacketTunnel;
\t\t\tproductName = PacketTunnel;
\t\t\tproductReference = {ids['pt_product']} /* PacketTunnel.appex */;
\t\t\tproductType = "com.apple.product-type.app-extension";
\t\t}};
"""
text = text.replace("/* End PBXNativeTarget section */", add + "/* End PBXNativeTarget section */", 1)

# Runner buildPhases: add embed phase
text = text.replace(
    "\t\t\t\t9705A1C41CF9048500538489 /* Embed Frameworks */,\n\t\t\t\t3B06AD1E1E4923F5004D2608 /* Thin Binary */,\n",
    "\t\t\t\t9705A1C41CF9048500538489 /* Embed Frameworks */,\n\t\t\t\t" + ids["pt_embed"] + " /* Embed App Extensions */,\n\t\t\t\t3B06AD1E1E4923F5004D2608 /* Thin Binary */,\n",
    1,
)
# Runner dependencies (only empty dependencies block in the file)
text = text.replace(
    "\t\t\tbuildRules = (\n\t\t\t);\n\t\t\tdependencies = (\n\t\t\t);\n\t\t\tname = Runner;",
    "\t\t\tbuildRules = (\n\t\t\t);\n\t\t\tdependencies = (\n\t\t\t\t" + ids["pt_dep"] + " /* PBXTargetDependency */,\n\t\t\t);\n\t\t\tname = Runner;",
    1,
)

# --- PBXProject attributes + targets ---
text = text.replace(
    "\t\t\t\t\t97C146ED1CF9000F007C117D = {\n\t\t\t\t\t\tCreatedOnToolsVersion = 7.3.1;\n\t\t\t\t\t\tLastSwiftMigration = 1100;\n\t\t\t\t\t};\n",
    "\t\t\t\t\t97C146ED1CF9000F007C117D = {\n\t\t\t\t\t\tCreatedOnToolsVersion = 7.3.1;\n\t\t\t\t\t\tLastSwiftMigration = 1100;\n\t\t\t\t\t};\n"
    f"\t\t\t\t\t{ids['pt_target']} = {{\n\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;\n\t\t\t\t\t}};\n",
    1,
)
text = text.replace(
    "\t\t\ttargets = (\n\t\t\t\t97C146ED1CF9000F007C117D /* Runner */,\n\t\t\t\t331C8080294A63A400263BE5 /* RunnerTests */,\n\t\t\t);",
    "\t\t\ttargets = (\n\t\t\t\t97C146ED1CF9000F007C117D /* Runner */,\n\t\t\t\t331C8080294A63A400263BE5 /* RunnerTests */,\n\t\t\t\t" + ids["pt_target"] + " /* PacketTunnel */,\n\t\t\t);",
    1,
)

# --- PBXResourcesBuildPhase ---
add = f"""\t\t{ids['pt_resources']} /* Resources */ = {{
\t\t\tisa = PBXResourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
"""
text = text.replace("/* End PBXResourcesBuildPhase section */", add + "/* End PBXResourcesBuildPhase section */", 1)
text = text.replace(
    "\t\t\t\t97C146FC1CF9000F007C117D /* Main.storyboard in Resources */,\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t};\n/* End PBXResourcesBuildPhase section */",
    "\t\t\t\t97C146FC1CF9000F007C117D /* Main.storyboard in Resources */,\n"
    f"\t\t\t\t{ids['hosts_res']} /* adblock_hosts.txt in Resources */,\n"
    f"\t\t\t\t{ids['urls_res']} /* adblock_urls.txt in Resources */,\n"
    f"\t\t\t\t{ids['cosmetic_res']} /* adblock_cosmetic.txt in Resources */,\n"
    "\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t};\n/* End PBXResourcesBuildPhase section */",
    1,
)

# --- PBXFrameworksBuildPhase + PBXSourcesBuildPhase for PacketTunnel ---
add = f"""\t\t{ids['pt_frameworks']} /* Frameworks */ = {{
\t\t\tisa = PBXFrameworksBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
"""
text = text.replace("/* End PBXFrameworksBuildPhase section */", add + "/* End PBXFrameworksBuildPhase section */", 1)
add = f"""\t\t{ids['pt_sources']} /* Sources */ = {{
\t\t\tisa = PBXSourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t\t{ids['pt_provider_build']} /* PacketTunnelProvider.swift in Sources */,
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
"""
text = text.replace("/* End PBXSourcesBuildPhase section */", add + "/* End PBXSourcesBuildPhase section */", 1)
text = text.replace(
    "\t\t\t\t74858FAF1ED2DC5600515810 /* AppDelegate.swift in Sources */,\n",
    "\t\t\t\t74858FAF1ED2DC5600515810 /* AppDelegate.swift in Sources */,\n"
    f"\t\t\t\t{ids['browser_src']} /* BrowserView.swift in Sources */,\n"
    f"\t\t\t\t{ids['adblock_src']} /* AdBlocker.swift in Sources */,\n",
    1,
)

# --- PBXTargetDependency ---
add = f"""\t\t{ids['pt_dep']} /* PBXTargetDependency */ = {{
\t\t\tisa = PBXTargetDependency;
\t\t\ttarget = {ids['pt_target']} /* PacketTunnel */;
\t\t\ttargetProxy = {ids['pt_proxy']} /* PBXContainerItemProxy */;
\t\t}};
"""
text = text.replace("/* End PBXTargetDependency section */", add + "/* End PBXTargetDependency section */", 1)

# --- PacketTunnel XCBuildConfiguration ---
pt_common = """\t\t\t\tCLANG_ENABLE_MODULES = YES;
\t\t\t\tCODE_SIGN_ENTITLEMENTS = PacketTunnel/PacketTunnel.entitlements;
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tCURRENT_PROJECT_VERSION = 1;
\t\t\t\tENABLE_BITCODE = NO;
\t\t\t\tHEADER_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"$(SRCROOT)/Libraries",
\t\t\t\t);
\t\t\t\tINFOPLIST_FILE = PacketTunnel/Info.plist;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 15.0;
\t\t\t\tSWIFT_OBJC_BRIDGING_HEADER = "PacketTunnel/PacketTunnel-Bridging-Header.h";
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t\t"@executable_path/../../Frameworks",
\t\t\t\t);
\t\t\t\tLIBRARY_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"$(SRCROOT)/Libraries",
\t\t\t\t);
\t\t\t\tMARKETING_VERSION = 1.0.0;
\t\t\t\tOTHER_LDFLAGS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"-force_load",
\t\t\t\t\t"$(SRCROOT)/Libraries/libvpnengine.a",
\t\t\t\t\t"-lresolv",
\t\t\t\t\t"-framework",
\t\t\t\t\t"Foundation",
\t\t\t\t\t"-framework",
\t\t\t\t\t"UIKit",
\t\t\t\t\t"-framework",
\t\t\t\t\t"CoreFoundation",
\t\t\t\t\t"-framework",
\t\t\t\t\t"Security",
\t\t\t\t\t"-lz",
\t\t\t\t);
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = dev.example.vpnApp.PacketTunnel;
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSKIP_INSTALL = YES;
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t\tTARGETED_DEVICE_FAMILY = "1,2";
\t\t\t\tVERSIONING_SYSTEM = "apple-generic";
"""
add = f"""\t\t{ids['pt_debug']} /* Debug */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
{pt_common}\t\t\t\tSWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG;
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";
\t\t\t}};
\t\t\tname = Debug;
\t\t}};
\t\t{ids['pt_release']} /* Release */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
{pt_common}\t\t\t\tSWIFT_COMPILATION_MODE = wholemodule;
\t\t\t}};
\t\t\tname = Release;
\t\t}};
\t\t{ids['pt_profile']} /* Profile */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
{pt_common}\t\t\t\tSWIFT_COMPILATION_MODE = wholemodule;
\t\t\t}};
\t\t\tname = Profile;
\t\t}};
"""
text = text.replace("/* End XCBuildConfiguration section */", add + "/* End XCBuildConfiguration section */", 1)

runner_link = """\t\t\t\tCODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;
\t\t\t\tLIBRARY_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"$(SRCROOT)/Libraries",
\t\t\t\t);
\t\t\t\tOTHER_LDFLAGS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"-force_load",
\t\t\t\t\t"$(SRCROOT)/Libraries/libvpnengine.a",
\t\t\t\t\t"-force_load",
\t\t\t\t\t"$(SRCROOT)/Libraries/libvpn_ffi.a",
\t\t\t\t\t"-lresolv",
\t\t\t\t\t"-lz",
\t\t\t\t\t"-framework",
\t\t\t\t\t"Security",
\t\t\t\t\t"-framework",
\t\t\t\t\t"CoreFoundation",
\t\t\t\t\t"-framework",
\t\t\t\t\t"SystemConfiguration",
\t\t\t\t);
"""
for config_id in ("97C147061CF9000F007C117D", "97C147071CF9000F007C117D", "249021D4217E4FDB00AE95B9"):
    marker = f"\t\t{config_id} /* "
    pos = text.index(marker)
    bs = text.index("\t\t\tbuildSettings = {\n", pos) + len("\t\t\tbuildSettings = {\n")
    text = text[:bs] + runner_link + text[bs:]

# --- PacketTunnel XCConfigurationList ---
add = f"""\t\t{ids['pt_conflist']} /* Build configuration list for PBXNativeTarget "PacketTunnel" */ = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t{ids['pt_debug']} /* Debug */,
\t\t\t\t{ids['pt_release']} /* Release */,
\t\t\t\t{ids['pt_profile']} /* Profile */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t}};
"""
text = text.replace("/* End XCConfigurationList section */", add + "/* End XCConfigurationList section */", 1)

open(PATH, "w", encoding="utf-8", newline="\n").write(text)
print("patched", PATH, "bytes", len(text))
