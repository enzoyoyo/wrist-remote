# 发布检查表

[English](../en/release-checklist.md)

公开版本只从经过复核的提交构建，分开记录自动化结果、真机验收、开源签名和 Apple 公证状态。任何仓库都不能存放密钥或个人资料。

## 1. 内容范围

- [ ] 仓库只包含 智表 客户端、Bridge、Relay、通用脚本、示例和公开开发文档。
- [ ] 没有迁入原始工作仓库的 `.git` 历史、Bug 记录、研究/计划、内部讨论、对话、过程日志或测试证据。
- [ ] 没有 DerivedData、`.build`、`build`、Generated、Xcode user data、`node_modules`、`.wrangler`、缓存或临时文件。
- [ ] 没有用户照片、真机截图、录音、私有任务或本机诊断包。
- [ ] 生成文件可由 `make setup` / `make build` 重建。

## 2. 脱敏与 secret

- [ ] `make security` 成功。
- [ ] gitleaks 已扫描工作树和全部 Git 历史，结果为零。
- [ ] `git ls-files` 已人工逐项审查。
- [ ] 没有姓名、邮箱、真实域名、IP、账号、设备名、设备 ID、UDID、Team ID 或本机绝对路径。
- [ ] 没有 token、Cookie、API Key、证书、私钥、描述文件、Keychain 导出、`.env`、`.dev.vars` 或生产 xcconfig。
- [ ] 图片和二进制已检查元数据与 strings；不存在 EXIF、路径或签名身份。
- [ ] 示例仅使用明确占位符或 TEST_ONLY 数据，不使用真实格式秘密伪装成示例。
- [ ] Git commit 作者使用批准的组织身份或 noreply 地址。

扫描报告不得复制命中的 secret 内容；只记录相对文件、类别和通过/失败。

## 3. 许可证与来源

- [ ] `LICENSE` 明确为 GPL-3.0-only。
- [ ] 贡献者对全部代码和资产拥有 GPL-3.0-only 授权权利。
- [ ] 没有从来源不明、许可证不兼容或禁止再分发的项目复制内容。
- [ ] `THIRD_PARTY_NOTICES.md` 与锁文件中的直接依赖一致。
- [ ] App Icon 和其他资产的授权记录完整；没有第三方商标素材。
- [ ] 新依赖已完成许可证兼容性和供应链审查。

许可证或 provenance 不明确即停止发布，不能因为仓库暂时 private 而跳过。

## 4. 文档

- [ ] README、SECURITY、PRIVACY、贡献指南及 `docs/zh-CN` / `docs/en` 信息一致。
- [ ] 两种语言文件集、协议版本、命令、限制和风险披露一致。
- [ ] 所有内部链接有效。
- [ ] 安装文档明确 Apple 登录、设备信任、Developer Mode 和权限必须人工确认。
- [ ] 私有版文档明确要求 `WRISTREMOTE_PRIVATE_ONLY = YES`、`.invalid` Relay endpoint、官方范围内的字面 Tailscale IP，且不使用 Funnel、公网 listener 或公网回退；Relay 开发文档明确位于当前产物边界之外。
- [ ] 文档没有真实配置、路径、截图或历史验收陈述。

## 5. 自动化验证

```bash
make doctor
make verify
git status --short
```

`make verify` 包含 Relay 依赖高风险审计以及 iOS/watchOS Simulator 测试；缺少兼容 runtime 时必须失败，不能跳过。

- [ ] Shared Swift tests 通过。
- [ ] Bridge XCTest 通过。
- [ ] 在已获辅助功能权限的终端单独运行 `make test-mac-ui`，检查隔离预览的离线、已连接和深色界面。确认关闭窗口后能从菜单重新打开，取消和确认配对操作均只作用于测试身份。
- [ ] 检查 iOS 真机 Release 产物内嵌 Watch 应用、版本号和构建号。验证 Mac 安装包签名、旧版备份解压与回退。公开分发前另验 Developer ID 签名、公证及 Gatekeeper。
- [ ] Relay typegen、typecheck、Vitest 和高风险 npm audit 通过。
- [ ] iOS/watchOS Simulator 与 macOS 无签名构建通过。
- [ ] CI 从不接收 Apple、Cloudflare、Relay 或 Keychain production secrets。
- [ ] GitHub Actions 使用最小权限，第三方 Action 固定到完整 commit SHA。
- [ ] 工作树只包含预期变更；ignored 文件未被强制加入。

