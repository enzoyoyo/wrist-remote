"""Read local provisioning and installation metadata without modifying devices."""

import json
from pathlib import Path
import plistlib
import subprocess


def read_app_inventory(device, destination, *, bundle_filter=None):
    """Retry one failed transport call. Never change the selected device."""
    root = ["/usr/bin/xcrun", "devicectl", "device", "info"]
    context = ["--device", device, "--timeout", "30", "--quiet"]
    scope = ["--bundle-id", bundle_filter] if bundle_filter else []
    command = [*root, "apps", *context, "--include-default-apps", *scope, "--json-output", str(destination)]
    for attempt in range(2):
        destination.unlink(missing_ok=True)
        try:
            subprocess.run(command, timeout=40, check=True, capture_output=True)
            return
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
            if attempt:
                raise
            # A paired Watch may have lost its short-lived development tunnel.
            # Do not restart the install or look up a different device.
            subprocess.run([*root, "details", *context], timeout=40, check=True, capture_output=True)


def load_inventory(path, device, *, bundle_filter=None):
    doc = json.loads(path.read_bytes())
    if (not isinstance(doc, dict) or not isinstance(doc.get("info"), dict)
            or doc["info"].get("outcome") != "success"):
        raise ValueError("inventory unavailable")
    data = doc.get("result")
    if (not isinstance(data, dict) or not isinstance(device, str) or not device.strip()
            or data.get("deviceIdentifier") != device or not isinstance(data.get("apps"), list)
            or data.get("matchingBundleIdentifier") != bundle_filter
            or any(not isinstance(row, dict) or not isinstance(row.get("bundleIdentifier"), str)
                   or not row["bundleIdentifier"].strip() for row in data["apps"])):
        raise ValueError("invalid inventory")
    return data


def installation_identity(data, bundle):
    matches = [row for row in data["apps"] if row["bundleIdentifier"] == bundle]
    if len(matches) != 1:
        raise ValueError("ambiguous app")
    app = matches[0]
    fields = [app.get(key) for key in ("name", "version", "bundleVersion", "url")]
    if not all(isinstance(value, str) and value.strip() for value in fields):
        raise ValueError("incomplete app")
    return data["deviceIdentifier"], fields


def verify_reviewed_install(device, bundle, current, previous=None):
    """Check the install before building and again immediately before writing."""
    actual = installation_identity(load_inventory(current, device), bundle)
    if previous is not None and installation_identity(load_inventory(previous, device), bundle) != actual:
        raise ValueError("the installation changed during the build")


def install_receipt_matches(document, device, bundle):
    """Confirm that the selected device installed the expected bundle."""
    if (not isinstance(document, dict) or not isinstance(document.get("info"), dict)
            or document["info"].get("outcome") != "success"
            or not isinstance(document.get("result"), dict)):
        return False
    result = document["result"]
    items = result.get("installedApplications")
    return (
        isinstance(device, str) and bool(device.strip()) and result.get("deviceIdentifier") == device
        and isinstance(bundle, str) and bool(bundle.strip())
        and isinstance(items, list) and all(isinstance(item, dict) for item in items)
        and sum(item.get("bundleID") == bundle for item in items) == 1
    )


def recover_omitted_app(device, bundle, previous, current):
    """Recover one missing row by reconciling two new reads of this device.

    The first list after reconnecting can already be incomplete. With an earlier
    review, the installation must still match it. Without one, require a unique
    direct read and the identical app in a fresh full list. The caller must
    classify that entire list again to catch related apps with different IDs.
    """
    before = (installation_identity(load_inventory(previous, device), bundle)
              if previous is not None else None)
    omitted = load_inventory(current, device)
    if any(row["bundleIdentifier"] == bundle for row in omitted["apps"]):
        raise ValueError("the app is already listed")
    direct = current.with_suffix(".direct.json")
    full = current.with_suffix(".full.json")
    read_app_inventory(device, direct, bundle_filter=bundle)
    filtered = load_inventory(direct, device, bundle_filter=bundle)
    observed = installation_identity(filtered, bundle)
    if len(filtered["apps"]) != 1 or (before is not None and observed != before):
        raise ValueError("direct read disagrees with the reviewed install")
    read_app_inventory(device, full)
    if installation_identity(load_inventory(full, device), bundle) != observed:
        raise ValueError("full read disagrees with the direct read")
    full.replace(current)


def local_profiles():
    for folder in ("Developer/Xcode/UserData", "MobileDevice"):
        directory = Path.home() / "Library" / folder / "Provisioning Profiles"
        for path in directory.glob("*.mobileprovision"):
            if path.is_symlink() or not path.is_file():
                continue
            try:
                result = subprocess.run(
                    ["/usr/bin/security", "cms", "-D", "-i", str(path)],
                    capture_output=True, check=True, timeout=6,
                )
                yield plistlib.loads(result.stdout)
            except (OSError, subprocess.SubprocessError, plistlib.InvalidFileException, ValueError):
                continue


def narrow_upgrade_candidates(candidates, profiles, team, bundle):
    """Only a unique match can narrow the selection. Expired profiles prove history only."""
    eligible = set()
    for profile in profiles:
        if not isinstance(profile, dict):
            continue
        entitlements = profile.get("Entitlements")
        teams = profile.get("TeamIdentifier")
        devices = profile.get("ProvisionedDevices")
        if (isinstance(teams, list) and team in teams and isinstance(entitlements, dict)
                and entitlements.get("application-identifier") == f"{team}.{bundle}"
                and isinstance(devices, list)):
            eligible.update(value for value in devices if isinstance(value, str) and value)
    matched = [item for item in candidates if item.get("hardwareUDID") in eligible]
    return matched if len(matched) == 1 else candidates


def installed_version_matches(apps, bundle, info):
    if not isinstance(apps, list) or not isinstance(info, dict):
        return False
    found = [item for item in apps if isinstance(item, dict) and item.get("bundleIdentifier") == bundle]
    return (
        len(found) == 1 and info.get("CFBundleIdentifier") == bundle
        and found[0].get("name") == info.get("CFBundleDisplayName") == "智表"
        and bool(info.get("CFBundleShortVersionString")) and bool(info.get("CFBundleVersion"))
        and found[0].get("version") == info["CFBundleShortVersionString"]
        and found[0].get("bundleVersion") == info["CFBundleVersion"]
    )


def matched_product_metadata(items, phone_id, watch_id):
    if len(items) != 3 or any(not isinstance(item, dict) for item in items):
        return False
    if watch_id != phone_id + ".watchkitapp":
        return False
    phone, watch, embedded = items
    for field in ("CFBundleVersion", "CFBundleShortVersionString"):
        if not phone.get(field) or any(item.get(field) != phone[field] for item in items):
            return False
    if any(item.get("CFBundleDisplayName") != "智表" or item.get("CFBundleName") != "智表"
           or not item.get("CFBundleExecutable") for item in items):
        return False
    return (phone.get("CFBundleIdentifier") == phone_id
            and all(item.get("CFBundleIdentifier") == watch_id
                    and item.get("WKCompanionAppBundleIdentifier") == phone_id
                    for item in (watch, embedded)))
