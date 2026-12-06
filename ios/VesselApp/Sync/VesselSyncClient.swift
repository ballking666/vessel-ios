import Foundation
import Combine
import SwiftData

private final class SyncRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum VesselSyncError: LocalizedError {
    case address, credentials, reply, http(Int)
    var errorDescription: String? {
        switch self {
        case .address: return "请填写完整的服务器地址。"
        case .credentials: return "请先填写服务器地址和令牌。"
        case .reply: return "服务器返回的数据无法识别。"
        case .http(401), .http(403): return "令牌未获授权，请在设置里核对。"
        case .http(let code): return "服务器暂时无法同步（\(code)）。"
        }
    }
}

@MainActor final class VesselSyncClient: ObservableObject {
    @Published private(set) var config: VesselSyncConfig
    @Published private(set) var busy = false
    @Published private(set) var issue: String?
    @Published var localError: String?
    private let context: ModelContext
    private let timer: FocusTimerEngine
    private let defaults: UserDefaults
    private let configKey = "vessel.sync.config"
    private let session = URLSession(configuration: .ephemeral, delegate: SyncRedirectDelegate(), delegateQueue: nil)
    private var generation = UUID()
    private var debounce: Task<Void, Never>?
    private var pendingSync = false
    private var pendingPull = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(context: ModelContext, timer: FocusTimerEngine, defaults: UserDefaults = .standard) {
        self.context = context
        self.timer = timer
        self.defaults = defaults
        config = defaults.data(forKey: configKey).flatMap { try? JSONDecoder().decode(VesselSyncConfig.self, from: $0) } ?? VesselSyncConfig()
    }

    var status: String {
        if busy { return "同步中" }
        if config.baseURLString.isEmpty { return "本地" }
        if issue != nil { return "待同步" }
        return config.lastSyncAt == nil ? "待连接" : "已同步"
    }

    func configure(base: String, token: String, manual: String) throws {
        let base = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let manual = manual.trimmingCharacters(in: .whitespacesAndNewlines)
        if !base.isEmpty { _ = try Self.baseURL(base) }
        guard manual.isEmpty || VesselSyncConfig.webURL(manual) != nil else { throw VesselSyncError.address }
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let changed = try KeychainStore.read() != token || config.baseURLString != base
        try KeychainStore.write(token)
        if changed {
            generation = UUID()
            config.lastSyncCursor = nil
            config.lastSyncAt = nil
            config.cloudTutorTunnelURL = nil
            config.cloudTutorTunnelUpdatedAt = nil
            issue = nil
        }
        config.baseURLString = base
        config.manualTutorURL = manual
        persistConfig()
    }

    private func persistConfig() {
        if let data = try? JSONEncoder().encode(config) { defaults.set(data, forKey: configKey) }
    }

    // All local writes complete before a network task is scheduled.
    @discardableResult func saveLocal(_ changes: (ModelContext) throws -> Void) -> Bool {
        do {
            try changes(context)
            try context.save()
            localError = nil
            schedule()
            return true
        } catch {
            context.rollback()
            localError = "未能保存到本机，请重试。"
            return false
        }
    }

    func schedule() {
        guard !config.baseURLString.isEmpty else { return }
        debounce?.cancel()
        debounce = Task {
            do { try await Task.sleep(nanoseconds: 600_000_000) } catch { return }
            debounce = nil
            await synchronize()
        }
    }

    private static func baseURL(_ address: String) throws -> URL {
        guard let url = VesselSyncConfig.webURL(address), url.query == nil, url.fragment == nil else { throw VesselSyncError.address }
        return url
    }

    private func request(_ path: String, base: URL, token: String, cursor: String? = nil, body: Data? = nil) async throws -> Data {
        guard var parts = URLComponents(url: base.appendingPathComponent("api/vessel/" + path), resolvingAgainstBaseURL: false) else {
            throw VesselSyncError.address
        }
        if let cursor { parts.queryItems = [URLQueryItem(name: "since", value: cursor)] }
        guard let url = parts.url else { throw VesselSyncError.address }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.httpMethod = body == nil ? "GET" : "POST"
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw VesselSyncError.reply }
        guard (200..<300).contains(http.statusCode) else { throw VesselSyncError.http(http.statusCode) }
        return data
    }

    func test(base: String, token: String) async throws {
        struct Health: Decodable { let ok: Bool; let serverTime, schema: String }
        guard !token.isEmpty else { throw VesselSyncError.credentials }
        let data = try await request("health", base: Self.baseURL(base), token: token)
        let health = try VesselSyncWire.decode(Health.self, data)
        guard health.ok, health.schema == "vessel-v1", VesselSyncWire.date(health.serverTime) != nil else { throw VesselSyncError.reply }
    }

    func synchronize(pullOnly: Bool = false) async {
        guard !config.baseURLString.isEmpty else { return }
        if pullOnly { pendingPull = true } else { pendingSync = true }
        if busy {
            await withCheckedContinuation { waiters.append($0) }
            return
        }
        busy = true
        defer {
            busy = false
            for waiter in waiters { waiter.resume() }
            waiters.removeAll()
        }
        while pendingPull || pendingSync {
            let onlyPull = pendingPull
            if onlyPull { pendingPull = false } else { pendingSync = false }
            let connection = generation
            do {
                try await exchange(pullOnly: onlyPull, connection: connection)
                if connection == generation { issue = nil }
            } catch {
                if connection == generation {
                    issue = (error as? VesselSyncError)?.localizedDescription ?? "同步未完成，改动已保存在本机。"
                }
            }
        }
    }

    private func exchange(pullOnly: Bool, connection: UUID) async throws {
        let base = try Self.baseURL(config.baseURLString)
        let token = try KeychainStore.read()
        guard !token.isEmpty else { throw VesselSyncError.credentials }
        let timerVersion = timer.snapshot.needsSync ? timer.snapshot.wire : nil
        let changes = pullOnly ? nil : try VesselSyncStore.pending(context, timer: timerVersion)
        var ack: VesselSyncWire.Accepted?
        var cursor = config.lastSyncCursor
        if let changes, !changes.isEmpty {
            let body = try await Task.detached(priority: .utility) { try VesselSyncWire.encode(changes) }.value
            guard connection == generation else { return }
            let data = try await request("sync/push", base: base, token: token, body: body)
            let reply = try VesselSyncWire.decode(VesselSyncWire.PushReply.self, data)
            guard reply.ok else { throw VesselSyncError.reply }
            ack = reply.accepted
            if !reply.accepted.covers(changes) { cursor = nil }
        }
        guard connection == generation else { return }
        let data = try await request("sync/pull", base: base, token: token, cursor: cursor)
        let pull = try await Task.detached(priority: .utility) { try VesselSyncWire.decode(VesselSyncWire.Pull.self, data) }.value
        guard pull.ok, VesselSyncWire.date(pull.serverTime) != nil else { throw VesselSyncError.reply }
        guard connection == generation else { return }
        try VesselSyncStore.apply(pull, sent: changes, ack: ack, into: context)
        if let sent = changes?.timer, ack?.timer == true { timer.acknowledge(sent.updatedAt) }
        if let remote = pull.timer { timer.apply(remote) }
        config.didPull(pull)
        persistConfig()
    }
}