## 6. 真机与运行时验收

- [ ] 新安装可以使用开发者自己的 Team 完成签名、安装和启动。
- [ ] 受控升级使用两个经核实的精确移动端 Bundle ID；`--dry-run` 已确认当前 Team、历史 profile 身份（新构建的 profile 必须未过期） 与两台真机现装身份完全一致，且 Bridge Bundle ID 未随移动端迁移。
- [ ] 首次六位码配对和拒绝流程均正确。
- [ ] 12 键的单击、双击和长按逐项验证。
- [ ] 在小屏手表上试大字、返回、切换设备。断开手机后确认手表直连仍能控制已配对的 Mac，语音则明确提示需要手机。
- [ ] 手机编辑自定义 App 和快捷键时取消不改动旧动作，显式保存后手表显示一致。关闭单击后仍能看到已绑定的双击或长按。
- [ ] 核对提词进度、横屏和镜像。用测试文稿在 Mac、iPad、手表交叉翻页，退出后无残留控制。
- [ ] 用非敏感语音听完一条真实录音，核对末尾和中断清理。用支持的虚拟输出在接收应用中验证实际声音。电视经用户允许配对后再验证音量和方向等按键。
- [ ] 收藏、自定义快捷键和自定义 App profile 同步正确。
- [ ] 震动开关、按下/取消手势与 Reduce Motion 行为正确。
- [ ] 中文普通前台语音完成录音、最终识别，并立即注入当前焦点输入框。
- [ ] 普通语音注入后原剪贴板会在约 450 ms 后恢复；期间若剪贴板被改变，Bridge 保留新内容且不会误覆盖。
- [ ] Codex 会话列表、搜索、目标选择和独立新建任务完整；`thread/start` 不含 parent/fork 关系，结果会成为已有目标，且在此之前语音保持禁用。
- [ ] Codex 按住语音发送 Watch 原始 PCM；Mac 创建仅文件所有者可读写的临时 WAV，使用已登录 Codex 账号进行第一方联网转写，再次校验精确目标，并通过本机 app-server 排入文字。不使用 macOS Speech 或剪贴板；临时音频在处理结束、取消或音频流断线后删除。
- [ ] 同一条实时音频流中，每个包只有收到 Mac ACK 后才推进；ACK 缺失或断线时 fail closed、删除部分音频、绝不自动重放，用户必须重新录音。
- [ ] 同时设置 `WRISTREMOTE_PRIVATE_ONLY = YES` 与 `.invalid` Relay URL 时，Mac、iPhone 和 Watch 删除历史 Relay 凭据；重启以及保留 Keychain 的卸载重装后仍保持撤销，抓包或系统网络状态确认不再请求旧公网端点。
- [ ] LAN 优先、仅官方 IP 的 Tailscale 切换、Mac 离线、断网恢复和 LAN 恢复行为符合文档；DNS、Funnel、公网 IP 和公网回退都会被拒绝。
- [ ] 断网期间的按键和部分语音流不会在恢复后补执行或重放。
- [ ] App 与 Mac 重启后的重连行为已验证。
- [ ] 未读取、覆盖或拦截其他应用和输入设备配置。

自动化、构建、健康检查和代理操作不能代替这些真机结果。未执行的项目必须标记未验收。

## 7. 开源下载包

- [ ] 只从审核后的 Git 提交生成文件。检查预生成工程中没有本地配置、真实签名、用户目录或设备数据。
- [ ] 解压两份 ZIP 后，构建并验证伴侣应用。分别检查 Mac 的两个架构、强化运行时、签名和默认网络配置。
- [ ] 对下载包和校验清单验证 GitHub 来源证明、标签与提交。使用未登录的下载请求复测。
- [ ] 缺少 Developer ID 或公证时，在下载入口注明 ad hoc 签名及其限制，提供本地编译方案。不得宣称已通过 Gatekeeper 或真机验收。
