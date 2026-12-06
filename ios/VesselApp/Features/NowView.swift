import SwiftUI
import SwiftData

@MainActor struct NowView: View {
    @Query(sort: \VesselStage.sortOrder) private var stages: [VesselStage]
    @Query(sort: \VesselContainer.sortOrder) private var containers: [VesselContainer]
    @Query private var deposits: [VesselDeposit]
    @Query private var checks: [VesselCapabilityCheck]
    @EnvironmentObject private var nav: VesselNavigation
    @EnvironmentObject private var timer: FocusTimerEngine
    @EnvironmentObject private var sync: VesselSyncClient
    @AppStorage("vessel.dailyGoalMinutes") private var dailyGoalMinutes = 180
    @State private var selected = ""
    @State private var showingGoalSheet = false

    private var choices: [VesselStage] {
        stages.filter { $0.deletedAt == nil && $0.id != "long-term" }
    }

    private var stage: VesselStage? {
        choices.first { $0.id == selected }
            ?? choices.first { $0.statusRaw == "active" }
            ?? choices.first
    }

    private var visible: [VesselContainer] {
        containers.filter(\.isVisible)
    }

    private var stageContainers: [VesselContainer] {
        guard let stage else { return [] }
        return visible.filter { $0.stageId == stage.id }
    }

