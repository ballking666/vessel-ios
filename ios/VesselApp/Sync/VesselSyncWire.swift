import Foundation

// Keep null distinct from an omitted mutation (in particular, a paused timer's started_at).
@propertyWrapper struct WireNullable<Value: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    var wrappedValue: Value?
    init(wrappedValue: Value?) { self.wrappedValue = wrappedValue }
    init(from decoder: Decoder) throws {
        let box = try decoder.singleValueContainer()
        wrappedValue = box.decodeNil() ? nil : try box.decode(Value.self)
    }
    func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        if let value = wrappedValue { try box.encode(value) } else { try box.encodeNil() }
    }
}

extension KeyedDecodingContainer {
    func decode<T>(_ type: WireNullable<T>.Type, forKey key: Key) throws -> WireNullable<T> {
        try decodeIfPresent(type, forKey: key) ?? WireNullable(wrappedValue: nil)
    }
}

enum VesselSyncWire {
    static func micros(_ date: Date) -> Int64 { Int64((date.timeIntervalSince1970 * 1_000_000).rounded()) }

    static func timestamp(_ date: Date) -> String {
        let microseconds = micros(date)
        let fraction = (microseconds % 1_000_000 + 1_000_000) % 1_000_000
        let whole = Date(timeIntervalSince1970: Double((microseconds - fraction) / 1_000_000))
        return whole.formatted(.iso8601).dropLast() + String(format: ".%06dZ", Int(fraction))
    }

    private static let instant = try! NSRegularExpression(
        pattern: #"^([0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2})(?:\.([0-9]{1,9}))?(Z|[+-](?:[01][0-9]|2[0-3]):?[0-5][0-9])\z"#
    )

