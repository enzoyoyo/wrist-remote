# Private installation and signing

For release downloads, see [Install and verify](../../INSTALL.md#english). The guide below covers repository builds and private signing.

智表 uses a native iPhone/watchOS companion pair and an independent Mac Bridge. Build, automated checks, signing, and physical-device acceptance are separate gates.

## Before connecting devices

With full Xcode, simulator runtimes, and dependencies configured:

```sh
make verify
```

This checks repository privacy, tests, dependencies, simulator interaction, and unsigned builds. It does not install on physical devices. Passing does not validate physical microphones, haptics, or off-LAN connectivity.

## When devices are available

1. Unlock the iPhone and Watch; enable Developer Mode and approve system pairing.
2. Sign in to Xcode with your own Apple account. Keep certificates in the local keychain.
3. Run `scripts/install-devices.command --dry-run` for read-only preflight.
4. Confirm the intended targets, then run `make install-devices`. The script validates bundle IDs, Team, and existing installation identity before upgrading in place. It never deletes apps by display name.
5. Validate Chinese audio, cancellation, destination selection, independent task creation, reconnects, and the private Tailscale path on actual devices.

Free Personal Team provisioning profiles expire seven days after issuance and require rebuilding/reinstalling. Paid signing is also subject to certificate and profile expiry. See [Apple's account guide](https://developer.apple.com/help/account/basics/about-your-developer-account).

For controlled upgrades, when `ideviceinstaller` is available, the installer reads the iPhone app's exact signed bundle and Team identity directly. This avoids depending on historical provisioning caches that Xcode may remove; mismatches still stop installation. If the selected Watch has no existing app, explicitly use `scripts/install-devices.command --allow-watch-first-install` to allow only its first installation. The iPhone upgrade gate and all new-build signature/device checks remain active. Never change the Team or disable upgrade requirements to bypass a failure.

## LiveContainer assessment

LiveContainer is not the supported installation route for this project. It runs iOS guests inside a host rather than replacing the native watchOS companion installation chain. Its [FAQ](https://livecontainer.github.io/docs/faq) notes that guests generally cannot use extensions requiring additional App IDs. The [official repository](https://github.com/LiveContainer/LiveContainer) warns about sensitive guest data access by third-party builds.

Apple's [WatchConnectivity sample](https://developer.apple.com/documentation/watchconnectivity/transferring-data-with-watch-connectivity) requires native target signing and companion bundle identity configuration. Based on these constraints, this project retains native signing and isolation. This is a compatibility/risk assessment, not a claim of LiveContainer device testing.

Never disable Gatekeeper, export signing private keys, upload Apple credentials/profiles, or import pairing credentials into a third-party container.


## Renew and verify an existing install

Open `智表续签.command` on the Mac with both devices nearby and unlocked. Keep the original ignored signing configuration. Use `./智表续签.command --dry-run` for preflight alone. A controlled upgrade can match a single physical device using the original app and team provisioning history. Ambiguous identities stop the installer. After installation the script compares the name, version and build on each device with the signed Release product.

Use the earlier of the two reported expiration times. Xcode can reuse a still-valid profile. If its date stays the same, run renewal again near or after expiry. Keep the old app installed.

A brief connection loss allows one more read of the same device. If any renewal inventory omits the app, even on the first check, the installer queries the bundle identifier and then reads a fresh full inventory. Both must agree on the device, installation URL, name, version and build. The installer also checks that the original installation has stayed the same during the build. Duplicates or conflicting results stop the upgrade.

The installer sends each install request once. It checks the device and bundle in the receipt and reads the installed version back. If launch fails after verification, open the app on the device later. If confirmation is missing, use the read-only preflight before retrying.

In Debug, use scheme `WristRemote` with `WristRemoteTests/WristDeviceChecks`, or scheme `WristWatchDeviceChecks` with `WristWatchDeviceTests/WristDeviceChecks`. These hosted tests use an in-memory receiver and no external actions. Reinstall the Release products afterwards. UI runners require separate app capacity.

### Optional live relay check

With a paired Mac running and the matching iPhone Release build installed, set `SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) WRIST_LIVE_WATCH_CHECK` for the Watch test build. Select only `WristWatchDeviceTests/WristWatchLinkTests` in `WristWatchDeviceChecks`. The test requests current status and three target lists. The three receipts must be distinct. The last two must include confirmation from the Mac. Check the resulting times on the phone and Mac. It sends no control or audio input. Restore the Release app after testing. Ordinary tests keep this check off.

For physical UI testing, select `WristRemoteWatchUITests/WatchDeviceSmokeTests` under `WristRemoteWatchApp`. By default it checks single tap, double tap and hold on the local practice pad. The same opt-in flag adds a foreground connection check and switches between Media and Touchpad. It checks that secondary click and playback are enabled without triggering them. Confirm the automation prompt on the device if shown.
