import SwiftUI
import SwiftData

struct MainTabView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @State private var connectivity = ConnectivityMonitor()

    var body: some View {
        TabView {
            DashboardView().tabItem { Label("概览", systemImage: "chart.line.uptrend.xyaxis") }
            HistoryView().tabItem { Label("历史", systemImage: "calendar") }
            InsightsView().tabItem { Label("趋势", systemImage: "waveform.path.ecg") }
            SettingsView().tabItem { Label("我的", systemImage: "person.crop.circle") }
        }
        .tint(MeasureTrailStyle.accent)
        .task(id: connectivity.isOnline) {
            guard connectivity.isOnline else { return }
            await SyncCoordinator.shared.synchronize(context: modelContext)
            await ProfileStore.shared.refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && connectivity.isOnline {
                Task {
                    await SyncCoordinator.shared.synchronize(context: modelContext)
                    await ProfileStore.shared.refresh()
                }
            }
        }
    }
}

private struct SettingsView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @State private var healthKit = HealthKitService.shared
    @State private var showingDeleteConfirmation = false
    @State private var showingHealthKitWriteConfirmation = false
    @State private var accountMessage: String?
    var body: some View {
        NavigationStack {
            List {
                Section("资料") {
                    NavigationLink { ProfileSettingsView() } label: { Label("资料与目标", systemImage: "target") }
                }
                Section("账号") {
                    NavigationLink { AccountCredentialsView() } label: { Label("用户名与密码", systemImage: "person.badge.key") }
                    NavigationLink { PasskeySettingsView() } label: { Label("Passkey", systemImage: "person.badge.key.fill") }
                    NavigationLink { SessionsView() } label: { Label("登录设备", systemImage: "laptopcomputer.and.iphone") }
                }
                Section {
                    if healthKit.hasRequestedReadAuthorization {
                        LabeledContent("读取授权", value: "已请求")
                    } else {
                        Button("连接健康 App") { Task { await healthKit.requestAuthorization() } }
                    }
                    Button("导入健康记录") { Task { await healthKit.synchronize(context: modelContext) } }
                        .disabled(!healthKit.hasRequestedReadAuthorization || healthKit.status == .syncing)
                    Toggle("写入手工记录", isOn: Binding(
                        get: { healthKit.isManualWriteEnabled },
                        set: { enabled in
                            if enabled { showingHealthKitWriteConfirmation = true }
                            else { healthKit.disableManualWrite() }
                        }
                    ))
                    switch healthKit.status {
                    case .requested: EmptyView()
                    case .syncing: Label("正在从 HealthKit 导入记录。", systemImage: "arrow.triangle.2.circlepath").foregroundStyle(.secondary)
                    case .imported(let count): Label(count == 0 ? "未发现可导入的 HealthKit 记录。请确认健康 App 的读取权限。" : "已从 HealthKit 导入 \(count) 天记录。", systemImage: count == 0 ? "info.circle" : "checkmark.circle").foregroundStyle(.secondary)
                    case .denied: Label("权限未授予，手动记录仍可使用。", systemImage: "exclamationmark.circle").foregroundStyle(.secondary)
                    case .unavailable: Label("此设备不支持 HealthKit。", systemImage: "xmark.circle").foregroundStyle(.secondary)
                    case .error(let message): Label(message, systemImage: "exclamationmark.circle").foregroundStyle(.secondary)
                    case .notRequested: EmptyView()
                    }
                } header: { Text("Apple 健康") } footer: {
                    Text("导入体重和腰围，手工记录优先。备注和目标不会写入健康数据，授权可在健康 App 中管理。")
                }
                Section("隐私") { Label("记录会安全上传到量迹账户", systemImage: "lock") }
                Section {
                    Button("退出登录", role: .destructive) { Task { await signOut() } }
                    Button("删除账号", role: .destructive) { showingDeleteConfirmation = true }
                }
                if let accountMessage { Section { Label(accountMessage, systemImage: "exclamationmark.circle").foregroundStyle(.secondary) } }
            }.measureTrailNavigationTitle("我的")
        }
        .alert("永久删除账号？", isPresented: $showingDeleteConfirmation) {
            Button("删除账号", role: .destructive) { Task { await deleteAccount() } }
            Button("取消", role: .cancel) {}
        } message: { Text("所有已上传到量迹账户的记录、会话和本机缓存将被删除，此操作不可恢复。") }
        .alert("写入手工记录到健康 App？", isPresented: $showingHealthKitWriteConfirmation) {
            Button("启用") { Task { await healthKit.enableManualWrite() } }
            Button("取消", role: .cancel) {}
        } message: { Text("启用后，之后保存的手工体重和腰围会写入健康 App。每次编辑会更新量迹创建的对应样本；备注和目标不会写入。") }
    }

    private func deleteAccount() async {
        guard let session = TokenStore().session() else { accountMessage = "本地登录状态已失效。"; return }
        do {
            try await APIClient().deleteAccount(accessToken: session.accessToken)
            try LocalDataCleaner.clear(context: modelContext)
            appModel.signOut()
        } catch { accountMessage = error.localizedDescription }
    }

    private func signOut() async {
        let refreshToken = TokenStore().session()?.refreshToken
        do {
            if try modelContext.fetchCount(FetchDescriptor<PendingMutation>()) > 0 {
                await SyncCoordinator.shared.synchronize(context: modelContext)
                guard try modelContext.fetchCount(FetchDescriptor<PendingMutation>()) == 0 else {
                    accountMessage = "还有未上传或待处理冲突的记录，请完成同步后再退出，避免丢失本机修改。"
                    return
                }
            }
            try LocalDataCleaner.clear(context: modelContext)
            appModel.signOut()
        } catch {
            accountMessage = "无法清理本机数据，请重试退出。"
            return
        }
        if let refreshToken { try? await APIClient().logout(refreshToken: refreshToken) }
    }
}
