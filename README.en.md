# 智表

智表 is a privacy-first iPhone and Apple Watch remote-control system for macOS, consisting of an Apple Watch app, an iPhone app, and a Mac bridge. The default build is private-only: it supports LAN and an optional iPhone Tailscale route, while public relay operation is disabled.

[中文](README.zh-CN.md) · [Documentation index](docs/en/getting-started.md)

[Latest release](https://github.com/enzoyoyo/wrist-remote/releases/latest) · [Install and verify](INSTALL.md#english)

Choose **macOS-universal** for the Mac or **Xcode** for the companion apps. The Mac build has an ad hoc code signature and GitHub build provenance. It has no Apple Developer ID signature or notarization. Use your own team for iPhone, iPad and Watch.

## 0.9.2 (29)

During wake-up, the Watch shows which connection step is in progress. The initial request allows time for the iPhone to reconnect. An existing route still has a six-second reply timeout.

All three apps use the warm white watch mark with a Z cut through the dial and an orange pivot. The Mac menu bar switches from an outlined watch to a filled one when a device connects. Upgrades with the same bundle ID and signing identity retain pairing and mappings.

The Watch now returns the first valid reply immediately after wake. The iPhone shows the time of the last Watch round trip only when the Mac confirms it. The timestamp records a past exchange and may remain visible after the Watch sleeps. Changing watches or resetting the Mac connection clears it.

Choose 试按 on the phone or 更多 → 试按按键 on Watch to practice without issuing a command. Use 检测连接 on a connected phone to measure the round trip. The Watch target picker refreshes when the phone returns.

For an existing development installation with its original signing configuration, open [智表续签.command](智表续签.command) on the Mac. See [private signing](docs/en/signing.md) for setup and verification.

Start in Devices on the Mac. Follow the next step to scan and confirm pairing on both ends. Close the window to keep the bridge in the menu bar, where you can pause or resume it. ⌘1 through ⌘6 switch panels and ⌘⇧/ opens local help. See [Pairing and reconnecting](docs/en/phone-watch-connection.md).

## Features

- Watch control center with a touchpad, scrolling, media and volume controls, and presentation actions; target and connection status remain visible.
- Separate audio modes for dictation, local AAC recording, and virtual microphone output. The first-party Codex live-dictation experiment is unfinished and disabled. See the [control center guide](docs/en/control-center.md).
- Android / Google TV fixed-key controls and an in-app iPhone/iPad reading session with page navigation, speed control, and mirrored text.
- A 12-button iPhone remote panel sharing all 36 gesture mappings with Apple Watch, plus Mac pairing QR codes and independent phone/Watch connection status.
- Foreground Apple Watch button control directly over LAN with a separate device identity. Phone and Watch may connect together; authenticated action receipts distinguish confirmed execution from unconfirmed requests, which are never replayed after reconnect.
- 12 virtual buttons, each with independent single-click, double-click, and long-press actions: 36 mapping slots in total.
- Keyboard keys and shortcuts, media and volume control, Show Desktop, and app switching.
- Launch any Mac app explicitly selected by the developer; the repository ships no personal app catalog.
- Apple Watch haptics, favorites, spacious controls, and automatic reconnection.
- Watch microphone capture with two isolated paths. Foreground dictation uses the Mac Speech framework and temporary clipboard injection; Codex input uses the signed-in Codex native online transcription service and queues text to the selected task, without macOS dictation permission.
- Optional Codex integration that can browse recent conversations, select an exact destination, create an independent task, and submit held speech, while showing task status, summaries and the latest voice outcome on the home screen.
- LAN-head-start transport plus a Tailscale private-network candidate with no public listener. The private-only build does not support independent public-Internet control.
- Mutual installation identity: the Mac signs each direct handshake with a long-term P-256 identity, the iPhone pins that Mac fingerprint after two-ended confirmation, and the Mac pins the iPhone identity.

## Architecture

```text
Apple Watch
  ├─ foreground LAN buttons: application-encrypted HTTP → Mac Bridge
  ├─ relay / voice: WatchConnectivity → iPhone → Bonjour + encrypted TCP → Mac Bridge
  └─ private WAN: WatchConnectivity → iPhone → Tailscale TCP → Mac Bridge
```

The iPhone can also send remote buttons itself. Watch direct control uses HTTP `60929` on a concrete LAN address, not Tailscale; messages carry identity verification and application-layer encryption, while voice still uses the iPhone relay. See [phone and Watch setup](docs/en/phone-watch-connection.md) for QR pairing, independent Watch approval, and action receipts.

The LAN listener binds to one concrete, non-publicly-routable address on an approved non-tunnel local interface (RFC1918 IPv4, IPv4 link-local, or IPv6 ULA) and refuses to start when none exists. An independent Tailscale listener is off by default; when enabled, it binds only a concrete `utun` address in Tailscale's official ranges on fixed TCP port `60927`. Neither mode opens a public inbound port. `WRISTREMOTE_PRIVATE_ONLY = YES` disables public-relay operation at build configuration, while the reserved `.invalid` URL independently prevents provisioning or requests. Historical public credentials are revoked rather than reused.

## Requirements for building from the repository

- macOS 13+, iOS 17+, and watchOS 10+.
- Full Xcode 26 or newer, including installed iOS and watchOS Simulator runtimes, plus XcodeGen, Swift, Node.js 24+, and npm. The Mac target requires the macOS 26 SDK to compile; runtime availability checks preserve its older supported deployment target. CI uses Xcode 26.3.
- Device installation requires your Apple Developer Team and development-ready iPhone and Apple Watch.
- Private-network fallback requires Tailscale on the paired iPhone and Mac in the same tailnet; the Watch itself does not join the tailnet.
- The private-only build requires no Cloudflare account or public service.

## Ten-minute quick start

Copy this repository's HTTPS or SSH clone URL from GitHub, then run:

```bash
git clone REPLACE_WITH_REPOSITORY_CLONE_URL
cd wrist-remote
make setup
make doctor
make test
```

`make setup` ensures XcodeGen, ripgrep, and Gitleaks are present (using Homebrew when available), creates an ignored `Config/Local.xcconfig` with mode `0600`, generates both Xcode projects from `project.yml`, and installs the relay's locked npm dependencies.

Edit the local configuration:

```xcconfig
WRISTREMOTE_BUNDLE_PREFIX = org.example.wristremote
WRISTREMOTE_DEVELOPMENT_TEAM = REPLACE_WITH_YOUR_TEAM_ID
WRISTREMOTE_PRIVATE_ONLY = YES
WRISTREMOTE_RELAY_BASE_URL = https:/$()/relay.example.invalid
WRISTREMOTE_CODEX_EXECUTABLE_PATH =
```

Replace the Bundle prefix and Team ID with your own values. Never commit this file.

Build and install the Mac bridge:

```bash
make install-mac
```

The default destination is `~/Applications/智表.app`. An upgrade creates a timestamped ZIP of the installed app and verifies the restored signature before an atomic swap. Use `scripts/build-macos.sh --install --no-launch` to leave the app closed. For a reviewed in-place upgrade at another location, run `scripts/build-macos.sh --install --target-app /absolute/path/智表.app`; the target must be an absolute, non-symlinked `.app` whose Bundle ID matches the verified build. If an existing Bridge uses a deliberate legacy Bundle ID, set `WRISTREMOTE_BRIDGE_BUNDLE_IDENTIFIER` in ignored `Config/Local.xcconfig` only after verifying that target. Installation refuses to continue while any `WristRemoteBridge` process is running and never kills it; quit the app normally, then retry. Signing happens only on the developer's Mac; no certificates, Team IDs, provisioning profiles, or pre-signed binaries are stored in the repository.

Install on connected devices:

```bash
make install-devices
```

The installer selects exactly one available iPhone, Apple Watch, and Apple Development identity, then builds, validates provisioning profiles, installs, and launches both apps. It fails closed on ambiguous devices or Teams. An existing installation must follow the [controlled in-place upgrade](docs/en/configuration.md#controlled-iphone-and-watch-in-place-upgrade) with both verified exact mobile Bundle IDs; the gate checks the current Team, historical profiles, and live identity on both devices to avoid a duplicate app or loss of Bundle-derived Keychain state.

Apple login, device trust, Developer Mode, Accessibility, microphone, and speech-recognition permission require user confirmation. Speech Recognition is used only for foreground dictation, not Codex online voice transcription. The scripts do not bypass operating-system security prompts.

## Usage

1. Open the Mac bridge and grant Local Network and Accessibility permissions. Grant Speech Recognition only if foreground dictation is needed.
2. Display the pairing QR code in the Mac bridge and scan it with the iPhone system camera; automatic discovery or pairing-link import is also available. On first use or after upgrading from a release without Mac identity pinning, compare the same six-digit code and approve the connection on both iPhone and Mac. The QR code alone does not authorize a device. The iPhone then pins the Mac identity and the Mac pins the iPhone identity.
3. Configure four favorites and each button's three gestures in the iPhone app, then open the phone remote from its home screen. Phone and Watch share the 12 buttons and 36 mapping slots.
4. Add an app in the Mac button panel. On the phone, choose a button and a gesture. At the top of the action list, select Open Mac App, choose an app and tap Save. For a custom shortcut, search by key name, for example F12, Return or Left, then tap Save. Cancelling either editor keeps the original action.
5. For Watch LAN buttons, enable direct Mac connection by tapping the top-left target on the Watch and opening connection settings and approve its separate pairing code on Mac. Keep the Watch app in the foreground; voice still requires the iPhone relay. See [phone and Watch setup](docs/en/phone-watch-connection.md).
6. The paired iPhone gives LAN a 0.9-second head start. After explicit Tailscale setup, it also starts a candidate to the Mac's official Tailscale IP when LAN is not yet ready; the first-ready route is adopted. The private-only build deliberately does not provide independent cellular-Watch control without a reachable iPhone.

## Optional Tailscale private network

Install Tailscale on the Mac and paired iPhone, join the same tailnet, enable the Mac Bridge's private-network listener, then save the Mac's official Tailscale IPv4 or IPv6 address in the iPhone app. The private-only build rejects DNS names, URLs, ports, credentials, public IPs, and unrelated private IPs. Bonjour receives a 0.9-second head start. If no LAN candidate is ready and adopted by then, the iPhone also starts a Tailscale candidate on fixed TCP port `60927`; the first candidate to become ready is adopted and the other is cancelled. An adopted or connected route is not preempted, and the next reconnect cycle starts LAN-first again. A LAN failure or timeout starts Tailscale immediately.

The private listener is disabled by default and binds only an official Tailscale address on a `utun` interface. 智表's mutual identity verification, two-ended first approval, and application-layer encryption remain mandatory. A later Mac identity change fails closed. Do not use Tailscale Funnel, router port forwarding, a public proxy, or a public listener. Termius may be used separately for SSH diagnostics but is not an app transport.

Read [docs/en/tailscale-private-network.md](docs/en/tailscale-private-network.md) for official-IP validation, VPN On Demand, least-privilege Grants, real-device acceptance, and troubleshooting.

## Public relay is disabled in the private-only build

The tracked configuration and the local example both set `WRISTREMOTE_PRIVATE_ONLY = YES` and retain the `.invalid` relay URL. These are independent gates: changing only the URL cannot enable a public path, and changing only the build flag still leaves provisioning disabled. Relay source remains in the repository for separately reviewed variants, but it is not a runtime option in the default build. Do not use Funnel, port forwarding, or a public proxy as a substitute.

## Optional Codex integration

Select an existing task on Watch, or create an independent task first, then hold to record and release to send. The recording travels through iPhone to Mac; Codex's first-party online service transcribes it using the signed-in account. After checking the destination again, the Bridge queues text to that exact task through local app-server. Internet access is required; macOS Speech and the clipboard are not used. A queue receipt confirms submission, not task completion.

The bridge listens only on `127.0.0.1:60928/codex-hook` and requires a random per-installation Bearer token stored in Keychain. `scripts/codex-notify.sh` retrieves that token and forwards hook JSON from stdin without placing the token in the repository or shell history.

Copy [examples/codex-hooks.json](examples/codex-hooks.json) outside the repository, replace `<REPO_ROOT>` with your clone's absolute path, and merge it into your own hook configuration. Never commit the customized file or overwrite unrelated hooks. See [docs/en/codex-integration.md](docs/en/codex-integration.md).

## Developer commands

| Command | Purpose |
|---|---|
| `make setup` | Prepare tools, local config, Xcode projects, and npm dependencies |
| `make doctor` | Run read-only environment checks |
| `make icons` | Regenerate every app icon from the repository's geometric source |
| `make test` | Run Swift, bridge, and relay tests |
| `make relay-audit` | Audit locked relay dependencies for high-severity vulnerabilities |
| `make test-simulators` | Run iOS units and isolated iPhone, Watch and iPad UI tests |
| `make test-mac-ui` | Run isolated Mac UI tests locally from an Accessibility-authorized terminal |
| `make build` | Build unsigned simulators and macOS, iOS and watchOS Release targets. Verify Watch app embedding |
| `make install-mac` | Locally sign and install the Mac bridge |
| `make install-devices` | Sign and install iPhone/Watch apps with the developer's Team |
| `make deploy-relay` | Relay-development tooling; not operational in a `WRISTREMOTE_PRIVATE_ONLY = YES` build |
| `make security` | Scan paths, credentials, keys, forbidden files, and Git history |
| `make verify` | Run the complete release gate, including dependency audit and Simulator tests |

API examples are in [docs/en/api.md](docs/en/api.md). Contribution instructions are in [CONTRIBUTING.md](CONTRIBUTING.md).

## Security and privacy

- Direct commands, audio, task summaries, and outcomes are encrypted between the paired iPhone and Mac.
- In the private-only build, Tailscale mode accepts only official Tailscale-range IPs on the iPhone and only a concrete Tailscale `utun` address/source on the Mac; the setting is off by default and does not weaken application pairing or encryption.
- The Mac and iPhone long-term P-256 identities, the iPhone's pinned Mac fingerprint, and the Mac's trusted iPhone fingerprints are stored in dedicated, Bundle-derived Keychain services. Each identity is created only when its item is absent; corrupt or unreadable state fails closed instead of silently rotating trust. A Mac-side failure to persist an approved iPhone fingerprint denies the session before it becomes ready.
- Codex hooks are loopback-only, size-limited, timeout-bounded, and Bearer-authenticated.
- Selecting **New task** first performs an independent `thread/start` with no fork or parent, then registers the result as an existing target; recording remains disabled until that exact target is ready.
- Codex voice streams PCM through the live private route and writes an owner-only temporary WAV on the Mac. Codex's first-party online service transcribes it, then local app-server queues text to the exact task. Credentials, transcript, path and audio stay out of Bridge logs and ledgers. Queued does not mean completed; transcription failures explicitly report not sent.
- A transcription failure confirmed to occur before queueing safely releases its submission record, so repeated failures do not exhaust ledger capacity. Queued or uncertain results retain duplicate-submission protection; this does not enable automatic retries or clear historical uncertain records.
- Each continuous-stream packet advances only after the Mac acknowledges acceptance. A disconnect fails closed, deletes the partial recording, and never automatically replays it.
- General dictation briefly uses the macOS clipboard to paste into the foreground app, then conditionally restores the previous clipboard contents.
- Codex completion notifications use generic text and carry no task title, summary, or conversation identifiers.
- When a signed build keeps the relay URL at `.invalid`, all three apps refuse historical public-relay provisioning; the Bridge emits an explicit tombstone and the iPhone and Watch delete the corresponding Keychain item.
- Dedicated Bundle IDs, Keychain services, Bonjour service, ports, preferences, and mappings prevent cross-device configuration writes.

Read [SECURITY.md](SECURITY.md), [PRIVACY.md](PRIVACY.md), and [THREAT_MODEL.md](THREAT_MODEL.md).

## Known boundaries

- CI cannot replace real-device validation of pairing, permissions, haptics, Watch audio, per-packet Mac acknowledgement, VPN wake-up, or LAN-to-Tailscale handoff.
- Tailscale direct mode depends on a reachable paired iPhone. Independent cellular-Watch control is intentionally unavailable in the private-only build.
- Upgrading from a version that did not pin the Mac requires one explicit two-ended pairing. If an intentional Mac reinstall or Keychain reset changes the identity later, use **Forget trusted Mac** in the iPhone app, then compare and approve the new six-digit code on both ends. If the iPhone installation identity itself is intentionally reset through **Reset this iPhone's pairing identity**, the Mac treats it as a new iPhone and must approve it again. Never use either reset to bypass an unexpected identity warning.
- iOS/watchOS apps require each developer's own Apple signing identity; there is no universal installable IPA.
- The Xcode download includes generated projects. Personal signing identities, provisioning profiles and device IPAs are excluded.
- Conversation listing, independent task creation, destination locking, Codex transcription and text delivery, disconnect fail-closed behavior, and receipts still require end-to-end acceptance on the intended Mac, iPhone, and Watch; automated tests do not replace this gate.

## License and trademarks

GPL-3.0-only; see [LICENSE](LICENSE). Apple, Apple Watch, iPhone, macOS, Codex, OpenAI, and Cloudflare are trademarks of their respective owners. This project is not affiliated with or endorsed by them.
