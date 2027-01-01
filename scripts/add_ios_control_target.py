"""Adds the shared Swift helper and the iOS 18 Control Widget extension target
to app/ios/Runner.xcodeproj/project.pbxproj (idempotent).

Run from the repository root: python scripts/add_ios_control_target.py
"""
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PBX = os.path.join(ROOT, "app", "ios", "Runner.xcodeproj", "project.pbxproj")

# Deterministic 24-hex object IDs.
SHARED_GROUP = "AA1000000000000000000001"
SHARED_REF = "AA1000000000000000000002"
SHARED_RUNNER = "AA1000000000000000000003"
SHARED_TUNNEL = "AA1000000000000000000004"
SHARED_CONTROL = "AA1000000000000000000005"
WIDGET_REF = "AA1000000000000000000010"
WIDGET_INFO_REF = "AA1000000000000000000011"
WIDGET_ENT_REF = "AA1000000000000000000012"
WIDGET_GROUP = "AA1000000000000000000013"
WIDGET_PRODUCT = "AA1000000000000000000014"
WIDGET_BUILD = "AA1000000000000000000015"
WIDGET_EMBED = "AA1000000000000000000016"
WIDGET_SOURCES = "AA1000000000000000000020"
WIDGET_FRAMEWORKS = "AA1000000000000000000021"
WIDGET_RESOURCES = "AA1000000000000000000022"
WIDGET_PROXY = "AA1000000000000000000030"
WIDGET_DEP = "AA1000000000000000000031"
WIDGET_CFG_DEBUG = "AA1000000000000000000040"
WIDGET_CFG_RELEASE = "AA1000000000000000000041"
WIDGET_CFG_PROFILE = "AA1000000000000000000042"
WIDGET_CFG_LIST = "AA1000000000000000000043"
WIDGET_TARGET = "AA1000000000000000000050"


def patch(text: str, old: str, new: str, where: str) -> str:
    if old not in text:
        raise SystemExit(f"anchor not found: {where}")
    return text.replace(old, new, 1)


