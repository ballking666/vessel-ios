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

    private var accent: VesselAccent { VesselAccent(tone: container.accentRaw) }
    private var checks: [VesselCapabilityCheck] {
        allChecks.filter { $0.containerId == container.id && $0.deletedAt == nil }
    }
    private var intel: [VesselIntelItem] {
        allIntel.filter { $0.containerId == container.id && $0.deletedAt == nil }
    }
    private var deposits: [VesselDeposit] {
        allDeposits.filter { $0.containerId == container.id && $0.deletedAt == nil }
    }
    private var stats: VesselStats {
        VesselStats(containers: [container], deposits: deposits, checks: checks)
    }

    var body: some View {
        Group {
            if !container.isVisible {
                ContentUnavailableView("容器已不可用", systemImage: "archivebox")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(DuskBackdrop())
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        heroCard
                        actionsCard
                        if !container.steps.isEmpty || container.notesMd?.isEmpty == false {
                            notesCard
                        }
                        checksCard
                        intelCard
                        depositsCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 30)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .background(DuskBackdrop(accentTint: accent.primary))
            }
        }
        .navigationTitle(container.isVisible ? container.title : "容器")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            if container.isVisible {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("编辑") { nav.sheet = .editor(container) }
                }
            }
        }
    }

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        Circle().fill(accent.primary).frame(width: 7, height: 7)
                        Text(container.code ?? VesselLabels.name(container.categoryRaw))
                            .font(.caption.monospaced().bold())
                            .foregroundStyle(VesselTheme.muted)
                    }
                    Text("有效投入")
                        .font(.caption)
                        .foregroundStyle(VesselTheme.muted)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(VesselStats.duration(stats.effectiveMinutes))
                            .font(.system(size: 34, weight: .black, design: .rounded).monospacedDigit())
                            .foregroundStyle(VesselTheme.butter)
                        if let budget = container.softBudgetMinutes, budget > 0 {
                            Text("/ \(VesselStats.duration(budget))")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(VesselTheme.muted)
                        }
                    }
                    HStack(spacing: 6) {
                        Text(VesselLabels.name(container.statusRaw))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(VesselTheme.mint)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(VesselTheme.mint.opacity(0.14), in: Capsule())
                        if container.deadlineStatusRaw != "none" || container.deadlineDate != nil {
                            Text(container.deadlineDate ?? VesselLabels.name(container.deadlineStatusRaw))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(VesselTheme.apricot)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(VesselTheme.elevated, in: Capsule())
                        }
                    }
                }
                Spacer()
                LiquidColumnView(fill: stats.fill(for: container), accent: accent)
                    .frame(width: 52, height: 126)
            }

            HStack(spacing: 8) {
                breakdownChip("独立投入", stats.solo, VesselTheme.butter)
                breakdownChip("AI 辅助", stats.assisted, VesselTheme.mint)
                breakdownChip("AI 后台", stats.background, VesselTheme.muted)
            }

            Divider().overlay(VesselTheme.hairlineSoft)

            Toggle(isOn: Binding(get: { container.pinnedOnNow }, set: { pinned in
                sync.saveLocal { _ in container.pinnedOnNow = pinned; container.touch() }
            })) {
                Label("置顶到「当前」首页", systemImage: "pin.fill")
                    .font(.subheadline)
                    .foregroundStyle(VesselTheme.ink)
            }
            .tint(VesselTheme.mint)
        }
        .vesselCard(accent: accent.primary, padding: 18)
    }

    private func breakdownChip(_ label: String, _ value: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(VesselTheme.muted)
            Text(VesselStats.duration(value))
                .font(.subheadline.monospacedDigit().weight(.bold))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(VesselTheme.glassDark.opacity(0.75), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var actionsCard: some View {
        VStack(spacing: 10) {
            if container.statusRaw == "active" {
                Button {
                    nav.start(container, timer: timer)
                } label: {
                    Label("开始专注计时", systemImage: "play.fill")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 3)
                }
                .buttonStyle(DuskButton(primary: true, accent: accent.primary, fullWidth: true))
            }

            HStack(spacing: 8) {
                ForEach(["time", "milestone", "entry"], id: \.self) { kind in
                    Button {
                        nav.sheet = .deposit(DepositDraft(container: container, kind: kind))
                    } label: {
                        Label(VesselLabels.name(kind), systemImage: "plus")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(DuskButton(fullWidth: true))
                }
            }
        }
        .vesselCard(padding: 14)
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("步骤与备注")
                .font(.headline.weight(.bold))
                .foregroundStyle(VesselTheme.ink)

            ForEach(Array(container.steps.enumerated()), id: \.offset) { idx, step in
                HStack(alignment: .top, spacing: 8) {
                    Text("\(idx + 1).")
                        .font(.caption.monospacedDigit().bold())
                        .foregroundStyle(accent.primary)
                    Text(step)
                        .font(.subheadline)
                        .foregroundStyle(VesselTheme.ink)
                }
            }

            if let note = container.notesMd, !note.isEmpty {
                Text(note)
                    .font(.subheadline)
                    .foregroundStyle(VesselTheme.muted)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .vesselCard(padding: 16)
    }

    private var checksCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("能力核验清单")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(VesselTheme.ink)
                Spacer()
                if !checks.isEmpty {
                    Text("\(stats.verified)/\(stats.checkCount)")
                        .font(.caption.monospacedDigit().bold())
                        .foregroundStyle(VesselTheme.mint)
                }
            }

            ForEach(checks, id: \.id) { check in
                Button {
                    if sync.saveLocal({ _ in
                        check.isVerified.toggle()
                        check.verifiedAt = check.isVerified ? .now : nil
                        check.touch()
                    }) { VesselHaptics.shared.play(.check) }
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: check.isVerified ? "checkmark.circle.fill" : "circle")
                            .font(.body)
                            .foregroundStyle(check.isVerified ? VesselTheme.mint : VesselTheme.muted)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(check.label)
                                .font(.subheadline)
                                .foregroundStyle(check.isVerified ? VesselTheme.muted : VesselTheme.ink)
                                .strikethrough(check.isVerified)
                                .multilineTextAlignment(.leading)
                            if let evidence = check.evidenceNote, !evidence.isEmpty {
                                Text(evidence)
                                    .font(.caption)
                                    .foregroundStyle(VesselTheme.muted)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(check.isVerified ? "已核验" : "待核验")
            }

            HStack(spacing: 8) {
                TextField("新增核验项…", text: $checkLabel)
                    .font(.subheadline)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(VesselTheme.glassDark, in: RoundedRectangle(cornerRadius: 11))
                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(VesselTheme.hairlineSoft))
                Button("添加") {
                    let label = checkLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !label.isEmpty else { return }
                    let row = VesselCapabilityCheck(containerId: container.id, label: label)
                    row.sortOrder = (checks.last?.sortOrder ?? -1) + 1
                    if sync.saveLocal({ $0.insert(row) }) { checkLabel = "" }
                }
                .buttonStyle(DuskButton(primary: !checkLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                        accent: VesselTheme.mint))
                .disabled(checkLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .vesselCard(padding: 16)
    }

    private var intelCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("情报与备注")
                .font(.headline.weight(.bold))
                .foregroundStyle(VesselTheme.ink)

            ForEach(intel, id: \.id) { item in
                Button {
                    if sync.saveLocal({ _ in item.isResolved.toggle(); item.touch() }) {
                        VesselHaptics.shared.play(.check)
                    }
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(VesselLabels.name(item.kindRaw))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(VesselTheme.apricot)
                            Text(item.content)
                                .font(.subheadline)
                                .foregroundStyle(item.isResolved ? VesselTheme.muted : VesselTheme.ink)
                                .strikethrough(item.isResolved)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer()
                        Image(systemName: item.isResolved ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(item.isResolved ? VesselTheme.mint : VesselTheme.muted)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(item.isResolved ? "已解决" : "待处理")
            }

            HStack(spacing: 8) {
                Menu {
                    ForEach(VesselLabels.intelKinds, id: \.self) { kind in
                        Button(VesselLabels.name(kind)) { intelKind = kind }
                    }
                } label: {
                    Text(VesselLabels.name(intelKind))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(VesselTheme.apricot)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .background(VesselTheme.elevated, in: RoundedRectangle(cornerRadius: 11))
                }
                TextField("补充一条情报…", text: $intelContent)
                    .font(.subheadline)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(VesselTheme.glassDark, in: RoundedRectangle(cornerRadius: 11))
                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(VesselTheme.hairlineSoft))
                Button("添加") {
                    let text = intelContent.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return }
                    let row = VesselIntelItem(containerId: container.id, content: text)
                    row.kindRaw = intelKind
                    if sync.saveLocal({ $0.insert(row) }) { intelContent = "" }
                }
                .buttonStyle(DuskButton(primary: !intelContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                        accent: VesselTheme.apricot))
                .disabled(intelContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .vesselCard(padding: 16)
    }

    private var depositsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("最近存入流水")
                .font(.headline.weight(.bold))
                .foregroundStyle(VesselTheme.ink)

            if deposits.isEmpty {
                Text("还没有存入记录。")
                    .font(.subheadline)
                    .foregroundStyle(VesselTheme.muted)
            } else {
                ForEach(deposits.prefix(30), id: \.id) { row in
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.kindRaw == "time"
                                 ? "\(row.valueInt) 分钟 · \(VesselLabels.name(row.involvementModeRaw))"
                                 : VesselLabels.name(row.kindRaw))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(VesselTheme.ink)
                            if let note = row.note, !note.isEmpty {
                                Text(note)
                                    .font(.caption)
                                    .foregroundStyle(VesselTheme.muted)
                            }
                            Text(row.occurredAt, format: .dateTime.month().day().hour().minute())
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(VesselTheme.muted.opacity(0.8))
                        }
                        Spacer()
                        Button(role: .destructive) {
                            sync.saveLocal { _ in row.tombstone() }
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                                .foregroundStyle(VesselTheme.muted)
                                .padding(8)
                                .background(VesselTheme.elevated.opacity(0.6), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("删除这条存入")
                    }
                    .padding(.vertical, 4)
                    if row.id != deposits.prefix(30).last?.id {
                        Divider().overlay(VesselTheme.hairlineSoft)
                    }
                }
            }
        }
        .vesselCard(padding: 16)
    }
}
