import SwiftUI
import SwiftData
import UIKit

@main struct VesselApp: App {
    @UIApplicationDelegateAdaptor(VesselAppDelegate.self) private var delegate
    var body: some Scene { WindowGroup { VesselLaunchView().preferredColorScheme(.dark) } }
}

@MainActor private final class VesselAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        FocusNotifications.shared.activate()
        return true
    }
}

@MainActor private struct VesselLaunchView: View {
    @State private var store: ModelContainer?
    @State private var failed = false

    var body: some View {
        Group {
            if let store {
                VesselTabs(context: store.mainContext).modelContainer(store)
            } else if failed {
                ContentUnavailableView {
                    Label("本机存储暂时无法打开", systemImage: "externaldrive")
                } actions: { Button("重试", action: open) }
            } else { ProgressView().onAppear(perform: open) }
        }.tint(VesselTheme.mint)
    }

    private func open() {
        do {
            store = try ModelContainer(for: VesselStage.self, VesselContainer.self, VesselDeposit.self,
                                       VesselCapabilityCheck.self, VesselIntelItem.self)
        } catch { failed = true }
    }
}

struct DepositDraft {
    let container: VesselContainer
    var kind = "time"
    var minutes = 30
    var mode = "solo"
    var timerVersion: Date?
}

enum VesselSheet: Identifiable {
    case settings
    case editor(VesselContainer?)
    case deposit(DepositDraft)

    var id: String {
        switch self {
        case .settings: return "settings"
        case .editor(let row): return "edit-" + (row?.id ?? "new")
        case .deposit(let draft): return "deposit-" + draft.container.id
        }
    }
}

@MainActor final class VesselNavigation: ObservableObject {
    enum Tab { case now, focus, containers, tutor }
    @Published var tab: Tab = .now
    @Published var sheet: VesselSheet?
    @Published var replacement: DepositDraft?
    var replacementTarget: Int?

    func finish(_ row: VesselContainer, timer: FocusTimerEngine) {
        guard row.isVisible, timer.snapshot.active, row.id == timer.snapshot.containerId else { return }
        timer.pause()
        let state = timer.snapshot
        sheet = .deposit(DepositDraft(container: row, minutes: state.depositMinutes(at: .now),
                                     mode: state.involvementModeRaw, timerVersion: state.updatedAt))
        VesselHaptics.shared.play(.finish)
    }

    func start(_ row: VesselContainer, timer: FocusTimerEngine, target: Int? = nil, mode: String = "solo") {
        guard row.isVisible, row.statusRaw == "active" else { return }
        tab = .focus
        if timer.snapshot.active {
            if timer.snapshot.containerId == row.id {
                if !timer.snapshot.running { timer.resume(); VesselHaptics.shared.play(.start) }
                return
            }
            replacementTarget = target
            replacement = DepositDraft(container: row, mode: mode)
            return
        }
        timer.start(id: row.id, title: row.title, target: target, mode: mode)
        VesselHaptics.shared.play(.start)
    }
}

@MainActor private final class VesselServices: ObservableObject {
    let timer: FocusTimerEngine
    let sync: VesselSyncClient
    let notifications = FocusNotifications.shared
    let nav = VesselNavigation()

    init(context: ModelContext) {
        timer = FocusTimerEngine()
        sync = VesselSyncClient(context: context, timer: timer)
        timer.onMutation = { [weak sync] in sync?.schedule() }
        timer.onScheduleChange = { [weak notifications] in notifications?.schedule($0) }
        notifications.onOpen = { [weak nav, weak timer] id in
            nav?.tab = .focus
            guard let timer, timer.snapshot.containerId == id, timer.snapshot.completed(at: .now),
                  let rows = try? context.fetch(FetchDescriptor<VesselContainer>()),
                  let row = rows.first(where: { $0.id == id && $0.isVisible }) else { return }
            nav?.finish(row, timer: timer)
        }
        if timer.snapshot.active, !timer.snapshot.running, let id = timer.snapshot.containerId,
           (try? VesselDeposit.hasSettlement(containerId: id, version: timer.snapshot.updatedAt, in: context)) == true {
            timer.reset()
        } else if timer.snapshot.running {
            notifications.schedule(timer.snapshot)
        }
    }
}

@MainActor private struct VesselTabs: View {
    @StateObject private var services: VesselServices
    @Environment(\.scenePhase) private var scenePhase
    init(context: ModelContext) { _services = StateObject(wrappedValue: VesselServices(context: context)) }

    var body: some View {
        TabContent()
            .environmentObject(services.nav).environmentObject(services.sync)
            .environmentObject(services.timer).environmentObject(services.notifications)
            .foregroundStyle(VesselTheme.ink)
            .task(id: scenePhase) {
                if scenePhase == .active {
                    await services.notifications.refresh()
                    await services.sync.synchronize()
                }
            }
    }
}

@MainActor private struct TabContent: View {
    @EnvironmentObject private var nav: VesselNavigation
    @EnvironmentObject private var timer: FocusTimerEngine
    @EnvironmentObject private var sync: VesselSyncClient
    var body: some View {
        TabView(selection: $nav.tab) {
            NavigationStack { NowView() }
                .tabItem { Label("当前", systemImage: "sun.horizon") }.tag(VesselNavigation.Tab.now)
            NavigationStack { FocusView() }
                .tabItem { Label("计时", systemImage: "timer") }.tag(VesselNavigation.Tab.focus)
            NavigationStack { ContainersView() }
                .tabItem { Label("容器", systemImage: "square.grid.2x2") }.tag(VesselNavigation.Tab.containers)
            NavigationStack { TutorView() }
                .tabItem { Label("家教", systemImage: "book.pages") }.tag(VesselNavigation.Tab.tutor)
        }
        .onChange(of: nav.tab) { _, _ in VesselHaptics.shared.play(.tab) }
        .sheet(item: $nav.sheet) { sheet in
            NavigationStack {
                switch sheet {
                case .settings: SettingsView()
                case .editor(let row): ContainerEditorSheet(container: row)
                case .deposit(let draft): QuickDepositSheet(draft: draft)
                }
            }.preferredColorScheme(.dark)
        }
        .confirmationDialog("替换现有计时？", isPresented: Binding(get: { nav.replacement != nil },
            set: { if !$0 { nav.replacement = nil } }), titleVisibility: .visible, presenting: nav.replacement) { draft in
            Button("重新开始", role: .destructive) {
                guard draft.container.isVisible, draft.container.statusRaw == "active" else { return }
                timer.start(id: draft.container.id, title: draft.container.title, target: nav.replacementTarget, mode: draft.mode)
                VesselHaptics.shared.play(.start)
            }
        } message: { _ in Text("现有计时还未存入容器。") }
        .alert("本机存储", isPresented: Binding(get: { sync.localError != nil && nav.sheet == nil },
            set: { if !$0 { sync.localError = nil } })) { Button("知道了") {} } message: { Text(sync.localError ?? "") }
    }
}