    private var pinnedLongTerm: [VesselContainer] {
        visible.filter { $0.stageId == "long-term" && $0.pinnedOnNow }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                topBar

                if let stage {
                    heroCard(stage)
                }

                if timer.snapshot.running, let row = visible.first(where: { $0.id == timer.snapshot.containerId }) {
                    activeTimerBanner(row)
                }

                if !visible.isEmpty {
                    ActivityRhythmCard(containers: visible, deposits: deposits)
                }

                if visible.isEmpty {
                    EmptyVessels(
                        connected: sync.config.lastSyncAt != nil,
                        create: { nav.sheet = .editor(nil) },
                        settings: { nav.sheet = .settings }
                    )
                } else {
                    stageSectionHeader
                    if stageContainers.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("本阶段还没有容器。")
                                .font(.subheadline)
                                .foregroundStyle(VesselTheme.muted)
                            Button {
                                nav.sheet = .editor(nil)
                            } label: {
                                Label("新建容器", systemImage: "plus")
                            }
                            .buttonStyle(DuskButton(primary: true))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .vesselCard()
                    } else {
                        ForEach(stageContainers, id: \.id) { row in
                            VesselContainerCard(
                                container: row,
                                stats: VesselStats(containers: [row], deposits: deposits, checks: checks),
                                checks: checks.filter { $0.containerId == row.id && $0.deletedAt == nil }
                            )
                        }
                    }

                    if !pinnedLongTerm.isEmpty {
                        HStack(spacing: 8) {
                            Text("长期置顶")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(VesselTheme.ink)
                            Text("\(pinnedLongTerm.count)")
                                .font(.caption2.monospacedDigit().bold())
                                .foregroundStyle(VesselTheme.mint)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(VesselTheme.mint.opacity(0.14), in: Capsule())
                            Spacer()
                        }
                        .padding(.top, 4)

                        ForEach(pinnedLongTerm, id: \.id) { row in
                            VesselContainerCard(
                                container: row,
                                stats: VesselStats(containers: [row], deposits: deposits, checks: checks),
                                checks: checks.filter { $0.containerId == row.id && $0.deletedAt == nil }
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(DuskBackdrop())
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await sync.synchronize() }
        .confirmationDialog("设定今日有效投入目标", isPresented: $showingGoalSheet, titleVisibility: .visible) {
            ForEach([60, 120, 180, 240, 300], id: \.self) { mins in
                Button("\(mins / 60) 小时\(dailyGoalMinutes == mins ? "（当前）" : "")") {
                    dailyGoalMinutes = mins
                    VesselHaptics.shared.play(.check)
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("首页目标环会按这个时长实时计算今日进度。")
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Wordmark()
            Spacer()
            SyncIndicator()
            Button {
                nav.sheet = .settings
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.subheadline)
                    .foregroundStyle(VesselTheme.ink)
                    .frame(width: 36, height: 36)
                    .background(VesselTheme.card.opacity(0.95), in: Circle())
                    .overlay(Circle().strokeBorder(VesselTheme.hairline, lineWidth: 0.9))
            }
            .accessibilityLabel("设置")
        }
    }

    private func activeTimerBanner(_ row: VesselContainer) -> some View {
        let accent = VesselAccent(tone: row.accentRaw)
        return Button {
            nav.tab = .focus
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(accent.primary)
                    .frame(width: 8, height: 8)
                    .shadow(color: accent.primary.opacity(0.8), radius: 5)
                Text("正在专注 · \(row.title)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(VesselTheme.ink)
                    .lineLimit(1)
                Spacer()
                TimelineView(.periodic(from: .now, by: 1)) { t in
                    Text(TimerSnapshot.clock(timer.snapshot.elapsed(at: t.date)))
                        .font(.subheadline.monospacedDigit().weight(.bold))
                        .foregroundStyle(accent.primary)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(VesselTheme.muted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(VesselTheme.cardGradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(accent.primary.opacity(0.55), lineWidth: 1.1)
            }
            .shadow(color: accent.primary.opacity(0.18), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
    }

    private func heroCard(_ stage: VesselStage) -> some View {
        let stats = VesselStats(containers: stageContainers, deposits: deposits)
        let overall = VesselStats(containers: visible, deposits: deposits)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                HStack(spacing: 6) {
                    Circle().fill(VesselTheme.flamingo).frame(width: 6, height: 6)
                    Text(stage.code)
                        .tracking(2)
                        .font(.caption.monospaced().bold())
                        .foregroundStyle(VesselTheme.butter)
                }
                Spacer()
                Text(stage.dateRangeLabel)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(0.82))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.22), in: Capsule())
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(stage.title)
                    .font(.system(size: 30, weight: .black, design: .rounded))
                    .foregroundStyle(VesselTheme.butter)
                if !stage.theme.isEmpty && stage.theme != "dusk" {
                    Text(stage.theme)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if choices.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(choices, id: \.id) { choice in
                            let active = choice.id == stage.id
                            Button {
                                withAnimation(.easeOut(duration: 0.18)) { selected = choice.id }
                                VesselHaptics.shared.play(.tab)
                            } label: {
                                Text(choice.code)
                                    .font(.caption2.monospaced().bold())
                                    .foregroundStyle(active ? VesselTheme.canvas : .white.opacity(0.84))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(active ? VesselTheme.butter : .black.opacity(0.24), in: Capsule())
                                    .overlay(Capsule().strokeBorder(active ? .clear : .white.opacity(0.14), lineWidth: 0.7))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(choice.title)
                            .accessibilityAddTraits(active ? .isSelected : [])
                        }
                    }
                    .padding(.trailing, 4)
                }
            }

            HStack(alignment: .top, spacing: 10) {
                heroMetric(
                    label: "本阶段有效投入",
                    value: VesselStats.duration(stats.effectiveMinutes),
                    sub: stats.budgetMinutes > 0 ? "/ \(VesselStats.duration(stats.budgetMinutes))" : nil,
                    color: .white
                )
                heroDivider
                heroMetric(
                    label: "近 7 天有效",
                    value: VesselStats.duration(overall.weekEffectiveMinutes),
                    sub: nil,
                    color: VesselTheme.mint
                )
                heroDivider
                heroMetric(
                    label: "今日有效",
                    value: VesselStats.duration(overall.todayEffectiveMinutes),
                    sub: nil,
                    color: VesselTheme.apricot
                )
            }
            .padding(12)
            .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 0.7))

            Button {
                showingGoalSheet = true
                VesselHaptics.shared.play(.tab)
            } label: {
                let target = max(30, dailyGoalMinutes)
                let pct = min(1.0, Double(overall.todayEffectiveMinutes) / Double(target))
                let pctInt = Int((pct * 100).rounded())
                let ringColor = pct >= 1 ? VesselTheme.mint : VesselTheme.apricot
                HStack(spacing: 10) {
                    ZStack {
                        Circle().stroke(.white.opacity(0.16), lineWidth: 3)
                        Circle()
                            .trim(from: 0, to: pct)
                            .stroke(ringColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text("\(pctInt)%")
                            .font(.system(size: 8, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.92))
                    }
                    .frame(width: 28, height: 28)

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text("今日学习目标")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.84))
                            Spacer(minLength: 4)
                            Text("\(VesselStats.duration(overall.todayEffectiveMinutes)) / \(target / 60) 小时")
                                .font(.caption2.monospacedDigit().weight(.bold))
                                .foregroundStyle(ringColor)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white.opacity(0.5))
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.15))
                                Capsule().fill(ringColor)
                                    .frame(width: max(pct > 0 ? 6 : 0, geo.size.width * pct))
                            }
                        }
                        .frame(height: 4)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(.black.opacity(0.20), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 0.7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("今日有效投入目标，已完成 \(VesselStats.duration(overall.todayEffectiveMinutes))，目标 \(max(30, dailyGoalMinutes) / 60) 小时，点按修改")
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                VesselTheme.dusk
                RadialGradient(colors: [VesselTheme.apricot.opacity(0.18), .clear],
                               center: UnitPoint(x: 0.92, y: 0.12), startRadius: 6, endRadius: 210)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.24), .white.opacity(0.06)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        }
        .shadow(color: Color(rgb: 0x4D2859).opacity(0.35), radius: 18, y: 8)
    }

    private var heroDivider: some View {
        Rectangle()
            .fill(.white.opacity(0.14))
            .frame(width: 0.75, height: 34)
            .padding(.top, 2)
    }

    private func heroMetric(label: String, value: String, sub: String?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.72))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(.subheadline.monospacedDigit().weight(.bold))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if let sub {
                Text(sub)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.62))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var stageSectionHeader: some View {
        HStack(spacing: 8) {
            Text("当前启用容器")
                .font(.headline.weight(.bold))
                .foregroundStyle(VesselTheme.flamingo)
            Text("\(stageContainers.count)")
                .font(.caption2.monospacedDigit().bold())
                .foregroundStyle(VesselTheme.butter)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(VesselTheme.elevated, in: Capsule())
            Spacer()
            Button {
                nav.tab = .containers
            } label: {
                HStack(spacing: 3) {
                    Text("查看全部")
                    Image(systemName: "chevron.right").font(.caption2)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(VesselTheme.muted)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 2)
    }
}

/// Compact 14-day effective-input rhythm strip inspired by Vessel PC's ClockCalendarWidget.
@MainActor private struct ActivityRhythmCard: View {
    let containers: [VesselContainer]
    let deposits: [VesselDeposit]

    private struct DayPoint: Identifiable {
        let id: Date
        let minutes: Int
        let isToday: Bool
    }

    private var points: [DayPoint] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let visibleIDs = Set(containers.map(\.id))
        var byDay: [Date: Int] = [:]
        for row in deposits where visibleIDs.contains(row.containerId) && row.deletedAt == nil && row.kindRaw == "time" {
            guard row.involvementModeRaw == "solo" || row.involvementModeRaw == "ai_assisted" else { continue }
            let day = calendar.startOfDay(for: row.occurredAt)
            byDay[day, default: 0] += row.valueInt
        }
        return (0..<14).reversed().compactMap { offset in
            guard let d = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return DayPoint(id: d, minutes: byDay[d, default: 0], isToday: offset == 0)
        }
    }

    private var todayLabel: String {
        Date.now.formatted(.dateTime.month().day().weekday(.abbreviated).locale(Locale(identifier: "zh_CN")))
    }

    var body: some View {
        let days = points
        let activeDays = days.filter { $0.minutes > 0 }.count
        let peak = max(60, days.map(\.minutes).max() ?? 60)

        VStack(alignment: .leading, spacing: 11) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                        .font(.caption)
                        .foregroundStyle(VesselTheme.mint)
                    Text(todayLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(VesselTheme.ink)
                }
                Spacer()
                Text("近 14 天活跃 \(activeDays) 天")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(VesselTheme.muted)
            }

            HStack(alignment: .bottom, spacing: 5) {
                ForEach(days) { day in
                    let ratio = day.minutes > 0 ? max(0.18, min(1.0, Double(day.minutes) / Double(peak))) : 0.08
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(barFill(day))
                            .frame(maxWidth: .infinity)
                            .frame(height: 30 * ratio)
                            .shadow(color: day.minutes > 0 ? VesselTheme.mint.opacity(0.28) : .clear, radius: 4, y: 1)
                        Circle()
                            .fill(day.isToday ? VesselTheme.butter : .clear)
                            .frame(width: 4, height: 4)
                    }
                    .frame(height: 38, alignment: .bottom)
                }
            }
        }
        .vesselCard(padding: 14)
    }

    private func barFill(_ day: DayPoint) -> LinearGradient {
        if day.minutes <= 0 {
            return LinearGradient(colors: [VesselTheme.elevated.opacity(0.75), VesselTheme.elevated.opacity(0.45)],
                                  startPoint: .top, endPoint: .bottom)
        }
        if day.isToday {
            return LinearGradient(colors: [VesselTheme.butter, VesselTheme.flamingo],
                                  startPoint: .top, endPoint: .bottom)
        }
        return LinearGradient(colors: [VesselTheme.mint, Color(rgb: 0x2B7A88)],
                              startPoint: .top, endPoint: .bottom)
    }
}

