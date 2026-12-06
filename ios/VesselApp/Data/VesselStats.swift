import Foundation

struct LiquidFill: Equatable {
    let ratio: Double
    let overflows: Bool

    init(value: Int, budget: Int?) {
        let raw = budget.flatMap { $0 > 0 ? Double(value) / Double($0) : nil } ?? 0
        ratio = min(1, max(0, raw))
        overflows = raw > 1
    }
}

@MainActor struct VesselStats {
    var solo = 0
    var assisted = 0
    var background = 0
    var weekEffectiveMinutes = 0
    var todayEffectiveMinutes = 0
    var effectiveMinutes: Int { solo + assisted }
    var budgetMinutes = 0
    var verified = 0
    var checkCount = 0

    init(containers: [VesselContainer], deposits: [VesselDeposit], checks: [VesselCapabilityCheck] = [],
         now: Date = .now, calendar: Calendar = .current) {
        let visible = containers.filter(\.isVisible)
        let ids = Set(visible.map(\.id))
        budgetMinutes = visible.compactMap(\.softBudgetMinutes).reduce(0, +)
        let day = calendar.startOfDay(for: now)
        let week = now.addingTimeInterval(-7 * 86_400)
        for row in deposits where ids.contains(row.containerId) && row.deletedAt == nil && row.kindRaw == "time" {
            switch row.involvementModeRaw {
            case "solo": solo += row.valueInt
            case "ai_assisted": assisted += row.valueInt
            case "ai_background": background += row.valueInt; continue
            default: continue
            }
            if row.occurredAt >= week && row.occurredAt <= now { weekEffectiveMinutes += row.valueInt }
            if row.occurredAt >= day && row.occurredAt <= now { todayEffectiveMinutes += row.valueInt }
        }
        for check in checks where ids.contains(check.containerId) && check.deletedAt == nil {
            checkCount += 1
            if check.isVerified { verified += 1 }
        }
    }

    func fill(for container: VesselContainer) -> LiquidFill {
        guard container.isVisible else { return LiquidFill(value: 0, budget: nil) }
        if ["milestone", "pathway"].contains(container.archetypeRaw) {
            return LiquidFill(value: verified, budget: checkCount)
        }
        return LiquidFill(value: effectiveMinutes, budget: container.softBudgetMinutes)
    }

    static func duration(_ minutes: Int) -> String {
        minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }
}