    static func date(_ text: String) -> Date? {
        let raw = text as NSString
        guard (20...35).contains(raw.length),
              let match = instant.firstMatch(in: text, range: NSRange(location: 0, length: raw.length)) else { return nil }
        let wallTime = raw.substring(with: match.range(at: 1)) + "Z"
        // Foundation normalizes invalid dates such as February 30. The Worker rejects them.
        guard let whole = try? Date.ISO8601FormatStyle().parse(wallTime), whole.formatted(.iso8601) == wallTime else { return nil }
        let zone = raw.substring(with: match.range(at: 3))
        var offset = 0
        if zone != "Z" {
            let digits = zone.dropFirst().filter { $0 != ":" }
            guard let hours = Int(digits.prefix(2)), let minutes = Int(digits.suffix(2)) else { return nil }
            offset = (hours * 3600 + minutes * 60) * (zone.hasPrefix("-") ? -1 : 1)
        }
        let subsecond = match.range(at: 2)
        let fraction = subsecond.location == NSNotFound ? 0 : Double("0." + raw.substring(with: subsecond)) ?? 0
        return whole.addingTimeInterval(fraction - Double(offset))
    }

    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var box = encoder.singleValueContainer()
            try box.encode(timestamp(date))
        }
        return try encoder.encode(value)
    }

    static func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let box = try decoder.singleValueContainer()
            let text = try box.decode(String.self)
            guard let value = date(text) else {
                throw DecodingError.dataCorruptedError(in: box, debugDescription: "无效时间戳")
            }
            return value
        }
        return try decoder.decode(type, from: data)
    }

    struct Stage: Codable, Sendable {
        let id, code, title, theme, dateRangeLabel, status: String
        let sortOrder: Int
        let updatedAt: Date
        @WireNullable var deletedAt: Date?
    }

    struct Container: Codable, Sendable {
        let id, stageId: String
        @WireNullable var code: String?
        let title, category, archetype, accent: String
        @WireNullable var softBudgetMinutes: Int?
        @WireNullable var softBudgetCents: Int?
        @WireNullable var deadlineDate: String?
        let deadlineStatus, status: String
        let pinnedOnNow: Bool
        let steps: [String]
        @WireNullable var notesMd: String?
        let sortOrder: Int
        let createdAt, updatedAt: Date
        @WireNullable var deletedAt: Date?
    }

    struct Deposit: Codable, Sendable {
        let id, containerId, kind: String
        let valueInt: Int
        let involvementMode: String
        @WireNullable var sourceTag: String?
        @WireNullable var note: String?
        let occurredAt, createdAt, updatedAt: Date
        @WireNullable var deletedAt: Date?
    }

    struct Check: Codable, Sendable {
        let id, containerId, label: String
        let isVerified: Bool
        @WireNullable var evidenceNote: String?
        @WireNullable var verifiedAt: Date?
        let sortOrder: Int
        let updatedAt: Date
        @WireNullable var deletedAt: Date?
    }

    struct Intel: Codable, Sendable {
        let id: String
        @WireNullable var containerId: String?
        let kind, content: String
        let isResolved: Bool
        @WireNullable var referenceDate: String?
        let createdAt, updatedAt: Date
        @WireNullable var deletedAt: Date?
    }

    struct Timer: Codable, Sendable {
        let active: Bool
        @WireNullable var containerId: String?
        @WireNullable var containerTitle: String?
        let accumulatedSec: Int
        @WireNullable var startedAt: Int64?
        let updatedAt: Date
    }

    struct Tunnel: Decodable, Sendable { let url: String; let updatedAt: String }
    struct Pull: Decodable, Sendable {
        let ok: Bool
        let serverTime: String
        let stages: [Stage]
        let containers: [Container]
        let deposits: [Deposit]
        let capabilityChecks: [Check]
        let intelItems: [Intel]
        let timer: Timer?
        let tutorTunnel: Tunnel?
    }

    struct Push: Encodable, Sendable {
        let stages: [Stage]
        let containers: [Container]
        let deposits: [Deposit]
        let capabilityChecks: [Check]
        let intelItems: [Intel]
        let timer: Timer?

        var isEmpty: Bool {
            stages.isEmpty && containers.isEmpty && deposits.isEmpty &&
                capabilityChecks.isEmpty && intelItems.isEmpty && timer == nil
        }
    }

    struct PushReply: Decodable {
        let ok: Bool
        let accepted: Accepted
    }

    struct Accepted: Decodable {
        let stages, containers, deposits, capabilityChecks, intelItems: [String]
        let timer: Bool
        func covers(_ push: Push) -> Bool {
            Set(stages).isSuperset(of: push.stages.map(\.id)) &&
            Set(containers).isSuperset(of: push.containers.map(\.id)) &&
            Set(deposits).isSuperset(of: push.deposits.map(\.id)) &&
            Set(capabilityChecks).isSuperset(of: push.capabilityChecks.map(\.id)) &&
            Set(intelItems).isSuperset(of: push.intelItems.map(\.id)) && (push.timer == nil || timer)
        }
    }
}

struct VesselSyncConfig: Codable {
    var baseURLString = ""
    var lastSyncCursor: String?
    var lastSyncAt: String?
    var cloudTutorTunnelURL: String?
    var cloudTutorTunnelUpdatedAt: String?
    var manualTutorURL = ""

    mutating func didPull(_ pull: VesselSyncWire.Pull, at now: Date = .now) {
        cloudTutorTunnelURL = pull.tutorTunnel?.url
        cloudTutorTunnelUpdatedAt = pull.tutorTunnel?.updatedAt
        lastSyncCursor = pull.serverTime
        lastSyncAt = VesselSyncWire.timestamp(now)
    }

    var effectiveTutorURL: String? {
        let manual = manualTutorURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return manual.isEmpty ? cloudTutorTunnelURL : manual
    }

    static func webURL(_ text: String) -> URL? {
        guard let parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(),
              ["https", "http"].contains(scheme), let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil else { return nil }
        return parts.url
    }

    var tutorPage: URL? {
        guard let raw = effectiveTutorURL, let url = Self.webURL(raw),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        if parts.path.isEmpty { parts.path = "/" }
        parts.fragment = "tutor"
        return parts.url
    }
}