@MainActor struct VesselContainerCard: View {
    let container: VesselContainer
    let stats: VesselStats
    var checks: [VesselCapabilityCheck] = []
    @EnvironmentObject private var nav: VesselNavigation
    @EnvironmentObject private var timer: FocusTimerEngine
    @EnvironmentObject private var sync: VesselSyncClient

    private var accent: VesselAccent { VesselAccent(tone: container.accentRaw) }
    private var isTiming: Bool { timer.snapshot.running && timer.snapshot.containerId == container.id }
    private var fill: LiquidFill { stats.fill(for: container) }
    private var isMilestoneStyle: Bool { ["milestone", "pathway"].contains(container.archetypeRaw) }
    private var nextCheck: VesselCapabilityCheck? {
        checks.sorted { $0.sortOrder < $1.sortOrder }.first { !$0.isVerified }
    }
    private var nextStepText: String? {
        container.steps.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            NavigationLink {
                ContainerDetailView(container: container)
            } label: {
                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        metaHeader

                        Text(container.title)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(VesselTheme.butter)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        metricRow

                        if stats.checkCount > 0 {
                            checkProgressBar
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    LiquidColumnView(fill: fill, accent: accent)
                        .frame(width: 44, height: 112)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let check = nextCheck {
                nextActionPill(
                    badge: "核验",
                    text: check.label,
                    accent: accent.primary
                ) {
                    _ = sync.saveLocal { _ in
                        check.isVerified = true
                        check.verifiedAt = .now
                        check.touch()
                    }
                    VesselHaptics.shared.play(.check)
                }
            } else if let step = nextStepText {
                nextActionPill(
                    badge: "下一步",
                    text: step,
                    accent: VesselTheme.mint
                ) {
                    _ = sync.saveLocal { _ in
                        var remaining = container.steps
                        if let idx = remaining.firstIndex(of: step) {
                            remaining.remove(at: idx)
                            container.steps = remaining
                            container.touch()
                        }
                    }
                    VesselHaptics.shared.play(.check)
                }
            }

            HStack(spacing: 9) {
                if container.statusRaw == "active" {
                    Button {
                        nav.start(container, timer: timer)
                    } label: {
                        Label(isTiming ? "计时中" : "开始计时", systemImage: isTiming ? "waveform" : "play.fill")
                            .font(.caption.weight(.bold))
                    }
                    .buttonStyle(DuskButton(primary: true, accent: isTiming ? VesselTheme.mint : accent.primary))
                }

                Button {
                    nav.sheet = .deposit(DepositDraft(container: container))
                } label: {
                    Label("存入", systemImage: "plus")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(DuskButton())

                Spacer(minLength: 0)

                if stats.background > 0 {
                    Text("AI 后台 \(VesselStats.duration(stats.background))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(VesselTheme.muted)
                }
            }
        }
        .vesselCard(accent: accent.primary, padding: 17)
        .overlay {
            if isTiming {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(VesselTheme.mint.opacity(0.65), lineWidth: 1.3)
            }
        }
    }

    private func nextActionPill(badge: String, text: String, accent: Color, onComplete: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Button(action: onComplete) {
                Image(systemName: "circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accent)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("完成\(badge)：\(text)")

            Text(badge)
                .font(.caption2.weight(.bold))
                .foregroundStyle(accent)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(accent.opacity(0.14), in: Capsule())

            Text(text)
                .font(.caption)
                .foregroundStyle(VesselTheme.ink.opacity(0.92))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(VesselTheme.glassDark.opacity(0.75), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(VesselTheme.hairlineSoft, lineWidth: 0.7))
    }

    private var metaHeader: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(accent.primary)
                .frame(width: 7, height: 7)
            Text(container.code ?? VesselLabels.name(container.categoryRaw))
                .font(.caption2.monospaced().weight(.semibold))
                .tracking(0.8)
                .foregroundStyle(VesselTheme.muted)
                .lineLimit(1)
            Spacer(minLength: 4)
            if isTiming {
                Text("计时中")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(VesselTheme.mint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(VesselTheme.mint.opacity(0.16), in: Capsule())
            } else if container.deadlineStatusRaw != "none" || container.deadlineDate != nil {
                let confirmed = container.deadlineStatusRaw == "confirmed" && container.deadlineDate != nil
                let text = confirmed ? String(container.deadlineDate!.dropFirst(5)) : (container.deadlineDate ?? VesselLabels.name(container.deadlineStatusRaw))
                Text(text)
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .foregroundStyle(confirmed ? VesselTheme.mint : VesselTheme.muted)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(confirmed ? VesselTheme.mint.opacity(0.15) : VesselTheme.elevated, in: Capsule())
            }
        }
    }

    private var metricRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if isMilestoneStyle && stats.effectiveMinutes == 0 && stats.checkCount > 0 {
                Text("\(stats.verified) / \(stats.checkCount)")
                    .font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                Text("项已核验")
                    .font(.caption)
                    .foregroundStyle(VesselTheme.muted)
            } else {
                Text(VesselStats.duration(stats.effectiveMinutes))
                    .font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                if let budget = container.softBudgetMinutes, budget > 0 {
                    Text("/ \(VesselStats.duration(budget))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(VesselTheme.muted)
                    let pct = Int((Double(stats.effectiveMinutes) / Double(budget) * 100).rounded())
                    Text("\(pct)%")
                        .font(.caption2.monospacedDigit().weight(.bold))
                        .foregroundStyle(accent.primary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(accent.primary.opacity(0.14), in: Capsule())
                }
            }
        }
    }

    private var checkProgressBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("能力核验")
                    .font(.caption2)
                    .foregroundStyle(VesselTheme.muted)
                Spacer()
                Text("\(stats.verified)/\(stats.checkCount)")
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(stats.verified == stats.checkCount ? VesselTheme.mint : VesselTheme.ink.opacity(0.8))
            }
            GeometryReader { geo in
                let progress = stats.checkCount > 0 ? CGFloat(stats.verified) / CGFloat(stats.checkCount) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(VesselTheme.glassDark)
                    Capsule()
                        .fill(LinearGradient(colors: [VesselTheme.mint, accent.primary], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(progress > 0 ? 8 : 0, geo.size.width * min(1, progress)))
                }
            }
            .frame(height: 5)
        }
        .accessibilityLabel("能力核验 \(stats.verified) 项，共 \(stats.checkCount) 项")
    }
}
