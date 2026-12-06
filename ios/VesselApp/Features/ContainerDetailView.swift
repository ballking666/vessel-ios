import SwiftUI
import SwiftData

@MainActor struct ContainerDetailView: View {
    let container: VesselContainer
    @Query(sort: \VesselCapabilityCheck.sortOrder) private var allChecks: [VesselCapabilityCheck]
    @Query(sort: \VesselIntelItem.createdAt, order: .reverse) private var allIntel: [VesselIntelItem]
    @Query(sort: \VesselDeposit.occurredAt, order: .reverse) private var allDeposits: [VesselDeposit]
    @EnvironmentObject private var nav: VesselNavigation
    @EnvironmentObject private var sync: VesselSyncClient
    @EnvironmentObject private var timer: FocusTimerEngine
    @State private var checkLabel = ""
    @State private var intelContent = ""
    @State private var intelKind = "reference_note"

    init(container: VesselContainer) { self.container = container }

    private var checks: [VesselCapabilityCheck] {
        allChecks.filter { $0.containerId == container.id && $0.deletedAt == nil }
    }
    private var intel: [VesselIntelItem] { allIntel.filter { $0.containerId == container.id && $0.deletedAt == nil } }
    private var deposits: [VesselDeposit] { allDeposits.filter { $0.containerId == container.id && $0.deletedAt == nil } }
    private var stats: VesselStats { VesselStats(containers: [container], deposits: deposits, checks: checks) }

