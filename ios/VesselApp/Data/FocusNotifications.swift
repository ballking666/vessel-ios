import UserNotifications
import Combine

@MainActor final class FocusNotifications: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = FocusNotifications()
    @Published private(set) var status: UNAuthorizationStatus = .notDetermined
    private let center = UNUserNotificationCenter.current()
    private let identifier = "vessel.focus.complete"
    private var task: Task<Void, Never>?
    private var pendingOpen: String?
    var onOpen: ((String) -> Void)? {
        didSet {
            if let id = pendingOpen, let onOpen { pendingOpen = nil; onOpen(id) }
        }
    }

    func activate() { center.delegate = self }

    func refresh() async { status = await center.notificationSettings().authorizationStatus }

    func request() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        await refresh()
    }

    func schedule(_ snapshot: TimerSnapshot) {
        let previous = task
        previous?.cancel()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        if !snapshot.running { center.removeDeliveredNotifications(withIdentifiers: [identifier]) }
        task = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            guard snapshot.running, let target = snapshot.targetDurationSec, !snapshot.completed(at: .now) else { return }
            await refresh()
            if status == .notDetermined, !Task.isCancelled { await request() }
            guard !Task.isCancelled, [.authorized, .provisional, .ephemeral].contains(status),
                  let seconds = snapshot.remaining(at: .now), seconds > 0 else { return }
            let content = UNMutableNotificationContent()
            content.title = "专注时间到"
            content.body = "「\(snapshot.containerTitle ?? "容器")」已完成 \(target / 60) 分钟，点此结算存入容器。"
            content.sound = .default
            content.userInfo = ["container_id": snapshot.containerId ?? ""]
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: Double(seconds), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse) async {
        if response.notification.request.identifier == "vessel.focus.complete",
           let id = response.notification.request.content.userInfo["container_id"] as? String {
            await MainActor.run {
                if let onOpen = self.onOpen { onOpen(id) } else { self.pendingOpen = id }
            }
        }
    }
}
