import Foundation
import SwiftData
import XCTest
@testable import VesselApp

final class VesselCoreTests: XCTestCase {
    private let epoch = Date(timeIntervalSince1970: 978_307_200)

    private func isolatedDefaults() -> UserDefaults {
        let name = "vessel-tests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    @MainActor private func memoryStore() throws -> ModelContainer {
        try ModelContainer(for: VesselStage.self, VesselContainer.self, VesselDeposit.self, VesselCapabilityCheck.self,
                           VesselIntelItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    // A synthetic Worker response. Nullable keys, booleans and integer epoch milliseconds are intentional.
    private let fixture = """
    {
      "ok":true,"server_time":"2001-01-01T00:00:01.000Z",
      "stages":[{"id":"s","code":"S","title":"Stage","theme":"dusk","date_range_label":"Range","status":"active",
        "sort_order":0,"updated_at":"2001-01-01T00:00:00.123456Z","deleted_at":null}],
      "containers":[{"id":"c","stage_id":"s","code":null,"title":"Container","category":"tech","archetype":"pathway",
        "accent":"cyan","soft_budget_minutes":60,"soft_budget_cents":null,"deadline_date":null,"deadline_status":"none",
        "status":"active","pinned_on_now":true,"steps":["one","two"],"notes_md":null,"sort_order":2,
        "created_at":"2001-01-01T00:00:00Z","updated_at":"2001-01-01T00:00:00.123456Z","deleted_at":null}],
      "deposits":[{"id":"d","container_id":"c","kind":"time","value_int":7,"involvement_mode":"ai_assisted",
        "source_tag":null,"note":"fixture","occurred_at":"2001-01-01T00:00:00Z","created_at":"2001-01-01T00:00:00Z",
        "updated_at":"2001-01-01T00:00:00.123456Z","deleted_at":null}],
      "capability_checks":[{"id":"k","container_id":"c","label":"Check","is_verified":true,"evidence_note":null,
        "verified_at":"2001-01-01T00:00:00.100Z","sort_order":1,"updated_at":"2001-01-01T00:00:00.123456Z","deleted_at":null}],
      "intel_items":[{"id":"i","container_id":null,"kind":"reference_note","content":"Note","is_resolved":false,
        "reference_date":null,"created_at":"2001-01-01T00:00:00Z","updated_at":"2001-01-01T00:00:00.123456Z","deleted_at":null}],
      "timer":{"active":true,"container_id":"c","container_title":"Container","accumulated_sec":9,
        "started_at":978307200001,"updated_at":"2001-01-01T00:00:00.123456Z"},
      "tutor_tunnel":{"url":"https://tutor.invalid","updated_at":"2001-01-01T00:00:00.123Z"}
    }
    """
    private func pull() throws -> VesselSyncWire.Pull {
        try VesselSyncWire.decode(VesselSyncWire.Pull.self, Data(fixture.utf8))
    }

    @MainActor func testEffectiveMinutesExcludeBackgroundTombstonesOtherKindsAndForeignContainers() {
        let c = VesselContainer(id: "v")
        func row(_ n: Int, _ mode: String) -> VesselDeposit { VesselDeposit(containerId: "v", value: n, mode: mode, at: epoch) }
        let hidden = row(600, "solo")
        hidden.deletedAt = epoch
        let entry = VesselDeposit(containerId: "v", kind: "entry", at: epoch)
        let other = VesselDeposit(containerId: "other", value: 99, at: epoch)
        let stats = VesselStats(containers: [c], deposits: [row(20, "solo"), row(12, "ai_assisted"), row(8, "ai_background"),
                                                           row(40, "na"), hidden, entry, other], now: epoch)
        XCTAssertEqual(stats.solo, 20)
        XCTAssertEqual(stats.assisted, 12)
        XCTAssertEqual(stats.background, 8)
        XCTAssertEqual(stats.effectiveMinutes, 32)
    }

    @MainActor func testRollingWeekAndLocalMidnightBoundaries() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 8 * 3600))
        let now = epoch.addingTimeInterval(8 * 86400)
        let day = cal.startOfDay(for: now)
        let week = now.addingTimeInterval(-7 * 86_400)
        let days = [week.addingTimeInterval(-1), week, day.addingTimeInterval(-1), day, now, now.addingTimeInterval(1)]
        let deposits = days.enumerated().map { VesselDeposit(containerId: "c", value: 1 << $0.offset, at: $0.element) }
        let stats = VesselStats(containers: [VesselContainer(id: "c")], deposits: deposits, now: now, calendar: cal)
        XCTAssertEqual(stats.weekEffectiveMinutes, 2 + 4 + 8 + 16)
        XCTAssertEqual(stats.todayEffectiveMinutes, 8 + 16)
    }

    @MainActor func testFinancialAndDeletedContainersDisappearFromAllStats() {
        let archetype = VesselContainer(id: "hidden")
        archetype.archetypeRaw = "fund"
        let legacy = VesselContainer(id: "mac-fund")
        let deleted = VesselContainer(id: "deleted")
        deleted.deletedAt = epoch
        let visible = VesselContainer(id: "visible")
        let rows = [archetype, legacy, deleted, visible]
        rows.forEach { $0.softBudgetMinutes = 25 }
        let deposits = rows.map { VesselDeposit(containerId: $0.id, value: 5, at: epoch) }
        let checks = rows.map { VesselCapabilityCheck(containerId: $0.id, label: "Check") }
        XCTAssertEqual(rows.filter(\.isVisible).map(\.id), ["visible"])
        let stats = VesselStats(containers: rows, deposits: deposits, checks: checks, now: epoch)
        XCTAssertEqual(stats.effectiveMinutes, 5)
        XCTAssertEqual(stats.todayEffectiveMinutes, 5)
        XCTAssertEqual(stats.weekEffectiveMinutes, 5)
        XCTAssertEqual(stats.checkCount, 1)
        XCTAssertEqual(stats.budgetMinutes, 25)
    }

    func testLiquidClampOverflowAndMissingBudget() {
        XCTAssertEqual(LiquidFill(value: -5, budget: 8).ratio, 0)
        XCTAssertEqual(LiquidFill(value: 5, budget: nil).ratio, 0)
        XCTAssertFalse(LiquidFill(value: 5, budget: 0).overflows)
        XCTAssertEqual(LiquidFill(value: 2, budget: 8).ratio, 0.25)
        XCTAssertFalse(LiquidFill(value: 8, budget: 8).overflows)
        let over = LiquidFill(value: 19, budget: 8)
        XCTAssertEqual(over.ratio, 1)
        XCTAssertTrue(over.overflows)
    }

    @MainActor func testPathwayAndMilestoneUseVerifiedChecks() {
        let c = VesselContainer(id: "c")
        c.softBudgetMinutes = 10
        let one = VesselCapabilityCheck(containerId: c.id, label: "One")
        one.isVerified = true
        let deleted = VesselCapabilityCheck(containerId: c.id, label: "Deleted")
        deleted.deletedAt = epoch
        let stats = VesselStats(containers: [c], deposits: [VesselDeposit(containerId: c.id, value: 20)],
                                checks: [one, VesselCapabilityCheck(containerId: c.id, label: "Two"), deleted])
        for type in ["pathway", "milestone"] {
            c.archetypeRaw = type
            XCTAssertEqual(stats.fill(for: c).ratio, 0.5)
            XCTAssertFalse(stats.fill(for: c).overflows)
        }
        c.archetypeRaw = "time"
        XCTAssertTrue(stats.fill(for: c).overflows)
    }

    @MainActor func testStopwatchPauseResumeAndClockRollback() {
        let timer = FocusTimerEngine(defaults: isolatedDefaults())
        timer.start(id: "c", title: "Container", at: epoch)
        XCTAssertEqual(timer.snapshot.elapsed(at: epoch.addingTimeInterval(-20)), 0)
        timer.pause(at: epoch.addingTimeInterval(45.9))
        XCTAssertTrue(timer.snapshot.active)
        XCTAssertFalse(timer.snapshot.running)
        XCTAssertEqual(timer.snapshot.elapsed(at: epoch.addingTimeInterval(800)), 45)
        timer.resume(at: epoch.addingTimeInterval(900))
        timer.resume(at: epoch.addingTimeInterval(905))
        XCTAssertEqual(timer.snapshot.elapsed(at: epoch.addingTimeInterval(915)), 60)
        XCTAssertTrue(timer.snapshot.needsSync)
    }

    @MainActor func testCountdownPersistsThroughRestartAndCompletesWithoutTicks() {
        let defaults = isolatedDefaults()
        let a = FocusTimerEngine(defaults: defaults)
        a.start(id: "c", title: "Container", target: 1500, mode: "ai_assisted", at: epoch)
        let b = FocusTimerEngine(defaults: defaults)
        XCTAssertEqual(b.snapshot, a.snapshot)
        XCTAssertEqual(b.snapshot.remaining(at: epoch.addingTimeInterval(1499)), 1)
        XCTAssertFalse(b.snapshot.completed(at: epoch.addingTimeInterval(1499)))
        XCTAssertTrue(b.snapshot.completed(at: epoch.addingTimeInterval(1500)))
        XCTAssertEqual(b.snapshot.remaining(at: epoch.addingTimeInterval(1560)), 0)
        XCTAssertEqual(b.snapshot.depositMinutes(at: epoch.addingTimeInterval(1560)), 26)
        b.pause(at: epoch.addingTimeInterval(1560))
        let c = FocusTimerEngine(defaults: defaults)
        XCTAssertNil(c.snapshot.startedAtMs)
        XCTAssertEqual(c.snapshot.accumulatedSec, 1560)
        XCTAssertEqual(c.snapshot.involvementModeRaw, "ai_assisted")
    }

    @MainActor func testFinishRoundsAndResetPersistsInactiveTombstoneForPC() {
        let defaults = isolatedDefaults()
        let timer = FocusTimerEngine(defaults: defaults)
        timer.start(id: "c", title: "Test", at: epoch)
        XCTAssertEqual(timer.snapshot.depositMinutes(at: epoch), 1)
        XCTAssertEqual(timer.snapshot.depositMinutes(at: epoch.addingTimeInterval(89)), 1)
        XCTAssertEqual(timer.snapshot.depositMinutes(at: epoch.addingTimeInterval(90)), 2)
        timer.reset(at: epoch.addingTimeInterval(91))
        let state = FocusTimerEngine(defaults: defaults).snapshot
        XCTAssertFalse(state.active)
        XCTAssertNil(state.containerId)
        XCTAssertNil(state.startedAtMs)
        XCTAssertTrue(state.needsSync)
    }

    @MainActor func testTimerLWWAndAcknowledgmentDoNotEraseNewEdits() {
        let timer = FocusTimerEngine(defaults: isolatedDefaults())
        timer.start(id: "a", title: "Local", target: 1500, at: epoch)
        let first = timer.snapshot
        timer.pause(at: epoch.addingTimeInterval(2))
        timer.acknowledge(first.updatedAt)
        XCTAssertTrue(timer.snapshot.needsSync)
        func remote(_ date: Date) -> VesselSyncWire.Timer {
            .init(active: true, containerId: "b", containerTitle: "Remote", accumulatedSec: 12, startedAt: nil, updatedAt: date)
        }
        timer.apply(remote(first.updatedAt))
        timer.apply(remote(timer.snapshot.updatedAt))
        XCTAssertEqual(timer.snapshot.containerId, "a")
        timer.apply(remote(epoch.addingTimeInterval(3)))
        XCTAssertEqual(timer.snapshot.containerId, "b")
        XCTAssertEqual(timer.snapshot.accumulatedSec, 12)
        XCTAssertFalse(timer.snapshot.needsSync)
        XCTAssertNil(timer.snapshot.targetDurationSec)
    }

    @MainActor func testTimerHandoffRetainsLocalCountdownForSameSession() {
        let timer = FocusTimerEngine(defaults: isolatedDefaults())
        timer.start(id: "c", title: "Container", target: 2700, mode: "ai_background", at: epoch)
        timer.apply(.init(active: true, containerId: "c", containerTitle: "Container", accumulatedSec: 90, startedAt: nil,
                          updatedAt: epoch.addingTimeInterval(91)))
        XCTAssertEqual(timer.snapshot.remaining(at: epoch.addingTimeInterval(95)), 2610)
        XCTAssertEqual(timer.snapshot.involvementModeRaw, "ai_background")
        XCTAssertFalse(timer.snapshot.running)
    }

    func testFractionalTimestampRoundTripAndInvalidInput() throws {
        for fraction in ["001000", "123456", "123457", "999999"] {
            let raw = "2001-01-01T00:00:00." + fraction + "Z"
            XCTAssertEqual(VesselSyncWire.timestamp(try XCTUnwrap(VesselSyncWire.date(raw))), raw)
        }
        XCTAssertEqual(VesselSyncWire.timestamp(try XCTUnwrap(VesselSyncWire.date("2001-01-01T08:00:00.123+08:00"))),
                       "2001-01-01T00:00:00.123000Z")
        XCTAssertNotNil(VesselSyncWire.date("2001-01-01T00:00:00Z"))
        XCTAssertNil(VesselSyncWire.date("2001-01-01T00:00:00Zextra"))
        XCTAssertNil(VesselSyncWire.date("2001-02-30T00:00:00Z"))
        XCTAssertNil(VesselSyncWire.date("2001-01-01T00:00:00"))
        XCTAssertNil(VesselSyncWire.date("2001-01-01T00:00:00.Z"))
        XCTAssertNil(VesselSyncWire.date("2001-01-01T00:00:00.1234567890Z"))
        XCTAssertThrowsError(try VesselSyncWire.decode(VesselSyncWire.Pull.self, Data(fixture.replacingOccurrences(of: ".123456Z", with: ".badZ").utf8)))
    }

    func testWorkerPullPreservesStepsDatesBooleanAndTimerUnits() throws {
        let p = try pull()
        XCTAssertEqual(p.stages.first?.status, "active")
        XCTAssertEqual(p.containers.first?.steps, ["one", "two"])
        XCTAssertEqual(p.containers.first?.pinnedOnNow, true)
        XCTAssertEqual(p.deposits.first?.involvementMode, "ai_assisted")
        XCTAssertEqual(p.capabilityChecks.first?.isVerified, true)
        XCTAssertNil(p.intelItems.first?.containerId)
        XCTAssertEqual(p.timer?.startedAt, 978307200001)
        XCTAssertEqual(p.tutorTunnel?.url, "https://tutor.invalid")
    }

    func testNullTunnelClearsDiscoveryAndManualOverrideFallsBack() throws {
        let p = try pull()
        var config = VesselSyncConfig()
        config.didPull(p, at: epoch)
        XCTAssertEqual(config.lastSyncCursor, p.serverTime)
        XCTAssertEqual(config.cloudTutorTunnelUpdatedAt, p.tutorTunnel?.updatedAt)
        config.manualTutorURL = " https://manual.invalid "
        XCTAssertEqual(config.tutorPage?.absoluteString, "https://manual.invalid/#tutor")
        config.manualTutorURL = " "
        XCTAssertEqual(config.effectiveTutorURL, "https://tutor.invalid")
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(fixture.utf8)) as? [String: Any])
        object["timer"] = NSNull()
        object["tutor_tunnel"] = NSNull()
        let empty = try VesselSyncWire.decode(VesselSyncWire.Pull.self, JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(empty.timer)
        config.didPull(empty)
        XCTAssertNil(config.effectiveTutorURL)
        XCTAssertNil(config.cloudTutorTunnelUpdatedAt)
        XCTAssertNil(config.tutorPage)
        config.manualTutorURL = "file:fixture"
        XCTAssertNil(config.tutorPage)
    }

    @MainActor func testPushUsesWorkerKeysAndNeverPublishesTutorOrLocalFields() throws {
        let store = try memoryStore()
        let context = store.mainContext
        let p = try pull()
        try VesselSyncStore.apply(p, sent: nil, ack: nil, into: context)
        XCTAssertTrue(try VesselSyncStore.pending(context, timer: nil).isEmpty)
        let c = try XCTUnwrap(context.fetch(FetchDescriptor<VesselContainer>()).first)
        c.notesMd = "changed"
        c.touch()
        let timer = VesselSyncWire.Timer(active: true, containerId: c.id, containerTitle: c.title, accumulatedSec: 9,
                                         startedAt: nil, updatedAt: epoch)
        let push = try VesselSyncStore.pending(context, timer: timer)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: VesselSyncWire.encode(push)) as? [String: Any])
        XCTAssertEqual(Set(object.keys), Set(["stages","containers","deposits","capability_checks","intel_items","timer"]))
        let encoded = try XCTUnwrap((object["containers"] as? [[String: Any]])?.first)
        XCTAssertEqual(encoded["steps"] as? [String], c.steps)
        XCTAssertEqual(encoded["archetype"] as? String, "pathway")
        XCTAssertNil(encoded["archetype_raw"])
        XCTAssertNil(encoded["needs_sync"])
        XCTAssertTrue(encoded["deleted_at"] is NSNull)
        let clock = try XCTUnwrap(object["timer"] as? [String: Any])
        XCTAssertTrue(clock["started_at"] is NSNull)
        XCTAssertNil(clock["target_duration_sec"])
        XCTAssertNil(clock["involvement_mode"])
        let withoutTimer = try VesselSyncStore.pending(context, timer: nil)
        let bare = try XCTUnwrap(JSONSerialization.jsonObject(with: VesselSyncWire.encode(withoutTimer)) as? [String: Any])
        XCTAssertNil(bare["timer"])
        XCTAssertNil(bare["tutor_tunnel"])
    }

    @MainActor func testNestedWorkerAcknowledgmentAndConcurrentDirtyEdit() throws {
        let reply = """
        {"ok":true,"server_time":"2001-01-01T00:00:01.000Z","accepted":{"stages":[],"containers":["c"],
        "deposits":[],"capability_checks":[],"intel_items":[],"timer":false,"tutor_tunnel":false}}
        """
        let ack = try VesselSyncWire.decode(VesselSyncWire.PushReply.self, Data(reply.utf8)).accepted
        let store = try memoryStore()
        let context = store.mainContext
        let a = VesselContainer(id: "c", stageId: "s", title: "First")
        context.insert(a)
        try context.save()
        let sent = try VesselSyncStore.pending(context, timer: nil)
        XCTAssertTrue(ack.covers(sent))
        a.title = "Edited in flight"
        a.touch()
        try VesselSyncStore.merge([], sent: sent.containers, accepted: ack.containers, into: context)
        XCTAssertTrue(a.needsSync)
        let latest = try VesselSyncStore.pending(context, timer: nil)
        try VesselSyncStore.merge([], sent: latest.containers, accepted: [], into: context)
        XCTAssertTrue(a.needsSync)
        try VesselSyncStore.merge([], sent: latest.containers, accepted: ack.containers, into: context)
        XCTAssertFalse(a.needsSync)
        XCTAssertEqual(a.title, "Edited in flight")
    }

    @MainActor func testMergeUsesMicrosecondLWWAndRetainsTombstoneAcrossReload() throws {
        let store = try memoryStore()
        let context = store.mainContext
        let p = try pull()
        try VesselSyncStore.apply(p, sent: nil, ack: nil, into: context)
        let c = try XCTUnwrap(context.fetch(FetchDescriptor<VesselContainer>()).first)
        c.title = "Local"
        c.touch(at: c.updatedAt.addingTimeInterval(0.000001))
        try VesselSyncStore.apply(p, sent: nil, ack: nil, into: context)
        XCTAssertTrue(c.needsSync)
        XCTAssertEqual(c.title, "Local")
        let raw = fixture.replacingOccurrences(of: ".123456Z", with: ".123458Z")
            .replacingOccurrences(of: #""created_at":"2001-01-01T00:00:00Z","updated_at":"2001-01-01T00:00:00.123458Z","deleted_at":null"#,
                                  with: #""created_at":"2001-01-01T00:00:00Z","updated_at":"2001-01-01T00:00:00.123458Z","deleted_at":"2001-01-01T00:00:00.123458Z""#)
        let newer = try VesselSyncWire.decode(VesselSyncWire.Pull.self, Data(raw.utf8))
        try VesselSyncStore.apply(newer, sent: nil, ack: nil, into: context)
        let reopened = ModelContext(store)
        let tombstone = try XCTUnwrap(reopened.fetch(FetchDescriptor<VesselContainer>()).first)
        XCTAssertNotNil(tombstone.deletedAt)
        XCTAssertFalse(tombstone.isVisible)
        XCTAssertFalse(tombstone.needsSync)
        XCTAssertEqual(tombstone.steps, ["one", "two"])
        try VesselSyncStore.apply(p, sent: nil, ack: nil, into: reopened)
        XCTAssertNotNil(tombstone.deletedAt)
    }

    @MainActor func testPulledFinancialRowsPersistWithoutEchoingThemInNextPush() throws {
        let store = try memoryStore()
        let context = store.mainContext
        let raw = fixture.replacingOccurrences(of: #""id":"c","stage_id""#, with: #""id":"mac-fund","stage_id""#)
            .replacingOccurrences(of: #""archetype":"pathway""#, with: #""archetype":"fund""#)
            .replacingOccurrences(of: #""soft_budget_cents":null"#, with: #""soft_budget_cents":500"#)
        let p = try VesselSyncWire.decode(VesselSyncWire.Pull.self, Data(raw.utf8))
        try VesselSyncStore.apply(p, sent: nil, ack: nil, into: context)
        let row = try XCTUnwrap(context.fetch(FetchDescriptor<VesselContainer>()).first)
        XCTAssertTrue(row.isHiddenFinancial)
        XCTAssertEqual(row.softBudgetCents, 500)
        XCTAssertTrue(try VesselSyncStore.pending(context, timer: nil).isEmpty)
    }

    @MainActor func testLocalDepositTombstoneTravelsAndSettlementCanRecoverAfterRestart() throws {
        let store = try memoryStore()
        let id = VesselDeposit.settlementId(containerId: "c", version: epoch)
        let deposit = VesselDeposit(id: id, containerId: "c", value: 12, at: epoch)
        store.mainContext.insert(deposit)
        try store.mainContext.save()
        let reopened = ModelContext(store)
        XCTAssertTrue(try VesselDeposit.hasSettlement(containerId: "c", version: epoch, in: reopened))
        XCTAssertFalse(try VesselDeposit.hasSettlement(containerId: "c", version: epoch.addingTimeInterval(1), in: reopened))
        let persisted = try XCTUnwrap(reopened.fetch(FetchDescriptor<VesselDeposit>()).first)
        persisted.tombstone()
        let outgoing = try XCTUnwrap(VesselSyncStore.pending(reopened, timer: nil).deposits.first)
        XCTAssertEqual(outgoing.id, id)
        XCTAssertEqual(outgoing.deletedAt, outgoing.updatedAt)
        XCTAssertTrue(try VesselDeposit.hasSettlement(containerId: "c", version: epoch, in: reopened))
    }

    @MainActor func testDownloadNamesPreserveExtensionAndCannotSelectAnotherDirectory() {
        XCTAssertEqual(TutorAPIClient.safeName("讲义.pdf"), "讲义.pdf")
        XCTAssertEqual(TutorAPIClient.safeName("../nested/archive.zip"), "archive.zip")
        XCTAssertEqual(TutorAPIClient.safeName("nested\\audio.mp3"), "audio.mp3")
        XCTAssertEqual(TutorAPIClient.safeName(".."), "教学文件")
    }

    @MainActor func testTutorClientOriginStatusCyclingAndOverviewDecoding() throws {
        let url = try XCTUnwrap(URL(string: "https://demo.invalid/api/tutor/state"))
        XCTAssertEqual(TutorAPIClient.originString(for: url), "https://demo.invalid")
        XCTAssertEqual(TutorAPIClient.nextDeliveryStatus(after: "ready"), "sent")
        XCTAssertEqual(TutorAPIClient.nextDeliveryStatus(after: "sent"), "postponed")
        XCTAssertEqual(TutorAPIClient.nextDeliveryStatus(after: "postponed"), "ready")

        let json = """
        {
          "students": [
            {
              "id": "stu_1", "name": "示例课程", "status": "active",
              "rate_label": "¥100/h", "schedule_text": "周五 19:00",
              "weekdays": [5], "due_error_count": 2,
              "latest_label": "2026-12-06_第一课", "latest_delivery_status": "ready"
            }
          ]
        }
        """
        let overview = try JSONDecoder().decode(TutorOverviewDTO.self, from: Data(json.utf8))
        let stu = try XCTUnwrap(overview.students?.first)
        XCTAssertEqual(stu.id, "stu_1")
        XCTAssertEqual(stu.dueErrorCount, 2)
        XCTAssertEqual(TutorAPIClient.deliveryLabel(for: stu.latestDeliveryStatus), "待发")
    }

    @MainActor func testContainerSelectionPrioritizesActiveStageBeforeLongTermAndUpcoming() {
        let s1 = VesselStage(id: "stage-1", title: "阶段一", code: "STAGE 01")
        s1.statusRaw = "active"; s1.sortOrder = 1
        let s4 = VesselStage(id: "stage-4", title: "阶段四", code: "STAGE 04")
        s4.statusRaw = "upcoming"; s4.sortOrder = 4
        let lt = VesselStage(id: "long-term", title: "长期", code: "LONG-TERM")
        lt.statusRaw = "active"; lt.sortOrder = 8

        let future = VesselContainer(id: "c-future", stageId: "stage-4", title: "未来项")
        future.sortOrder = 0
        let active = VesselContainer(id: "c-active", stageId: "stage-1", title: "当前项")
        active.sortOrder = 2
        let pinned = VesselContainer(id: "c-pinned", stageId: "long-term", title: "置顶项")
        pinned.pinnedOnNow = true; pinned.sortOrder = 0

        let ordered = VesselContainer.orderedForSelection(containers: [future, pinned, active], stages: [s1, s4, lt])
        XCTAssertEqual(ordered.map(\.id), ["c-active", "c-pinned", "c-future"])
    }

    @MainActor func testTutorMultipartUploadRadarAndBriefingDecoding() throws {
        let body = TutorAPIClient.buildMultipartBody(
            boundary: "TestBoundary",
            files: [TutorUploadFile(filename: "../photo 1.jpg", mimeType: "image/jpeg", data: Data("IMG".utf8))],
            note: "试卷前两页"
        )
        let text = try XCTUnwrap(String(data: body, encoding: .utf8))
        XCTAssertTrue(text.contains("name=\"note\""))
        XCTAssertTrue(text.contains("试卷前两页"))
        XCTAssertTrue(text.contains("filename=\"photo 1.jpg\""))
        XCTAssertTrue(text.contains("Content-Type: image/jpeg"))
        XCTAssertTrue(text.hasSuffix("--TestBoundary--\r\n"))

        XCTAssertEqual(TutorAPIClient.nextErrorStatus(after: "open"), "corrected")
        XCTAssertEqual(TutorAPIClient.nextErrorStatus(after: "corrected"), "retested")
        XCTAssertEqual(TutorAPIClient.nextErrorStatus(after: "retested"), "open")

        let radarJSON = """
        {
          "ok": true,
          "today": "2026-12-06",
          "items": [{
            "student_id": "stu_1",
            "student_name": "示例课程",
            "date": "2026-12-06",
            "weekday": 7,
            "day_badge": "今天",
            "time_label": "19:00",
            "session_type_hint": "复习 + 模拟听写",
            "is_postponed": false,
            "has_prepared_lesson": true,
            "delivery_status": "ready",
            "has_logged_session": false,
            "payment_status": null,
            "pending_errors_count": 2,
            "staged_inbox_count": 3,
            "carryover_scope": "第 4 题留到下节"
          }]
        }
        """
        let radar = try JSONDecoder().decode(TutorRadarResponseDTO.self, from: Data(radarJSON.utf8))
        let item = try XCTUnwrap(radar.items?.first)
        XCTAssertEqual(item.dayBadge, "今天")
        XCTAssertEqual(item.stagedInboxCount, 3)
        XCTAssertTrue(item.hasPreparedLesson)

        let briefingJSON = """
        {
          "carryover_scope": "第 4 题",
          "staged_inbox_count": 2,
          "plan_blocks": [{"id": "b1", "time_range": "0-10m", "title": "回头听写", "minutes": 10}],
          "retest_errors": [{"id": "e1", "item": "receive", "retest_status": "open"}]
        }
        """
        let briefing = try JSONDecoder().decode(TutorBriefingDTO.self, from: Data(briefingJSON.utf8))
        XCTAssertEqual(briefing.planBlocks?.first?.title, "回头听写")
        XCTAssertEqual(briefing.retestErrors?.first?.effectiveStatus, "open")
    }

    @MainActor func testTutorOfflineCacheChatGradingAndStudioDecoding() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("vessel-cache-test-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let cache = TutorOfflineCache(baseDirectory: dir)

        let lessonJSON = """
        {"name":"2026-12-07_演示课","path":"/lessons/demo","delivery_status":"ready","wechat_draft":"家长您好，今天练第226行。"}
        """
        let lesson = try JSONDecoder().decode(TutorLessonFolderDTO.self, from: Data(lessonJSON.utf8))
        XCTAssertEqual(lesson.wechatDraft, "家长您好，今天练第226行。")
        cache.saveLessons([lesson], studentId: "stu_demo")
        XCTAssertEqual(cache.loadLessons(studentId: "stu_demo")?.first?.wechatDraft, lesson.wechatDraft)

        let savedFile = try cache.saveFileData(Data("PDFDATA".utf8), remotePath: "/lessons/demo/Student.pdf", fileName: "Student.pdf")
        XCTAssertEqual(cache.existingCachedFile(remotePath: "/lessons/demo/Student.pdf", fileName: "Student.pdf"), savedFile)

        let chatJSON = """
        {
          "ok": true, "scope": "stu_demo",
          "messages": [{"id": "m1", "role": "assistant", "text": "已规划好三段节奏"}],
          "active_job": {"job_id": "j1", "scope": "stu_demo", "status": "running", "stage": "正在生成内容…", "partial_text": "第一段热身"}
        }
        """
        let chat = try JSONDecoder().decode(TutorChatHistoryDTO.self, from: Data(chatJSON.utf8))
        XCTAssertEqual(chat.activeJob?.partialText, "第一段热身")
        XCTAssertTrue(chat.activeJob?.isRunning == true)
        cache.saveChat(chat, studentId: "stu_demo")
        XCTAssertEqual(cache.loadChat(studentId: "stu_demo")?.messages?.first?.text, "已规划好三段节奏")

        let gradeJSON = """
        {
          "ok": true, "mode": "dictation",
          "score_text": "正确 8 项，错误 1 项，待核 0 项",
          "items": [{"no": "1", "target": "receive", "student_written": "recieve", "status": "wrong", "note": "ei 颠倒"}],
          "suggested_errors": [{"item": "receive", "note": "ei 颠倒"}],
          "wechat_draft": "家长您好，今天 9 个词写对了 8 个，下节课顺手再把 receive 复查一遍就行。"
        }
        """
        let grade = try JSONDecoder().decode(TutorGradeResponseDTO.self, from: Data(gradeJSON.utf8))
        XCTAssertEqual(grade.effectiveItems.count, 1)
        XCTAssertEqual(grade.effectiveSuggestedErrors.first?.item, "receive")
        XCTAssertTrue(grade.effectiveWechatDraft.contains("receive"))

        let form = TutorAPIClient.buildMultipartForm(
            boundary: "GradeB",
            fields: [("student", "stu_demo"), ("mode", "dictation")],
            fileFieldName: "images",
            files: [TutorUploadFile(filename: "hw.jpg", mimeType: "image/jpeg", data: Data("JPG".utf8))]
        )
        let formStr = try XCTUnwrap(String(data: form, encoding: .utf8))
        XCTAssertTrue(formStr.contains("name=\"images\"; filename=\"hw.jpg\""))
        XCTAssertTrue(formStr.contains("name=\"mode\"\r\n\r\ndictation"))
        XCTAssertEqual(TutorAPIClient.mimeType(for: "notes.pdf"), "application/pdf")
    }
}
