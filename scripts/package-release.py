#!/usr/bin/env python3
"""Package only committed sources. Never import developer accounts, local settings or builds."""
from __future__ import annotations

import argparse
import hashlib
import os
from pathlib import Path
import plistlib
import re
import shutil
import stat
import subprocess
import tempfile
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
MAC_ID = "dev.zhibiao.bridge"
WORKSPACE = "智表.xcworkspace"
MAC_FILES = {
    "Info.plist", "PkgInfo", "MacOS/WristRemoteBridge", "Resources/AppIcon.icns",
    "Resources/Assets.car", "_CodeSignature/CodeResources",
}
GENERATED = re.compile(
    r"apps/(WristRemote(?:Bridge)?)/(?:Generated/WristRemote(?:Bridge|WatchApp)?-Info\.plist"
    r"|\1\.xcodeproj/(?:project\.pbxproj|project\.xcworkspace/contents\.xcworkspacedata"
    r"|xcshareddata/xcschemes/[A-Za-z]+\.xcscheme))"
)


def require(condition, problem):
    if not condition:
        raise SystemExit(problem)


def run(*args, cwd=ROOT):
    subprocess.run(args, cwd=cwd, check=True)


def output(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True, stderr=subprocess.STDOUT).strip()


def stage_sources(target):
    sha = output("git", "rev-parse", "HEAD")
    require(not output("git", "status", "--porcelain", "--untracked-files=normal"),
            "Commit the intended release first. Dirty sources are not distributable.")
    paths = set()
    for row in subprocess.check_output(["git", "ls-tree", "-rz", sha], cwd=ROOT).split(b"\0"):
        if not row:
            continue
        attrs, name = row.decode().split("\t", 1)
        mode, kind, _ = attrs.split()
        p = Path(name)
        require(kind == "blob" and mode in ("100644", "100755") and not p.is_absolute()
                and ".." not in p.parts and ".git" not in p.parts and p.name != "Local.xcconfig",
                "Unexpected file in the release tree.")
        paths.add(name)
    # Export a specific tree. Ignored files, including any personal overrides,
    # never enter Xcode's input directory.
    with tempfile.TemporaryFile() as archive:
        subprocess.run(["git", "archive", "--format=tar", sha], cwd=ROOT, stdout=archive, check=True)
        archive.seek(0)
        subprocess.run(["/usr/bin/tar", "-xf", "-"], cwd=target, stdin=archive, check=True)
    require({p.relative_to(target).as_posix() for p in target.rglob("*") if p.is_file()} == paths,
            "Export differs from the committed file list.")
    return paths


def project_version(root):
    versions = []
    for project in ("WristRemote", "WristRemoteBridge"):
        text = (root / "apps" / project / "project.yml").read_text()
        version = re.findall(r"(?m)^ +MARKETING_VERSION: (\d+\.\d+\.\d+)$", text)
        build = re.findall(r"(?m)^ +CURRENT_PROJECT_VERSION: (\d+)$", text)
        require(len(version) == len(build) == 1, "Missing or ambiguous version.")
        versions.append((version[0], build[0]))
    require(versions[0] == versions[1], "Version or build differs between projects.")
    return versions[0]


def generate_projects(src):
    for project in ("WristRemote", "WristRemoteBridge"):
        run("xcodegen", "generate", "--spec", "project.yml", cwd=src / "apps" / project)
    workspace = src / WORKSPACE
    workspace.mkdir()
    (workspace / "contents.xcworkspacedata").write_text(
        '<?xml version="1.0" encoding="UTF-8"?>\n<Workspace version="1.0">\n'
        '  <FileRef location="group:INSTALL.md"/>\n'
        '  <FileRef location="group:Config/WristRemote.xcconfig"/>\n'
        '  <FileRef location="group:apps/WristRemote/WristRemote.xcodeproj"/>\n'
        '  <FileRef location="group:apps/WristRemoteBridge/WristRemoteBridge.xcodeproj"/>\n'
        '</Workspace>\n', encoding="utf-8")


def check_build_data(data, scratch):
    # Match both byte strings and UTF-16 plist / asset strings. Report no values.
    for marker in ("/Users/", "/Volumes/", "/var/folders/", "/private/tmp/", "/tmp/",
                   scratch.name, "Apple Development:", "Developer ID Application:",
                   "embedded.mobileprovision", "embedded.provisionprofile", "xcuserdata/"):
        for codec in ("utf-8", "utf-16le", "utf-16be"):
            require(marker.encode(codec) not in data, "Private build metadata detected.")


def zip_tree(folder, dest, scratch, tracked=None):
    # Fresh entries with no uid, gid, timestamps, Finder or extended attributes.
    with ZipFile(dest, "x", compression=ZIP_DEFLATED) as archive:
        for file in sorted(folder.rglob("*")):
            require(not file.is_symlink(), "Links are not allowed in public assets.")
            if file.is_dir():
                continue
            require(file.is_file(), "Unexpected file type.")
            name = file.relative_to(folder).as_posix()
            content = file.read_bytes()
            if tracked is not None:
                require(name in tracked or GENERATED.fullmatch(name)
                        or name == WORKSPACE + "/contents.xcworkspacedata",
                        "Unexpected file created during project generation.")
                if name not in tracked:
                    check_build_data(content, scratch)
            else:
                check_build_data(content, scratch)
            info = ZipInfo(folder.name + "/" + name)
            info.create_system = 3
            mode = 0o755 if file.stat().st_mode & stat.S_IXUSR else 0o644
            info.external_attr = (stat.S_IFREG | mode) << 16
            archive.writestr(info, content, compress_type=ZIP_DEFLATED, compresslevel=9)
    with ZipFile(dest) as archive:
        require(archive.testzip() is None, "ZIP checksum failure.")


