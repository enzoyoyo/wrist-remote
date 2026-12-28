# 智表 0.9.2（29）安装指南

[前往 GitHub Release](https://github.com/enzoyoyo/wrist-remote/releases/latest) · [English](#english)

| 要做什么 | 请选择 |
| --- | --- |
| 在 Mac 上接收控制 | `ZhiBiao-0.9.2-29-macOS-universal.zip`，适用 macOS 13 及以上的 Apple 芯片和 Intel Mac |
| 给 iPhone、iPad、Apple Watch 安装，或自己编译 Mac 端 | `ZhiBiao-0.9.2-29-Xcode.zip`，含完整源码、预生成工程和 `智表.xcworkspace` |
| 验证下载来源和文件内容 | 同一版本的 `SHA256SUMS.txt` 与 `provenance.sigstore.json`，见下方[核验命令](#verify) |

想用手表控制 Mac，需要 Mac 端和手机、手表端配合。只有 Mac 端时，可先熟悉配对界面。GitHub 自动生成的 Source code 压缩包需要自行生成工程。

## Mac

1. 核验下载，解压后把 **智表.app** 拖到「应用程序」并打开。已使用个人开发版的用户请先看下方的升级提示。
2. 此开源构建采用本机临时签名（ad hoc）和强化运行时，没有 Apple Developer ID 签名或公证。macOS 可能会阻止首次打开。仅在已核实来源、确认信任，且提示为无法验证开发者时，按 [Apple 的说明](https://support.apple.com/zh-cn/102445) 到「系统设置 → 隐私与安全性」选择「仍要打开」。如果提示文件损坏、恶意软件或验证失败，请停止，重新核验来源。无需关闭系统安全保护。
3. 在「设备连接」中显示二维码。允许本地网络访问。需要发送快捷键时，在「隐私与安全性 → 辅助功能」中允许当前安装的智表。使用普通听写时才需要语音识别权限。

**也可自行编译。** 用完整 Xcode 26.3 或更新版本打开工程包中的 `智表.xcworkspace`，选 `WristRemoteBridge` 和「我的 Mac」。如需选择签名，选 **Sign to Run Locally**，再按 ⌘R。预生成工程无需 Homebrew、Node.js 或 XcodeGen。

## iPhone、iPad 和 Apple Watch

需要一台 Mac、能支持设备系统的 Xcode（26.3 或更高版本）、iOS/iPadOS 17+ 和 watchOS 10+。如需使用手表，请先将其与 iPhone 配对。安装到 iPad 可单独使用提词器。

1. 用 Xcode 登录自己的 Apple 账号，安装相应平台的 SDK。将设备连接至 Mac，并在设备上按系统提示完成信任和开发者模式设置。
2. 解压 **Xcode.zip**，打开 `智表.xcworkspace`。点左侧的 `WristRemote.xcconfig`，将 `WRISTREMOTE_BUNDLE_PREFIX` 的示例值换成自己独有的反向域名，比如 `org.example.mywatch123` 中使用自己的后缀。只改这一处前缀，两个目标会自动保持相同的伴侣关系。保留这个前缀供以后升级，不要上传本地改动。
3. 打开 `WristRemote` 工程。在 `WristRemote` 和 `WristRemoteWatchApp` 两个目标的 **Signing & Capabilities** 中勾选自动管理签名，选择自己的同一个 Team。Xcode 的 Personal Team 可用于自己的设备，按描述文件有效期重新构建。
4. 选择 `WristRemote` 方案及自己的 iPhone 或 iPad，按 ⌘R。需要手表时再选择 `WristRemoteWatchApp` 与已配对的 Apple Watch，按 ⌘R。首次注册手表时，请等 Xcode 完成设备准备。如手机构建提示手表描述文件缺少设备，先选手表方案和真实手表完成签名，再试手机。
5. 手机与 Mac 连入同一局域网。用 iPhone 相机扫描 Mac 的配对码，核对六位数，在两端确认。先用「试按」熟悉单击、双击、长按，再用「检测连接」确认往返。手表独立直连需在 Mac 上另行批准。

没有通用 IPA。开发签名绑定自己的 Team 和设备，不能复用他人的描述文件。若已有旧安装，请保留原 Team、Bundle ID 和本地配置，按[续签与升级说明](docs/zh-CN/signing.md)操作。公开 Mac 版使用独立标识 `dev.zhibiao.bridge`，与其他标识的开发版不共享配对和设置。先退出旧版并保留备份，不要直接覆盖个人开发版。

<a id="verify"></a>
## 核验下载 / Verify downloads

将同一版本的两个 ZIP、清单和签名包放在同一目录。在该目录使用新版 [GitHub CLI](https://cli.github.com/) 验证来源，再检查文件摘要。只下载一个 ZIP 时可以只对它执行 `gh attestation verify`。来源证明绑定到公开仓库、打包工作流和版本标签，不能替代 Apple 对开发者身份的审核或软件公证。

```sh
gh attestation verify SHA256SUMS.txt \
  --repo enzoyoyo/wrist-remote \
  --signer-workflow enzoyoyo/wrist-remote/.github/workflows/release.yml \
  --source-ref refs/tags/v0.9.2 --deny-self-hosted-runners \
  --bundle provenance.sigstore.json
shasum -a 256 -c SHA256SUMS.txt
```

Mac 解压后可额外运行 `codesign --verify --deep --strict --all-architectures 智表.app`。请勿忽略失败的校验。

<a id="english"></a>
## English

Download the **macOS-universal** ZIP for Apple silicon or Intel (macOS 13+), and the **Xcode** ZIP for the companion apps or a local Mac build. The Xcode ZIP includes source and a ready-to-open workspace. Verify the manifest using the commands above before installing. For a single ZIP, use its filename in place of `SHA256SUMS.txt` with the same `gh attestation verify` flags.

- **Mac.** Drag `智表.app` into Applications. This build uses ad hoc signing with hardened runtime and GitHub build provenance. It has no Apple Developer ID signature or notarization. If macOS cannot verify the developer, only after verifying the download and trusting the source, follow [Apple’s instructions](https://support.apple.com/en-us/102445). Stop if you see a damage or malware alert. Alternatively, open `智表.xcworkspace` in Xcode 26.3 or newer, select `WristRemoteBridge` and My Mac, choose Sign to Run Locally if needed, and press ⌘R.
- **Mobile.** Use an Xcode version supporting your devices, iOS/iPadOS 17+ and watchOS 10+. Sign in to Xcode, install the corresponding SDKs, connect the devices and follow their trust and Developer Mode prompts. In the workspace, change `WRISTREMOTE_BUNDLE_PREFIX` in `WristRemote.xcconfig` to a unique reverse-domain prefix. Use automatic signing and your own same Team for both `WristRemote` and `WristRemoteWatchApp`. Run the first scheme on iPhone or iPad and the second on the paired Watch. Personal provisioning expires and needs renewal. No reusable device IPA is included.
- **Pairing.** Allow local network access. Scan the Mac QR code from the iPhone, compare the six digits and approve on both devices. Direct Watch control requires separate approval. Grant Accessibility on the Mac for keyboard actions.
- **Upgrading.** Keep your existing identifiers and Team. The public Mac bundle identifier is `dev.zhibiao.bridge`. Back up any development installation with a different identifier and quit it first. Expect separate preferences and pairing. See [signing and upgrades](docs/en/signing.md).