def main() -> None:
    with open(PBX, "r", encoding="utf-8", newline="") as fh:
        text = fh.read()
    if "VpnShared.swift" in text:
        print("already patched")
        return

    # PBXBuildFile
    text = patch(
        text,
        "/* End PBXBuildFile section */",
        f"""\t\t{SHARED_RUNNER} /* VpnShared.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {SHARED_REF} /* VpnShared.swift */; }};
\t\t{SHARED_TUNNEL} /* VpnShared.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {SHARED_REF} /* VpnShared.swift */; }};
\t\t{SHARED_CONTROL} /* VpnShared.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {SHARED_REF} /* VpnShared.swift */; }};
\t\t{WIDGET_BUILD} /* VisionControlWidget.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {WIDGET_REF} /* VisionControlWidget.swift */; }};
\t\t{WIDGET_EMBED} /* VisionControl.appex in Embed App Extensions */ = {{isa = PBXBuildFile; fileRef = {WIDGET_PRODUCT} /* VisionControl.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};
/* End PBXBuildFile section */""",
        "PBXBuildFile",
    )

    # PBXContainerItemProxy
    text = patch(
        text,
        "/* End PBXContainerItemProxy section */",
        f"""\t\t{WIDGET_PROXY} /* PBXContainerItemProxy */ = {{
\t\t\tisa = PBXContainerItemProxy;
\t\t\tcontainerPortal = 97C146E61CF9000F007C117D /* Project object */;
\t\t\tproxyType = 1;
\t\t\tremoteGlobalIDString = {WIDGET_TARGET};
\t\t\tremoteInfo = VisionControl;
\t\t}};
/* End PBXContainerItemProxy section */""",
        "PBXContainerItemProxy",
    )

    # Embed app extensions phase
    text = patch(
        text,
        f"\t\t\t\t3092E1E1A56CD32AD8E8C22A /* PacketTunnel.appex in Embed App Extensions */,\n",
        f"\t\t\t\t3092E1E1A56CD32AD8E8C22A /* PacketTunnel.appex in Embed App Extensions */,\n\t\t\t\t{WIDGET_EMBED} /* VisionControl.appex in Embed App Extensions */,\n",
        "Embed App Extensions",
    )

    # PBXFileReference
    text = patch(
        text,
        "/* End PBXFileReference section */",
        f"""\t\t{SHARED_REF} /* VpnShared.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = VpnShared.swift; sourceTree = "<group>"; }};
\t\t{WIDGET_REF} /* VisionControlWidget.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = VisionControlWidget.swift; sourceTree = "<group>"; }};
\t\t{WIDGET_INFO_REF} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; }};
\t\t{WIDGET_ENT_REF} /* VisionControl.entitlements */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = VisionControl.entitlements; sourceTree = "<group>"; }};
\t\t{WIDGET_PRODUCT} /* VisionControl.appex */ = {{isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = VisionControl.appex; sourceTree = BUILT_PRODUCTS_DIR; }};
/* End PBXFileReference section */""",
        "PBXFileReference",
    )

    # PBXFrameworksBuildPhase
    text = patch(
        text,
        "/* End PBXFrameworksBuildPhase section */",
        f"""\t\t{WIDGET_FRAMEWORKS} /* Frameworks */ = {{
\t\t\tisa = PBXFrameworksBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXFrameworksBuildPhase section */""",
        "PBXFrameworksBuildPhase",
    )

    # Groups
    text = patch(
        text,
        "\t\t\t\tA24A6AC678958208249EC452 /* PacketTunnel */,\n",
        "\t\t\t\tA24A6AC678958208249EC452 /* PacketTunnel */,\n"
        f"\t\t\t\t{SHARED_GROUP} /* Shared */,\n\t\t\t\t{WIDGET_GROUP} /* VisionControl */,\n",
        "main group children",
    )
    text = patch(
        text,
        "\t\t\t\t97C018957F268CD78598710D /* PacketTunnel.appex */,\n",
        "\t\t\t\t97C018957F268CD78598710D /* PacketTunnel.appex */,\n"
        f"\t\t\t\t{WIDGET_PRODUCT} /* VisionControl.appex */,\n",
        "products children",
    )
    text = patch(
        text,
        "/* End PBXGroup section */",
        f"""\t\t{SHARED_GROUP} /* Shared */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{SHARED_REF} /* VpnShared.swift */,
\t\t\t);
\t\t\tpath = Shared;
\t\t\tsourceTree = "<group>";
\t\t}};
\t\t{WIDGET_GROUP} /* VisionControl */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{WIDGET_REF} /* VisionControlWidget.swift */,
\t\t\t\t{WIDGET_INFO_REF} /* Info.plist */,
\t\t\t\t{WIDGET_ENT_REF} /* VisionControl.entitlements */,
\t\t\t);
\t\t\tpath = VisionControl;
\t\t\tsourceTree = "<group>";
\t\t}};
/* End PBXGroup section */""",
        "PBXGroup",
    )

    # Runner target: dependency and source file
    text = patch(
        text,
        "\t\t\t\tDC62E094931A5BA76F0F902F /* PBXTargetDependency */,\n",
        "\t\t\t\tDC62E094931A5BA76F0F902F /* PBXTargetDependency */,\n"
        f"\t\t\t\t{WIDGET_DEP} /* PBXTargetDependency */,\n",
        "Runner dependencies",
    )

    # New native target
    text = patch(
        text,
        "/* End PBXNativeTarget section */",
        f"""\t\t{WIDGET_TARGET} /* VisionControl */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {WIDGET_CFG_LIST} /* Build configuration list for PBXNativeTarget "VisionControl" */;
\t\t\tbuildPhases = (
\t\t\t\t{WIDGET_SOURCES} /* Sources */,
\t\t\t\t{WIDGET_FRAMEWORKS} /* Frameworks */,
\t\t\t\t{WIDGET_RESOURCES} /* Resources */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t);
\t\t\tname = VisionControl;
\t\t\tproductName = VisionControl;
\t\t\tproductReference = {WIDGET_PRODUCT} /* VisionControl.appex */;
\t\t\tproductType = "com.apple.product-type.app-extension";
\t\t}};
/* End PBXNativeTarget section */""",
        "PBXNativeTarget",
    )

    # Project attributes and target list
    text = patch(
        text,
        "\t\t\t\t\t38DDFBE043628929A62EEB9C = {\n\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;\n\t\t\t\t\t};\n",
        "\t\t\t\t\t38DDFBE043628929A62EEB9C = {\n\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;\n\t\t\t\t\t};\n"
        f"\t\t\t\t\t{WIDGET_TARGET} = {{\n\t\t\t\t\t\tCreatedOnToolsVersion = 18.0;\n\t\t\t\t\t}};\n",
        "TargetAttributes",
    )
    text = patch(
        text,
        "\t\t\t\t38DDFBE043628929A62EEB9C /* PacketTunnel */,\n",
        "\t\t\t\t38DDFBE043628929A62EEB9C /* PacketTunnel */,\n"
        f"\t\t\t\t{WIDGET_TARGET} /* VisionControl */,\n",
        "targets",
    )

    # Resources phase
    text = patch(
        text,
        "/* End PBXResourcesBuildPhase section */",
        f"""\t\t{WIDGET_RESOURCES} /* Resources */ = {{
\t\t\tisa = PBXResourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXResourcesBuildPhase section */""",
        "PBXResourcesBuildPhase",
    )

    # Sources phases
    text = patch(
        text,
        "\t\t\t\t74858FAF1ED2DC5600515810 /* AppDelegate.swift in Sources */,\n",
        "\t\t\t\t74858FAF1ED2DC5600515810 /* AppDelegate.swift in Sources */,\n"
        f"\t\t\t\t{SHARED_RUNNER} /* VpnShared.swift in Sources */,\n",
        "Runner sources",
    )
    text = patch(
        text,
        "\t\t\t\t8448528C92007AD18B1F5B76 /* PacketTunnelProvider.swift in Sources */,\n",
        "\t\t\t\t8448528C92007AD18B1F5B76 /* PacketTunnelProvider.swift in Sources */,\n"
        f"\t\t\t\t{SHARED_TUNNEL} /* VpnShared.swift in Sources */,\n",
        "PacketTunnel sources",
    )
    text = patch(
        text,
        "/* End PBXSourcesBuildPhase section */",
        f"""\t\t{WIDGET_SOURCES} /* Sources */ = {{
\t\t\tisa = PBXSourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t\t{SHARED_CONTROL} /* VpnShared.swift in Sources */,
\t\t\t\t{WIDGET_BUILD} /* VisionControlWidget.swift in Sources */,
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXSourcesBuildPhase section */""",
        "PBXSourcesBuildPhase",
    )

    # Target dependency
    text = patch(
        text,
        "/* End PBXTargetDependency section */",
        f"""\t\t{WIDGET_DEP} /* PBXTargetDependency */ = {{
\t\t\tisa = PBXTargetDependency;
\t\t\ttarget = {WIDGET_TARGET} /* VisionControl */;
\t\t\ttargetProxy = {WIDGET_PROXY} /* PBXContainerItemProxy */;
\t\t}};
/* End PBXTargetDependency section */""",
        "PBXTargetDependency",
    )

    # XCBuildConfiguration: add ControlCenter weak link to every target config
    marker = '\t\t\t\t\t"-lz",\n'
    count = text.count(marker)
    if count < 6:
        raise SystemExit(f"expected >= 6 -lz entries, got {count}")
    text = text.replace(
        marker,
        marker + '\t\t\t\t\t"-weak_framework",\n\t\t\t\t\t"ControlCenter",\n',
    )

    def cfg(cid: str, name: str, debug: bool) -> str:
        extra = (
            '\t\t\t\tSWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG;\n'
            '\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";\n'
            if debug
            else '\t\t\t\tSWIFT_COMPILATION_MODE = wholemodule;\n'
        )
        return f"""\t\t{cid} /* {name} */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tAPPLICATION_EXTENSION_API_ONLY = YES;
\t\t\t\tCLANG_ENABLE_MODULES = YES;
\t\t\t\tCODE_SIGN_ENTITLEMENTS = VisionControl/VisionControl.entitlements;
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tCURRENT_PROJECT_VERSION = 1;
\t\t\t\tENABLE_BITCODE = NO;
\t\t\t\tGENERATE_INFOPLIST_FILE = NO;
\t\t\t\tINFOPLIST_FILE = VisionControl/Info.plist;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 18.0;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t\t"@executable_path/../../Frameworks",
\t\t\t\t);
\t\t\t\tMARKETING_VERSION = 1.0.0;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = dev.example.vpnApp.ControlWidget;
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSKIP_INSTALL = YES;
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t\tTARGETED_DEVICE_FAMILY = "1,2";
\t\t\t\tVERSIONING_SYSTEM = "apple-generic";
{extra}\t\t\t}};
\t\t\tname = {name};
\t\t}};
"""
    text = patch(
        text,
        "/* End XCBuildConfiguration section */",
        cfg(WIDGET_CFG_DEBUG, "Debug", True)
        + cfg(WIDGET_CFG_RELEASE, "Release", False)
        + cfg(WIDGET_CFG_PROFILE, "Profile", False)
        + "/* End XCBuildConfiguration section */",
        "XCBuildConfiguration",
    )

    # Configuration list
    text = patch(
        text,
        "/* End XCConfigurationList section */",
        f"""\t\t{WIDGET_CFG_LIST} /* Build configuration list for PBXNativeTarget "VisionControl" */ = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t{WIDGET_CFG_DEBUG} /* Debug */,
\t\t\t\t{WIDGET_CFG_RELEASE} /* Release */,
\t\t\t\t{WIDGET_CFG_PROFILE} /* Profile */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t}};
/* End XCConfigurationList section */""",
        "XCConfigurationList",
    )

    with open(PBX, "w", encoding="utf-8", newline="") as fh:
        fh.write(text)
    print("patched", PBX)


if __name__ == "__main__":
    main()