def verify_mac(app, version, build):
    contents = app / "Contents"
    executable = contents / "MacOS/WristRemoteBridge"
    require({f.relative_to(contents).as_posix() for f in contents.rglob("*") if f.is_file()}
            == MAC_FILES, "Unexpected or missing app payload.")
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    expected = {
        "CFBundleIdentifier": MAC_ID, "CFBundleName": "智表", "CFBundleDisplayName": "智表",
        "CFBundleShortVersionString": version, "CFBundleVersion": build,
        "LSMinimumSystemVersion": "13.0", "WristRemotePrivateOnly": "YES",
        "WristRemoteCodexExecutablePath": "", "WristRemoteRelayBaseURL": "https://relay.example.invalid",
    }
    require(all(info.get(k) == v for k, v in expected.items()), "Unexpected settings in release.")
    require(os.access(executable, os.X_OK), "Missing executable permissions.")
    require(set(output("lipo", "-archs", executable).split()) == {"arm64", "x86_64"},
            "A universal executable is required.")
    run("codesign", "--verify", "--deep", "--strict", "--all-architectures", app)
    for arch in ("arm64", "x86_64"):
        details = output("codesign", "-dvvv", "--arch", arch, app)
        require("Signature=adhoc" in details and "TeamIdentifier=not set" in details
                and "(adhoc,runtime)" in details and "Authority=" not in details,
                "Unexpected signature or missing hardened runtime.")
        entitlements = subprocess.check_output(
            ["codesign", "-d", "--arch", arch, "--entitlements", "-", app],
            stderr=subprocess.DEVNULL)
        require(not entitlements.strip(), "Unexpected application entitlements.")


def build_mac(src, scratch):
    derived = scratch / "mac"
    run("xcodebuild", "-workspace", WORKSPACE, "-scheme", "WristRemoteBridge", "-configuration",
        "Release", "-destination", "generic/platform=macOS", "-derivedDataPath", derived,
        "-jobs", "3", "-quiet", "ARCHS=arm64 x86_64", "ONLY_ACTIVE_ARCH=NO",
        "WRISTREMOTE_BRIDGE_BUNDLE_IDENTIFIER=" + MAC_ID, "CODE_SIGNING_ALLOWED=NO",
        "DEVELOPMENT_TEAM=", "ENABLE_HARDENED_RUNTIME=YES", "DEBUG_INFORMATION_FORMAT=dwarf",
        "SWIFT_SERIALIZE_DEBUGGING_OPTIONS=NO", "build", cwd=src)
    app = scratch / "智表.app"
    shutil.copytree(derived / "Build/Products/Release/WristRemoteBridge.app", app,
                    symlinks=True, copy_function=shutil.copy)
    exe = app / "Contents/MacOS/WristRemoteBridge"
    # The arm64 linker can emit its own ad hoc signature even with signing off.
    run("codesign", "--remove-signature", exe)
    run("xcrun", "strip", "-S", "-x", exe)
    run("codesign", "--force", "--options", "runtime", "--timestamp=none", "--sign", "-", app)
    return app


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tag", required=True, help="vMAJOR.MINOR.PATCH")
    parser.add_argument("--out", type=Path, required=True, help="New directory for the verified files")
    args = parser.parse_args()
    require(not args.out.exists() and not args.out.is_symlink(), "Output already exists.")
    with tempfile.TemporaryDirectory(prefix="zhibiao-release.", dir="/private/tmp") as temp:
        scratch = Path(temp)
        src = scratch / "ZhiBiao"
        src.mkdir()
        tracked = stage_sources(src)
        version, build = project_version(src)
        require(args.tag == "v" + version, "Tag does not match the app version.")
        artifacts = scratch / "artifacts"
        artifacts.mkdir()
        basename = f"ZhiBiao-{version}-{build}"
        generate_projects(src)
        xcode = artifacts / (basename + "-Xcode.zip")
        zip_tree(src, xcode, scratch, tracked)
        # Build the exact exported projects after extraction, without XcodeGen.
        extracted = scratch / "checked"
        run("ditto", "-x", "-k", xcode, extracted)
        exported = extracted / src.name
        run("xcodebuild", "-workspace", WORKSPACE, "-scheme", "WristRemote", "-configuration",
            "Release", "-destination", "generic/platform=iOS", "-derivedDataPath", scratch / "ios",
            "-jobs", "3", "-quiet", "CODE_SIGNING_ALLOWED=NO", "DEVELOPMENT_TEAM=", "build", cwd=exported)
        phone = scratch / "ios/Build/Products/Release-iphoneos/WristRemote.app"
        watch = phone / "Watch/WristRemoteWatchApp.app"
        mobile = [plistlib.loads((path / "Info.plist").read_bytes()) for path in (phone, watch)]
        require(mobile[1]["WKCompanionAppBundleIdentifier"] == mobile[0]["CFBundleIdentifier"]
                and all(p["CFBundleShortVersionString"] == version and p["CFBundleVersion"] == build
                        and p["CFBundleDisplayName"] == "智表" for p in mobile), "Invalid companion app.")
        app = build_mac(exported, scratch)
        verify_mac(app, version, build)
        mac = artifacts / (basename + "-macOS-universal.zip")
        zip_tree(app, mac, scratch)
        run("ditto", "-x", "-k", mac, extracted)
        verify_mac(extracted / app.name, version, build)
        sums = "".join(f"{hashlib.sha256(f.read_bytes()).hexdigest()}  {f.name}\n" for f in (mac, xcode))
        (artifacts / "SHA256SUMS.txt").write_text(sums, encoding="ascii")
        shutil.copytree(artifacts, args.out)
        print("Verified universal Mac app and mobile companion projects for", args.tag, "build", build)


if __name__ == "__main__":
    main()