    var body: some View {
        Group {
            if !container.isVisible {
                ContentUnavailableView("容器已不可用", systemImage: "archivebox")
            } else {
                List {
                    Section { header }.listRowBackground(VesselTheme.card)
                    Section { actions }.listRowBackground(VesselTheme.card)
                    if !container.steps.isEmpty || container.notesMd?.isEmpty == false {
                        Section("步骤与备注") {
                            ForEach(Array(container.steps.enumerated()), id: \.offset) { item in Text(item.element) }
                            if let note = container.notesMd, !note.isEmpty { Text(note).textSelection(.enabled) }
                        }.listRowBackground(VesselTheme.card)
                    }
                    checkSection
                    intelSection
                    depositSection
                }.vesselList()
            }
        }.navigationTitle(container.isVisible ? container.title : "容器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbar {
                if container.isVisible {
                    ToolbarItem(placement: .topBarTrailing) { Button("编辑") { nav.sheet = .editor(container) } }
                }
            }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 7) {
                    Text(container.code ?? VesselLabels.name(container.categoryRaw)).font(.caption.monospaced()).foregroundStyle(VesselTheme.muted)
                    Text("有效投入").font(.subheadline)
                    Text(VesselStats.duration(stats.effectiveMinutes)).font(.largeTitle.monospacedDigit()).foregroundStyle(VesselTheme.butter)
                }
                Spacer()
                LiquidColumnView(fill: stats.fill(for: container), accent: VesselAccent(tone: container.accentRaw)).frame(width: 46, height: 120)
            }
            HStack { breakdown("独立", stats.solo); breakdown("AI 辅助", stats.assisted); breakdown("AI 后台", stats.background) }
            Divider()
            LabeledContent("软预算", value: container.softBudgetMinutes.map(VesselStats.duration) ?? "未设置")
            LabeledContent("期限", value: container.deadlineDate ?? VesselLabels.name(container.deadlineStatusRaw))
            Toggle("置顶到当前", isOn: Binding(get: { container.pinnedOnNow }, set: { pinned in
                sync.saveLocal { _ in container.pinnedOnNow = pinned; container.touch() }
            }))
        }.padding(.vertical, 6)
    }

    private func breakdown(_ label: String, _ value: Int) -> some View {
        VStack(alignment: .leading) {
            Text(label).font(.caption).foregroundStyle(VesselTheme.muted)
            Text(VesselStats.duration(value)).font(.subheadline.monospacedDigit())
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(["time", "milestone", "entry"], id: \.self) { kind in
                        Button { nav.sheet = .deposit(DepositDraft(container: container, kind: kind)) } label: {
                            Label(VesselLabels.name(kind), systemImage: "plus")
                        }.buttonStyle(DuskButton())
                    }
                }
            }
            if container.statusRaw == "active" {
                Button { nav.start(container, timer: timer) } label: { Label("开始计时", systemImage: "play.fill") }
                    .buttonStyle(DuskButton(primary: true))
            }
        }
    }

    private var checkSection: some View {
        Section("能力核验清单") {
            ForEach(checks, id: \.id) { check in
                Button {
                    if sync.saveLocal({ _ in
                        check.isVerified.toggle()
                        check.verifiedAt = check.isVerified ? .now : nil
                        check.touch()
                    }) { VesselHaptics.shared.play(.check) }
                } label: {
                    HStack {
                        Image(systemName: check.isVerified ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(check.isVerified ? VesselTheme.mint : VesselTheme.muted)
                        VStack(alignment: .leading) {
                            Text(check.label)
                            if let evidence = check.evidenceNote { Text(evidence).font(.caption).foregroundStyle(VesselTheme.muted) }
                        }
                    }
                }.buttonStyle(.plain).accessibilityValue(check.isVerified ? "已核验" : "待核验")
            }
            HStack {
                TextField("新增核验项", text: $checkLabel)
                Button("添加") {
                    let label = checkLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !label.isEmpty else { return }
                    let row = VesselCapabilityCheck(containerId: container.id, label: label)
                    row.sortOrder = (checks.last?.sortOrder ?? -1) + 1
                    if sync.saveLocal({ $0.insert(row) }) { checkLabel = "" }
                }.disabled(checkLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.listRowBackground(VesselTheme.card)
    }

    private var intelSection: some View {
        Section("情报与备注") {
            ForEach(intel, id: \.id) { item in
                Button {
                    if sync.saveLocal({ _ in item.isResolved.toggle(); item.touch() }) { VesselHaptics.shared.play(.check) }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(VesselLabels.name(item.kindRaw)).font(.caption).foregroundStyle(VesselTheme.apricot)
                            Text(item.content).strikethrough(item.isResolved)
                        }
                        Spacer()
                        Image(systemName: item.isResolved ? "checkmark.circle.fill" : "circle").foregroundStyle(VesselTheme.muted)
                    }
                }.buttonStyle(.plain).accessibilityValue(item.isResolved ? "已解决" : "待处理")
            }
            Picker("类型", selection: $intelKind) {
                ForEach(VesselLabels.intelKinds, id: \.self) { Text(VesselLabels.name($0)).tag($0) }
            }
            HStack {
                TextField("补充一条情报", text: $intelContent, axis: .vertical)
                Button("添加") {
                    let text = intelContent.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return }
                    let row = VesselIntelItem(containerId: container.id, content: text)
                    row.kindRaw = intelKind
                    if sync.saveLocal({ $0.insert(row) }) { intelContent = "" }
                }.disabled(intelContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.listRowBackground(VesselTheme.card)
    }

    private var depositSection: some View {
        Section("最近存入流水") {
            if deposits.isEmpty { Text("还没有存入记录。").foregroundStyle(VesselTheme.muted) }
            ForEach(deposits.prefix(30), id: \.id) { row in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(row.kindRaw == "time" ? "\(row.valueInt) 分钟 · \(VesselLabels.name(row.involvementModeRaw))" : VesselLabels.name(row.kindRaw))
                        Spacer()
                        Text(row.occurredAt, format: .dateTime.month().day().hour().minute()).font(.caption).foregroundStyle(VesselTheme.muted)
                    }
                    if let note = row.note { Text(note).font(.subheadline).foregroundStyle(VesselTheme.muted) }
                }.swipeActions {
                    Button("删除", role: .destructive) { sync.saveLocal { _ in row.tombstone() } }
                }
            }
        }.listRowBackground(VesselTheme.card)
    }
}
