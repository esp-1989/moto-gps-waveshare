import MotoNavigationCore
import SwiftUI

/// 高德 Web 服务 Key 设置（替代原有的自建 HTTPS 网关配置）。
struct GatewaySettingsView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            GatewaySettingsForm(model: model)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { dismiss() }.disabled(model.isUpdatingGateway)
                    }
                }
        }
        .presentationBackground(Moto.canvas)
        .interactiveDismissDisabled(model.isUpdatingGateway)
    }
}

/// The form itself; pushed from Settings or embedded in the sheet above.
/// Saving dismisses whichever container it is in.
struct GatewaySettingsForm: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var message: String?
    @State private var messageIsPositive = false
    @State private var isChecking = false
    @State private var checkTask: Task<Void, Never>?

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    MotoRowIcon(systemImage: "key.horizontal")
                    Text("高德 Web 服务 Key")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Moto.ink)
                    Text("地点搜索与路线规划直接请求高德 Web 服务，无需部署网关。与 MotoNav 小程序一样，把高德 Key 填在手机端即可。")
                        .font(.subheadline)
                        .foregroundStyle(Moto.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))

            Section {
                TextField("填写高德 Web 服务 Key", text: $address, axis: .vertical)
                    .keyboardType(.ASCIICapable)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                    .accessibilityIdentifier("gateway-address-field")
                    .disabled(model.isUpdatingGateway)
            } header: {
                Text("高德 Key")
            } footer: {
                Text("需要高德开放平台「Web 服务」类型的 Key，推荐同时开启请求域名或签名白名单。")
            }

            Section {
                Button {
                    checkConnection()
                } label: {
                    HStack {
                        Label("测试 Key", systemImage: "antenna.radiowaves.left.and.right")
                        if isChecking { Spacer(); ProgressView() }
                    }
                }
                .disabled(isChecking || model.isUpdatingGateway || address.isEmpty)
                .accessibilityIdentifier("gateway-check-button")
                if let message {
                    Label {
                        Text(message)
                            .accessibilityIdentifier("gateway-status-message")
                    } icon: {
                        Image(systemName: messageIsPositive ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .foregroundStyle(messageIsPositive ? Moto.positive : Moto.caution)
                    }
                    .font(.subheadline)
                    .foregroundStyle(Moto.inkSecondary)
                }
            } footer: {
                Text("连接测试会用一条真实驾车路线验证 Key 是否有效。")
            }

            Section {
                Label("保存后立即生效。更换 Key 会清空当前搜索并暂停地图下载，已下载的地图仍会保留。", systemImage: "arrow.triangle.2.circlepath")
                Label("Key 保存在本机 App 中，搜索与路线请求直接发送到 restapi.amap.com。建议在高德后台限制配额。", systemImage: "lock.shield")
                if model.isNavigationActive {
                    Label("请先结束导航，再更换高德 Key。", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Moto.caution)
                }
            }
            .font(.footnote)
            .foregroundStyle(Moto.inkSecondary)
        }
        .motoCanvas()
        .navigationTitle("高德 Key")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    checkTask?.cancel()
                    isChecking = false
                    Task {
                        do {
                            try await model.saveAMapKey(address)
                            dismiss()
                        } catch {
                            messageIsPositive = false
                            message = error.localizedDescription
                        }
                    }
                }
                .fontWeight(.semibold)
                .disabled(model.isNavigationActive || model.isUpdatingGateway || address.isEmpty)
                .accessibilityIdentifier("gateway-save-button")
            }
        }
        .onAppear { address = AmapDirectConfiguration.resolvedKey() }
        .onChange(of: address) { _, _ in
            checkTask?.cancel()
            isChecking = false
            message = nil
        }
        .onDisappear { checkTask?.cancel() }
    }

    private func checkConnection() {
        checkTask?.cancel()
        message = nil
        let key = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            messageIsPositive = false
            message = "请先填写高德 Web 服务 Key"
            return
        }
        isChecking = true
        checkTask = Task { @MainActor in
            defer { if !Task.isCancelled { isChecking = false } }
            do {
                let provider = AmapDirectRouteProvider(key: key)
                let status = try await provider.verifyKey()
                try Task.checkCancellation()
                messageIsPositive = true
                message = status
            } catch {
                guard !Task.isCancelled else { return }
                messageIsPositive = false
                message = error.localizedDescription
            }
        }
    }
}
