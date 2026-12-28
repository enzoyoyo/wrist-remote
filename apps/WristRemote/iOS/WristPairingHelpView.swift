import SwiftUI

struct WristPairingHelpView: View {
    @ObservedObject var connection: WristBridgeConnection
    @Environment(\.dismiss) private var dismiss
    @State private var link = ""
    @State private var inputError: String?
    @FocusState private var isLinkFocused: Bool

    var body: some View {
        Form {
            Section {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: "desktopcomputer").foregroundStyle(.tint).accessibilityHidden(true)
                    Text("点 Mac 菜单栏的「智表」图标，选「配对 iPhone 或 iPad…」。")
                        .accessibilityIdentifier("pairing-mac-menu")
                }
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: "qrcode.viewfinder").foregroundStyle(.tint).accessibilityHidden(true)
                    Text("用系统相机扫码，打开「智表」。确认两端的六位数字一致后再允许连接。")
                }
            } header: {
                Text("扫码连接")
            } footer: {
                Text("请连接同一局域网。已配对的设备通常会自动重连。")
            }
            Section {
                HStack(spacing: 4) {
                    TextField("wristremote://pair?…", text: $link)
                        .textContentType(.URL)
                        .submitLabel(.go)
                        .onSubmit(connect)
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 44)
                        .accessibilityLabel("配对链接")
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($isLinkFocused)
                        .accessibilityIdentifier("pairing-link-input")
                    if !link.isEmpty {
                        Button {
                            link = ""
                            isLinkFocused = true
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("清空配对链接")
                        .accessibilityIdentifier("pairing-link-clear")
                    }
                }
                Button("从链接连接", action: connect)
                    .disabled(link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("pairing-link-connect")
                if let error = inputError {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(.red).accessibilityHidden(true)
                        Text(error).accessibilityIdentifier("link-validation-error")
                    }
                    .font(.callout)
                }
            } header: {
                Text("也可粘贴 Mac 的配对链接")
            } footer: {
                Text("链接只包含 Mac 私有地址和公开身份，不含密码或密钥。未通过身份验证前不会传递遥控配置。")
            }
        }
        .navigationTitle("连接 Mac")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            if isLinkFocused {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { isLinkFocused = false }
                        .accessibilityIdentifier("pairing-end-editing")
                }
            }
        }
        .onChange(of: link) { _, _ in inputError = nil }
    }

    private func connect() {
        let value = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        isLinkFocused = false
        let invalid = WristPairingLinkError.invalidLink.localizedDescription
        guard value.utf8.count <= 4096, let url = URL(string: value) else {
            inputError = invalid
            return
        }
        if connection.importPairingLink(url) {
            dismiss()
        } else {
            inputError = connection.pairingLinkError ?? invalid
        }
    }
}
