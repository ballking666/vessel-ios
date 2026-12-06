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
    @State private var selected = ""

    private var choices: [VesselStage] { stages.filter { $0.deletedAt == nil && $0.id != "long-term" } }
    private var stage: VesselStage? {
        choices.first { $0.id == selected } ?? choices.first { $0.statusRaw == "active" } ?? choices.first
    }
    private var visible: [VesselContainer] { containers.filter(\.isVisible) }
    private var displayed: [VesselContainer] {
        visible.filter { $0.stageId == stage?.id || ($0.stageId == "long-term" && $0.pinnedOnNow) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Wordmark()
                    Spacer()
                    SyncIndicator()
                    Button { nav.sheet = .settings } label: {
                        Image(systemName: "gearshape").padding(10).background(VesselTheme.elevated, in: Circle())
                    }.accessibilityLabel("设置")
                }
                if let stage { hero(stage) }
                if timer.snapshot.running, let row = visible.first(where: { $0.id == timer.snapshot.containerId }) {
                    Button { nav.tab = .focus } label: {
                        HStack {
                            Image(systemName: "waveform")
                            Text("正在专注 · \(row.title)").lineLimit(1)
                            Spacer()
                            TimelineView(.periodic(from: .now, by: 1)) { t in
                                Text(TimerSnapshot.clock(timer.snapshot.elapsed(at: t.date))).monospacedDigit()
                            }
                            Image(systemName: "chevron.right").font(.caption)
                        }.padding(13).foregroundStyle(VesselTheme.mint).background(VesselTheme.elevated, in: Capsule())
                    }.buttonStyle(.plain)
                }
                if visible.isEmpty {
                    EmptyVessels(connected: sync.config.lastSyncAt != nil, create: { nav.sheet = .editor(nil) }, settings: { nav.sheet = .settings })
                } else {
                    HStack {
                        Text("当前容器").font(.title3.bold())
                        Spacer()
                        Button("查看全部") { nav.tab = .containers }.font(.subheadline)
                    }
                    if displayed.isEmpty {
                        Text("本阶段还没有容器。").foregroundStyle(VesselTheme.muted)
                        Button("新建容器") { nav.sheet = .editor(nil) }.buttonStyle(DuskButton())
                    }
                    ForEach(displayed, id: \.id) { row in
                        VesselContainerCard(container: row, stats: VesselStats(containers: [row], deposits: deposits, checks: checks))
                    }
                }
            }.padding().frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
        }.background(VesselTheme.canvas).toolbar(.hidden, for: .navigationBar)
            .refreshable { await sync.synchronize() }
    }

    private func hero(_ stage: VesselStage) -> some View {
        let stats = VesselStats(containers: visible.filter { $0.stageId == stage.id }, deposits: deposits)
        let overall = VesselStats(containers: visible, deposits: deposits)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(stage.code).tracking(2).font(.caption.monospaced().bold())
                Spacer()
                Text(stage.dateRangeLabel).font(.caption)
            }.foregroundStyle(VesselTheme.butter)
            Text(stage.title).font(.largeTitle.weight(.semibold))
            if choices.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(choices, id: \.id) { choice in
                            Button(choice.code) { selected = choice.id }
                                .font(.caption.monospaced().bold()).padding(.horizontal, 10).padding(.vertical, 6)
                                .background(.black.opacity(choice.id == stage.id ? 0.45 : 0.15), in: Capsule())
                                .accessibilityLabel(choice.title)
                                .accessibilityAddTraits(choice.id == stage.id ? .isSelected : [])
                        }
                    }
                }
            }
            Divider().overlay(.white.opacity(0.24))
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) { metrics(stats, overall: overall) }
                VStack(alignment: .leading, spacing: 8) { metrics(stats, overall: overall) }
            }
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack(alignment: .topTrailing) {
                    VesselTheme.dusk
                    Image(systemName: "sun.horizon").font(.system(size: 108, weight: .ultraLight))
                        .foregroundStyle(VesselTheme.apricot.opacity(0.15)).offset(x: 15, y: 15)
                }
            }.clipShape(RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(VesselTheme.hairline))
    }

    @ViewBuilder private func metrics(_ s: VesselStats, overall: VesselStats) -> some View {
        metric("本阶段有效投入", VesselStats.duration(s.effectiveMinutes), s.budgetMinutes > 0 ? "/ " + VesselStats.duration(s.budgetMinutes) : nil)
        metric("近 7 天有效", VesselStats.duration(overall.weekEffectiveMinutes))
        metric("今日有效", "\(overall.todayEffectiveMinutes)m")
    }

    private func metric(_ label: String, _ value: String, _ budget: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption)
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(VesselTheme.butter)
            if let budget { Text(budget).font(.caption2.monospacedDigit()) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

@MainActor struct VesselContainerCard: View {
    let container: VesselContainer
    let stats: VesselStats
    @EnvironmentObject private var nav: VesselNavigation
    @EnvironmentObject private var timer: FocusTimerEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            NavigationLink {
                ContainerDetailView(container: container)
            } label: {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(container.code ?? VesselLabels.name(container.categoryRaw)).font(.caption.monospaced().bold()).tracking(1)
                            Spacer()
                            if container.deadlineStatusRaw != "none" || container.deadlineDate != nil {
                                Text(container.deadlineDate ?? VesselLabels.name(container.deadlineStatusRaw))
                                    .font(.caption2).padding(5).background(VesselTheme.elevated, in: Capsule())
                            }
                        }.foregroundStyle(VesselTheme.muted)
                        Text(container.title).font(.title3.weight(.semibold)).multilineTextAlignment(.leading)
                        Text("有效投入  \(VesselStats.duration(stats.effectiveMinutes))")
                            .font(.subheadline.monospacedDigit()).foregroundStyle(VesselTheme.butter)
                        if stats.checkCount > 0 {
                            HStack {
                                ProgressView(value: Double(stats.verified), total: Double(stats.checkCount)).tint(VesselTheme.mint)
                                Text("\(stats.verified)/\(stats.checkCount)").font(.caption2.monospacedDigit())
                            }.accessibilityLabel("已核验 \(stats.verified) 项，共 \(stats.checkCount) 项")
                        }
                    }
                    LiquidColumnView(fill: stats.fill(for: container), accent: VesselAccent(tone: container.accentRaw))
                        .frame(width: 36, height: 100)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            HStack {
                Button { nav.sheet = .deposit(DepositDraft(container: container)) } label: { Label("存入", systemImage: "plus") }
                    .buttonStyle(DuskButton())
                if container.statusRaw == "active" {
                    Button { nav.start(container, timer: timer) } label: { Label("计时", systemImage: "play.fill") }
                        .buttonStyle(DuskButton())
                }
            }
        }.vesselCard()
    }
}
