import Foundation
import SwiftData

protocol VesselWireRow {
    associatedtype Record: VesselRecord
    var id: String { get }
    var updatedAt: Date { get }
    var deletedAt: Date? { get }
    @MainActor init(_ row: Record)
    @MainActor func makeRecord() -> Record
    @MainActor func writeFields(to row: Record)
}

extension VesselSyncWire.Stage: VesselWireRow {
    init(_ r: VesselStage) {
        self.init(id: r.id, code: r.code, title: r.title, theme: r.theme, dateRangeLabel: r.dateRangeLabel,
                  status: r.statusRaw, sortOrder: r.sortOrder, updatedAt: r.updatedAt, deletedAt: r.deletedAt)
    }
    func makeRecord() -> VesselStage { VesselStage(id: id) }
    func writeFields(to r: VesselStage) {
        r.code = code; r.title = title; r.theme = theme; r.dateRangeLabel = dateRangeLabel
        r.statusRaw = status; r.sortOrder = sortOrder
    }
}

extension VesselSyncWire.Container: VesselWireRow {
    init(_ r: VesselContainer) {
        self.init(id: r.id, stageId: r.stageId, code: r.code, title: r.title, category: r.categoryRaw,
                  archetype: r.archetypeRaw, accent: r.accentRaw, softBudgetMinutes: r.softBudgetMinutes,
                  softBudgetCents: r.softBudgetCents, deadlineDate: r.deadlineDate, deadlineStatus: r.deadlineStatusRaw,
                  status: r.statusRaw, pinnedOnNow: r.pinnedOnNow, steps: r.steps, notesMd: r.notesMd,
                  sortOrder: r.sortOrder, createdAt: r.createdAt, updatedAt: r.updatedAt, deletedAt: r.deletedAt)
    }
    func makeRecord() -> VesselContainer { VesselContainer(id: id) }
    func writeFields(to r: VesselContainer) {
        r.stageId = stageId; r.code = code; r.title = title; r.categoryRaw = category
        r.archetypeRaw = archetype; r.accentRaw = accent; r.softBudgetMinutes = softBudgetMinutes
        r.softBudgetCents = softBudgetCents; r.deadlineDate = deadlineDate; r.deadlineStatusRaw = deadlineStatus
        r.statusRaw = status; r.pinnedOnNow = pinnedOnNow; r.steps = steps; r.notesMd = notesMd
        r.sortOrder = sortOrder; r.createdAt = createdAt
    }
}

extension VesselSyncWire.Deposit: VesselWireRow {
    init(_ r: VesselDeposit) {
        self.init(id: r.id, containerId: r.containerId, kind: r.kindRaw, valueInt: r.valueInt,
                  involvementMode: r.involvementModeRaw, sourceTag: r.sourceTag, note: r.note,
                  occurredAt: r.occurredAt, createdAt: r.createdAt, updatedAt: r.updatedAt, deletedAt: r.deletedAt)
    }
    func makeRecord() -> VesselDeposit { VesselDeposit(id: id) }
    func writeFields(to r: VesselDeposit) {
        r.containerId = containerId; r.kindRaw = kind; r.valueInt = valueInt; r.involvementModeRaw = involvementMode
        r.sourceTag = sourceTag; r.note = note; r.occurredAt = occurredAt; r.createdAt = createdAt
    }
}

extension VesselSyncWire.Check: VesselWireRow {
    init(_ r: VesselCapabilityCheck) {
        self.init(id: r.id, containerId: r.containerId, label: r.label, isVerified: r.isVerified,
                  evidenceNote: r.evidenceNote, verifiedAt: r.verifiedAt, sortOrder: r.sortOrder,
                  updatedAt: r.updatedAt, deletedAt: r.deletedAt)
    }
    func makeRecord() -> VesselCapabilityCheck { VesselCapabilityCheck(id: id) }
    func writeFields(to r: VesselCapabilityCheck) {
        r.containerId = containerId; r.label = label; r.isVerified = isVerified
        r.evidenceNote = evidenceNote; r.verifiedAt = verifiedAt; r.sortOrder = sortOrder
    }
}

