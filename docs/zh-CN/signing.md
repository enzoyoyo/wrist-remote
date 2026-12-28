# 私有安装与签名

下载版请先看[安装与验签](../../INSTALL.md)。下文适用于从仓库构建和维护个人签名。

智表使用原生 iPhone + watchOS 伴侣 App，以及独立的 Mac Bridge。源码构建、自动化测试、签名和真机验收是四个不同阶段。

## 设备未连接时

在配置好完整 Xcode、模拟器运行时和项目依赖后运行：

```sh
make verify
```

这会检查敏感信息、测试、依赖漏洞、模拟器交互并构建未签名产物；不会安装到真机。构建成功不等于真机麦克风、触觉或跨网络通信已验收。

## 设备连接后

1. iPhone 和 Apple Watch 解锁，允许开发者模式及系统配对。
2. 在 Xcode 登录自己的 Apple 账号；证书留在本机钥匙串。
3. 运行 `scripts/install-devices.command --dry-run` 做只读检查。
4. 确认目标设备后运行 `make install-devices`。脚本核对 bundle ID、Team 与现有安装身份，原位升级；不会按显示名称删除 App。
5. 用同一句中文测试录音、取消、选择会话和新建独立会话，再验收断连重连与 Tailscale 路径。

免费 Personal Team 的描述文件自签发起 7 天过期，需要重新构建安装；不能承诺永久有效。付费开发者方案仍受证书与描述文件有效期约束。详见 [Apple 开发者账号说明](https://developer.apple.com/help/account/basics/about-your-developer-account)。

受控升级时，如果安装了 `ideviceinstaller`，脚本会只读校验 iPhone 现装 App 的精确签名 Bundle 与 Team，不依赖可能被清理的历史描述文件缓存；身份不匹配仍停止。如果当前 Watch 确认没有旧 App，可显式使用 `scripts/install-devices.command --allow-watch-first-install`，仅允许手表端首次安装，iPhone 原位升级约束和新包设备/签名检查不变。不要为绕过失败而修改 Team 或取消升级约束。

## 日常续签

双击项目根目录的「智表续签.command」。让 iPhone 和手表解锁并靠近 Mac，保留 `Config/Local.xcconfig`。无线连接不稳定时，用数据线连接 iPhone。脚本只升级两台已有安装的设备，不会删除 App、重设配对或修改其他设备。只读检查可用 `./智表续签.command --dry-run`。

多台手机同时可见时，脚本会核对原签名团队、应用标识和描述文件中的设备范围。仍有多个候选时停止。安装后会从两端回读「智表」的名称、版本和构建号，重新签名不会换应用标识。

以终端打印的两份描述文件中较早的到期时间为准。Xcode 可能继续使用尚未过期的描述文件。如果日期没有变化，可在临近到期或到期后再运行。若应用显示已不可用，保留原 App 和数据，重新签名安装。

连接短时中断时，脚本会重新读取同一台设备的状态或应用列表一次。续签时，即使第一次列表漏掉了「智表」，脚本也会按应用标识查询一次，再查一次完整列表。两次必须指向同一台设备、同一个安装位置、名称、版本和构建号。构建前和写入前还会比对原安装。发现副本或信息有变化就停止。

安装只提交一次。先核对设备与应用的安装回执，再从设备上读取实际版本。此时若锁屏或启动失败，可稍后直接打开「智表」。

若系统已经接收安装但无法核对版本，请打开设备查看「智表」是否可用，再运行只读检查。不要删除原安装或更换账号。

## 真机回归

Xcode 的 `WristRemote` 方案下选 `WristRemoteTests/WristDeviceChecks`，手表用 `WristWatchDeviceChecks` 方案的 `WristWatchDeviceTests/WristDeviceChecks`。使用 Debug 配置和已登记的开发设备。测试用内存接收器验证三种手势、滑动取消、断连清空与回执时效，不控制电脑。结束后运行续签入口覆盖为 Release 版。UI 自动点按需要额外的测试运行器名额。不要为测试删除其他应用。

### 只读中转检测

先打开已配对的 Mac 端，保持 iPhone 上安装同版本的 Release 包。再对手表的测试构建额外设置 `SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) WRIST_LIVE_WATCH_CHECK`，只选 `WristWatchDeviceTests/WristWatchLinkTests`。普通测试不会启用此项。

手表通过 WatchConnectivity 请求最新状态和可用设备列表，再将 Mac 返回的回执带回下一次查询。三次返回的回执必须不同，后两次必须带有 Mac 确认。核对手机和 Mac 上的上次手表回执时间。此测试不发送按键、不调用语音，也不把设备名或回执值写入报告。测试完成后在手表上恢复 Release 包。

在真机执行界面测试时，选择 `WristRemoteWatchApp` 方案下的 `WristRemoteWatchUITests/WatchDeviceSmokeTests`。默认仅在「试按按键」中验证单击、双击和长按。加上上述编译条件还会检查前台连接、媒体和触控板之间的切换。测试只检查右键和播放键是否可用，不会点按它们。若系统提示，需要在设备上确认自动化权限。

## LiveContainer 评估

不将 LiveContainer 作为此项目的安装方案。它是在宿主中运行 iOS guest App，并非本项目原生 watchOS 伴侣安装链的替代品。[官方 FAQ](https://livecontainer.github.io/docs/faq) 说明 guest 通常不能使用需要额外 App ID 的扩展；[官方仓库](https://github.com/LiveContainer/LiveContainer) 也提示第三方构建可访问容器内敏感数据。

Apple 的 [WatchConnectivity 示例](https://developer.apple.com/documentation/watchconnectivity/transferring-data-with-watch-connectivity) 要求配置原生目标的签名及伴侣 bundle 标识。基于这些约束，本项目保留原生签名与应用隔离；这里是兼容性与风险评估，不是假称已做过 LiveContainer 真机兼容测试。

不关闭 Gatekeeper，不导出私钥，不上传 Apple 账号或描述文件，不把配对凭据导入第三方容器。
