import Foundation
import SwiftData

protocol VesselRecord: PersistentModel {
    var id: String { get }
    var updatedAt: Date { get set }
    var deletedAt: Date? { get set }
    var needsSync: Bool { get set }
}

extension VesselRecord {
    @MainActor func touch(at date: Date = .now) {
        updatedAt = max(date, updatedAt.addingTimeInterval(0.000001))
        needsSync = true
    }

    @MainActor func tombstone() {
        touch()
        deletedAt = updatedAt
    }
}

@Model final class VesselStage: VesselRecord {
    @Attribute(.unique) var id: String
    var code: String
    var title: String
    var theme: String
    var dateRangeLabel: String
    var statusRaw: String
    var sortOrder: Int
    var updatedAt: Date
    var deletedAt: Date?
    var needsSync: Bool

    init(id: String = UUID().uuidString, title: String = "", code: String = "STAGE 01") {
        self.id = id
        self.code = code
        self.title = title
        theme = "dusk"
        dateRangeLabel = "自定阶段"
        statusRaw = "active"
        sortOrder = 0
        updatedAt = .now
        needsSync = true
    }
}

@Model final class VesselContainer: VesselRecord {
    @Attribute(.unique) var id: String
    var stageId: String
    var code: String?
    var title: String
    var categoryRaw: String
    var archetypeRaw: String
    var accentRaw: String
    var softBudgetMinutes: Int?
    var softBudgetCents: Int?
    var deadlineDate: String?
    var deadlineStatusRaw: String
    var statusRaw: String
    var pinnedOnNow: Bool
    var stepsJSON: String
    var notesMd: String?
    var sortOrder: Int
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
    var needsSync: Bool

    var steps: [String] {
        get { (try? JSONDecoder().decode([String].self, from: Data(stepsJSON.utf8))) ?? [] }
        set { stepsJSON = (try? JSONEncoder().encode(newValue)).map { String(decoding: $0, as: UTF8.self) } ?? "[]" }
    }

    var isHiddenFinancial: Bool { archetypeRaw == "fund" || id == "mac-fund" }
    var isVisible: Bool { !isHiddenFinancial && deletedAt == nil }

    init(id: String = UUID().uuidString, stageId: String = "", title: String = "") {
        self.id = id
        self.stageId = stageId
        self.title = title
        categoryRaw = "interest"
        archetypeRaw = "time"
        accentRaw = "coral"
        deadlineStatusRaw = "none"
        statusRaw = "active"
        pinnedOnNow = false
        stepsJSON = "[]"
        sortOrder = 0
        let now = Date.now
        createdAt = now
        updatedAt = now
        needsSync = true
    }
}

@Model final class VesselDeposit: VesselRecord {
    @Attribute(.unique) var id: String
    var containerId: String
    var kindRaw: String
    var valueInt: Int
    var involvementModeRaw: String
    var sourceTag: String?
    var note: String?
    var occurredAt: Date
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
    var needsSync: Bool

    init(id: String = UUID().uuidString, containerId: String = "", kind: String = "time",
         value: Int = 1, mode: String = "solo", at date: Date = .now) {
        self.id = id
        self.containerId = containerId
        kindRaw = kind
        valueInt = value
        involvementModeRaw = mode
        occurredAt = date
        createdAt = date
        updatedAt = date
        needsSync = true
    }
}

extension VesselDeposit {
    static func settlementId(containerId: String, version: Date) -> String {
        "focus-\(containerId)-\(VesselSyncWire.micros(version))"
    }

    @MainActor static func hasSettlement(containerId: String, version: Date, in context: ModelContext) throws -> Bool {
        let key = settlementId(containerId: containerId, version: version)
        let query = FetchDescriptor<VesselDeposit>(predicate: #Predicate { $0.id == key })
        return try context.fetchCount(query) > 0
    }
}

@Model final class VesselCapabilityCheck: VesselRecord {
    @Attribute(.unique) var id: String
    var containerId: String
    var label: String
    var isVerified: Bool
    var evidenceNote: String?
    var verifiedAt: Date?
    var sortOrder: Int
    var updatedAt: Date
    var deletedAt: Date?
    var needsSync: Bool

    init(id: String = UUID().uuidString, containerId: String = "", label: String = "") {
        self.id = id
        self.containerId = containerId
        self.label = label
        isVerified = false
        sortOrder = 0
        updatedAt = .now
        needsSync = true
    }
}

@Model final class VesselIntelItem: VesselRecord {
    @Attribute(.unique) var id: String
    var containerId: String?
    var kindRaw: String
    var content: String
    var isResolved: Bool
    var referenceDate: String?
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
    var needsSync: Bool

    init(id: String = UUID().uuidString, containerId: String? = nil, content: String = "") {
        self.id = id
        self.containerId = containerId
        self.content = content
        kindRaw = "reference_note"
        isResolved = false
        let now = Date.now
        createdAt = now
        updatedAt = now
        needsSync = true
    }
}
