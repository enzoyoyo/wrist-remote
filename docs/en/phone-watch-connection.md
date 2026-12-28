# Connect a phone and Watch

[简体中文](../zh-CN/phone-watch-connection.md)

This guide covers 0.9.2 (29). Install matching builds on the Mac, iPhone, iPad and Watch you plan to use. A Mac upgrade leaves the other devices unchanged.

## First connection

1. Connect the Mac and iPhone to the same LAN. Open 智表 on the Mac and allow local network access.
2. Click the 智表 menu bar icon on the Mac and choose “配对 iPhone 或 iPad…”. If paused, choose 恢复连接 first. On first use, 显示配对码 is also available in 设备连接. Scan the code with the iPhone Camera to open 智表, or open the app directly for automatic discovery.
3. To use a link, choose 复制配对链接 on the Mac. On the phone, open 扫码或从链接连接, paste the complete link and tap 从链接连接. Use the clear button at the right of the field to replace an incomplete link. The link includes a local address and public identity. Share it only with your devices.
4. Compare the six digits on both devices and approve on both. Reject unexpected requests and mismatches. Scanning the QR code alone grants no access.
5. Look for the phone by name on the Mac. Grant Accessibility access for computer control. Edit actions in 按键与手感 on the phone, then open the phone remote.
6. Open the paired iPhone app to sync the Watch configuration. On Watch, tap the target in the upper left, open 连接设置 and enable 直接连接 Mac. Compare the Watch code with the separate request on the Mac.

A listening service can accept connections. Look for a named connected device to confirm a session. The Mac lists companion clients and direct Watch clients separately. When Watch uses its paired phone, only the phone may appear on the Mac.

## Practice and recovery

Choose 试按 on the phone, or 更多 → 试按按键 on Watch. Try a tap, double tap and a hold of about 0.6 seconds. The practice view sends no commands. Tap 检测连接 to measure a round trip to the paired Mac.

On the phone, 检测连接 measures the iPhone-to-Mac connection. The Watch row separately shows 上次与 Mac 往返 after a confirmed exchange across all three devices. The time is cleared when the phone disconnects from the Mac or changes watches. A direct Watch connection is shown on the Mac.

When the Watch picker is empty, open 智表 on the paired phone. The picker refreshes while visible and has a 重新查找 button. A previous relay receipt on the Mac indicates a past exchange. Only 已直连 indicates a direct connection. Unlock and reopen the apps if the operating system suspends the route.

## Everyday use

- Use ⌘1 through ⌘6 for devices, buttons, audio, reading, TV and settings. ⌘R refreshes status, ⌘, opens settings and ⌘⇧/ opens help.
- Closing the window keeps the bridge running. Reopen it from the menu bar. Pause disconnects devices for the current run and can be reversed. Quitting stops the bridge.
- In a private build, Settings offers a confirmation to revoke all device access. This pauses connections and preserves recordings and button mappings. Pair the devices again after resuming. Use Pause for a temporary break.
- The Mac mapping grid previews single, double and long presses for 12 buttons. Previewing an action on the Mac sends no input. The enabled count excludes disabled gestures. Check the remote for an acknowledgement.
- Interrupted, stale and unconfirmed commands are never replayed after reconnect. Check the result on the target before repeating an unconfirmed action.
- Keep the iPhone relay open for Watch dictation, recordings and wireless microphone mode. See [Control center](control-center.md) for the other modes.

- Changes to custom applications and shortcuts take effect after saving on the phone. If the Mac fails to confirm a profile, retry sync to send the current settings without replaying button presses. A removed app shows the affected key and gesture. Choose a different action or disable that binding.

## Transport

The phone and tablet use TCP 60927. You can opt in to the private iPhone Tailscale path. Direct Watch control uses foreground LAN HTTP requests to port 60929 at `/v1/bridge`. It does not use the Tailscale listener. The task hook listens on loopback port 60928. The private build leaves the public relay off.

The Watch authenticates the Mac and protects messages at the application layer. Watch has its own identity and receives direct connection settings through an authenticated phone session. The QR code carries no private key or approval token.

## Troubleshooting

- **No QR code** — Check whether the Mac is paused or offline. Refresh its status. Guest networks can isolate devices.
- **Link does not open** — Install a phone build registered for the `wristremote` scheme. Paste the link into the pairing view to see validation feedback.
- **Missing Watch settings** — Connect the paired iPhone to the Mac, sync the mappings and reopen Watch connection settings. Repeat this after a change of address.
- **Identity mismatch** — Reject the request. Use Pairing management on the phone only after confirming a Mac replacement.
- **Watch installation fails** — Unlock both devices, wear the watch and check Developer Mode and development connectivity. Physical pairing and system permissions need a separate device check.
