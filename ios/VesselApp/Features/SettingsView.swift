import SwiftUI
import UserNotifications
import UIKit

@MainActor struct SettingsView: View {
    @EnvironmentObject private var sync: VesselSyncClient
    @EnvironmentObject private var notifications: FocusNotifications
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage(VesselHaptics.preference) private var haptics = true
    @State private var base = ""
    @State private var token = ""
    @State private var manual = ""
    @State private var message: String?
    @State private var testing = false

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Wordmark()
                    HStack {
                        SyncIndicator().padding(.horizontal, 9).padding(.vertical, 5).background(.black.opacity(0.25), in: Capsule())
                        Spacer()
                        Label(sync.config.tutorPage == nil ? "隧道未连接" : "已有隧道地址", systemImage: "network").font(.caption)
                            .padding(.horizontal, 9).padding(.vertical, 5).background(.black.opacity(0.25), in: Capsule())
                    }
                }.padding(.vertical, 5)
            }.listRowBackground(VesselTheme.dusk)
            Section("云端同步") {
                TextField("服务器地址", text: $base).keyboardType(.URL).textContentType(.URL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("访问令牌", text: $token).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .privacySensitive()
                HStack {
                    Button("保存") { if save() { sync.schedule() } }
                    Spacer()
                    Button(testing ? "正在测试" : "测试连接") { test() }.disabled(testing || base.isEmpty || token.isEmpty)
                    Spacer()
                    Button(sync.busy ? "同步中" : "立即同步") {
                        guard save() else { return }
                        Task { await sync.synchronize(); message = sync.issue ?? "同步完成。" }
                    }.disabled(sync.busy || base.isEmpty || token.isEmpty)
                }.buttonStyle(.borderless)
                LabeledContent("上次同步", value: formatted(sync.config.lastSyncAt) ?? "尚未同步")
                if let text = message ?? sync.issue { Text(text).font(.footnote).foregroundStyle(VesselTheme.apricot) }
            }.listRowBackground(VesselTheme.card)
            Section("家教工作台连接") {
                LabeledContent("自动发现", value: sync.config.cloudTutorTunnelURL ?? "暂无地址")
                    .font(.subheadline).textSelection(.enabled)
                if let time = formatted(sync.config.cloudTutorTunnelUpdatedAt) { LabeledContent("地址更新", value: time).font(.caption) }
                TextField("手动覆盖地址（选填）", text: $manual).keyboardType(.URL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("保存地址") { if save() { sync.schedule() } }
                Text("留空即使用电脑发布的地址。").font(.caption).foregroundStyle(VesselTheme.muted)
            }.listRowBackground(VesselTheme.card)
            Section("体验与偏好") {
                Toggle("触感反馈", isOn: $haptics)
                LabeledContent("倒计时通知", value: permissionLabel)
                if notifications.status == .denied {
                    Button("前往系统设置") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                } else if notifications.status == .notDetermined {
                    Button("开启倒计时通知") { Task { await notifications.request() } }
                }
            }.listRowBackground(VesselTheme.card)
            Section("关于") {
                let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
                Text("Vessel v\(version) · 记录每一笔投入。").font(.subheadline)
            }.listRowBackground(VesselTheme.card)
        }.vesselList().navigationTitle("设置").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .task {
                base = sync.config.baseURLString
                manual = sync.config.manualTutorURL
                do { token = try KeychainStore.read() } catch { message = error.localizedDescription }
                await notifications.refresh()
            }
    }

    private var permissionLabel: String {
        switch notifications.status {
        case .notDetermined: return "未询问"
        case .denied: return "已关闭"
        default: return "已开启"
        }
    }
    private func formatted(_ value: String?) -> String? {
        value.flatMap(VesselSyncWire.date)?.formatted(date: .abbreviated, time: .shortened)
    }
    private func save() -> Bool {
        do { try sync.configure(base: base, token: token, manual: manual); message = "已保存。"; return true }
        catch { message = error.localizedDescription; return false }
    }
    private func test() {
        testing = true
        Task {
            defer { testing = false }
            do { try await sync.test(base: base.trimmingCharacters(in: .whitespacesAndNewlines), token: token.trimmingCharacters(in: .whitespacesAndNewlines))
                message = "连接正常。"
            } catch { message = (error as? VesselSyncError)?.localizedDescription ?? "连接失败，请核对地址并检查网络。" }
        }
    }
}
