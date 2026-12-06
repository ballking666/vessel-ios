import Foundation
import Combine

struct TimerSnapshot: Codable, Equatable {
    var active = false
    var containerId: String?
    var containerTitle: String?
    var accumulatedSec = 0
    var startedAtMs: Int64?
    var updatedAt = Date(timeIntervalSince1970: 0)
    var targetDurationSec: Int?
    var involvementModeRaw = "solo"
    var needsSync = false

    var running: Bool { active && startedAtMs != nil }

    func elapsed(at now: Date) -> Int {
        guard let startedAtMs else { return accumulatedSec }
        let delta = max(0, Int64((now.timeIntervalSince1970 * 1000).rounded(.down)) - startedAtMs)
        return accumulatedSec + Int(delta / 1000)
    }

    func remaining(at now: Date) -> Int? { targetDurationSec.map { max(0, $0 - elapsed(at: now)) } }
    func completed(at now: Date) -> Bool { active && remaining(at: now) == 0 }
    func depositMinutes(at now: Date) -> Int { max(1, Int((Double(elapsed(at: now)) / 60).rounded())) }

    var wire: VesselSyncWire.Timer {
        .init(active: active, containerId: containerId, containerTitle: containerTitle,
              accumulatedSec: accumulatedSec, startedAt: startedAtMs, updatedAt: updatedAt)
    }

    static func clock(_ seconds: Int) -> String {
        String(format: "%02lld:%02lld:%02lld", Int64(seconds / 3600), Int64(seconds / 60 % 60), Int64(seconds % 60))
    }
}

@MainActor final class FocusTimerEngine: ObservableObject {
    @Published private(set) var snapshot: TimerSnapshot
    private let defaults: UserDefaults
    private let storageKey = "vessel.focus.timer"
    var onMutation: (() -> Void)?
    var onScheduleChange: ((TimerSnapshot) -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        snapshot = defaults.data(forKey: storageKey).flatMap { try? JSONDecoder().decode(TimerSnapshot.self, from: $0) } ?? TimerSnapshot()
    }

    private func store(_ value: TimerSnapshot) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: storageKey) }
        snapshot = value
    }

    private func commit(_ change: TimerSnapshot, at now: Date) {
        var next = change
        next.updatedAt = max(now, snapshot.updatedAt.addingTimeInterval(0.000001))
        next.needsSync = true
        store(next)
        onScheduleChange?(next)
        onMutation?()
    }

    func start(id: String, title: String, target: Int? = nil, mode: String = "solo", at now: Date = .now) {
        var next = TimerSnapshot()
        next.active = true
        next.containerId = id
        next.containerTitle = title
        next.targetDurationSec = target
        next.involvementModeRaw = mode
        next.startedAtMs = Int64((now.timeIntervalSince1970 * 1000).rounded(.down))
        commit(next, at: now)
    }

    func pause(at now: Date = .now) {
        guard snapshot.running else { return }
        var next = snapshot
        next.accumulatedSec = snapshot.elapsed(at: now)
        next.startedAtMs = nil
        commit(next, at: now)
    }

    func resume(at now: Date = .now) {
        guard snapshot.active, !snapshot.running else { return }
        var next = snapshot
        next.startedAtMs = Int64((now.timeIntervalSince1970 * 1000).rounded(.down))
        commit(next, at: now)
    }

    func setInvolvement(_ mode: String, at now: Date = .now) {
        guard snapshot.active, snapshot.involvementModeRaw != mode else { return }
        var next = snapshot
        next.involvementModeRaw = mode
        commit(next, at: now)
    }

    func reset(at now: Date = .now) { commit(TimerSnapshot(), at: now) }

    func acknowledge(_ version: Date) {
        guard snapshot.needsSync, VesselSyncWire.micros(version) == VesselSyncWire.micros(snapshot.updatedAt) else { return }
        var next = snapshot
        next.needsSync = false
        store(next)
    }

    func apply(_ remote: VesselSyncWire.Timer) {
        guard VesselSyncWire.micros(remote.updatedAt) > VesselSyncWire.micros(snapshot.updatedAt) else { return }
        var next = TimerSnapshot()
        if remote.active, snapshot.active, remote.containerId == snapshot.containerId {
            next.targetDurationSec = snapshot.targetDurationSec
            next.involvementModeRaw = snapshot.involvementModeRaw
        }
        next.active = remote.active
        next.containerId = remote.containerId
        next.containerTitle = remote.containerTitle
        next.accumulatedSec = remote.accumulatedSec
        next.startedAtMs = remote.startedAt
        next.updatedAt = remote.updatedAt
        store(next)
        onScheduleChange?(next)
    }
}