extension VesselSyncWire.Intel: VesselWireRow {
    init(_ r: VesselIntelItem) {
        self.init(id: r.id, containerId: r.containerId, kind: r.kindRaw, content: r.content,
                  isResolved: r.isResolved, referenceDate: r.referenceDate, createdAt: r.createdAt,
                  updatedAt: r.updatedAt, deletedAt: r.deletedAt)
    }
    func makeRecord() -> VesselIntelItem { VesselIntelItem(id: id) }
    func writeFields(to r: VesselIntelItem) {
        r.containerId = containerId; r.kindRaw = kind; r.content = content; r.isResolved = isResolved
        r.referenceDate = referenceDate; r.createdAt = createdAt
    }
}

@MainActor enum VesselSyncStore {
    static func pending(_ context: ModelContext, timer: VesselSyncWire.Timer?) throws -> VesselSyncWire.Push {
        func rows<R: VesselWireRow>(_ type: R.Type, _ dirty: Predicate<R.Record>) throws -> [R] {
            try context.fetch(FetchDescriptor<R.Record>(predicate: dirty)).map { R($0) }
        }
        return try VesselSyncWire.Push(
            stages: rows(VesselSyncWire.Stage.self, #Predicate<VesselStage> { $0.needsSync }),
            containers: rows(VesselSyncWire.Container.self, #Predicate<VesselContainer> { $0.needsSync }),
            deposits: rows(VesselSyncWire.Deposit.self, #Predicate<VesselDeposit> { $0.needsSync }),
            capabilityChecks: rows(VesselSyncWire.Check.self, #Predicate<VesselCapabilityCheck> { $0.needsSync }),
            intelItems: rows(VesselSyncWire.Intel.self, #Predicate<VesselIntelItem> { $0.needsSync }),
            timer: timer
        )
    }

    // Compare the version actually sent. A newer local edit may have arrived while the request was in flight.
    static func merge<R: VesselWireRow>(_ incoming: [R], sent: [R], accepted: [String], into context: ModelContext) throws {
        guard !incoming.isEmpty || !accepted.isEmpty else { return }
        let records = try context.fetch(FetchDescriptor<R.Record>())
        var byId = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        let ids = Set(accepted)
        for version in sent where ids.contains(version.id) {
            if let local = byId[version.id], VesselSyncWire.micros(local.updatedAt) == VesselSyncWire.micros(version.updatedAt) {
                local.needsSync = false
            }
        }
        for version in incoming {
            let local: R.Record
            if let existing = byId[version.id] {
                guard VesselSyncWire.micros(version.updatedAt) > VesselSyncWire.micros(existing.updatedAt) else { continue }
                local = existing
            } else {
                local = version.makeRecord()
                context.insert(local)
                byId[version.id] = local
            }
            version.writeFields(to: local)
            local.updatedAt = version.updatedAt
            local.deletedAt = version.deletedAt
            local.needsSync = false
        }
    }

    static func apply(_ pull: VesselSyncWire.Pull, sent: VesselSyncWire.Push?, ack: VesselSyncWire.Accepted?,
                      into context: ModelContext) throws {
        do {
            try merge(pull.stages, sent: sent?.stages ?? [], accepted: ack?.stages ?? [], into: context)
            try merge(pull.containers, sent: sent?.containers ?? [], accepted: ack?.containers ?? [], into: context)
            try merge(pull.deposits, sent: sent?.deposits ?? [], accepted: ack?.deposits ?? [], into: context)
            try merge(pull.capabilityChecks, sent: sent?.capabilityChecks ?? [], accepted: ack?.capabilityChecks ?? [], into: context)
            try merge(pull.intelItems, sent: sent?.intelItems ?? [], accepted: ack?.intelItems ?? [], into: context)
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}
