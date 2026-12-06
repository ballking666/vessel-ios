import SwiftUI
import SwiftData

@MainActor struct ContainersView: View {
    @Query(sort: \VesselStage.sortOrder) private var stages: [VesselStage]
    @Query(sort: \VesselContainer.sortOrder) private var containers: [VesselContainer]
    @Query private var deposits: [VesselDeposit]
    @Query private var checks: [VesselCapabilityCheck]
    @EnvironmentObject private var nav: VesselNavigation
    @EnvironmentObject private var sync: VesselSyncClient
    @State private var stageId = ""
    @State private var category = ""
    @State private var search = ""

    private struct StageGroup: Identifiable {
        let id: String
        let code: String
        let title: String
        let rows: [VesselContainer]
    }

    private var activeStages: [VesselStage] { stages.filter { $0.deletedAt == nil } }
    private var visible: [VesselContainer] { containers.filter(\.isVisible) }

    private var filtered: [VesselContainer] {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return visible.filter { row in
            (stageId.isEmpty || row.stageId == stageId)
                && (category.isEmpty || row.categoryRaw == category)
                && (text.isEmpty || row.title.localizedCaseInsensitiveContains(text)
                    || row.code?.localizedCaseInsensitiveContains(text) == true)
        }
    }

    private var grouped: [StageGroup] {
        var result: [StageGroup] = []
        var used = Set<String>()
        for stage in activeStages {
            let rows = filtered.filter { $0.stageId == stage.id }
            if !rows.isEmpty {
                result.append(StageGroup(id: stage.id, code: stage.code, title: stage.title, rows: rows))
                rows.forEach { used.insert($0.id) }
            }
        }
        let leftover = filtered.filter { !used.contains($0.id) }
        if !leftover.isEmpty {
            result.append(StageGroup(id: "other", code: "OTHER", title: "其他容器", rows: leftover))
        }
        return result
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                filterStrips

                if visible.isEmpty {
                    EmptyVessels(
                        connected: sync.config.lastSyncAt != nil,
                        create: { nav.sheet = .editor(nil) },
                        settings: { nav.sheet = .settings }
                    )
                } else if grouped.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(.title2)
                            .foregroundStyle(VesselTheme.muted)
                        Text("没有匹配的容器")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(VesselTheme.muted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                    .vesselCard()
                } else {
                    ForEach(grouped) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 7) {
                                Text(group.code)
                                    .font(.caption2.monospaced().bold())
                                    .tracking(1.2)
                                    .foregroundStyle(VesselTheme.flamingo)
                                Text(group.title)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(VesselTheme.ink)
                                Spacer()
                                Text("\(group.rows.count)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(VesselTheme.muted)
                            }
                            .padding(.top, 4)

                            ForEach(group.rows, id: \.id) { row in
                                VesselContainerCard(
                                    container: row,
                                    stats: VesselStats(containers: [row], deposits: deposits, checks: checks)
                                )
                            }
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
        .navigationTitle("容器")
        .searchable(text: $search, prompt: "搜索标题或编号")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { nav.sheet = .editor(nil) } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(VesselTheme.butter)
                }
                .accessibilityLabel("新建容器")
            }
        }
    }

    private var filterStrips: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    chip(title: "全部阶段", active: stageId.isEmpty, accent: VesselTheme.butter) {
                        stageId = ""
                    }
                    ForEach(activeStages, id: \.id) { stage in
                        chip(title: stage.code == "LONG-TERM" ? "长期" : stage.code,
                             active: stageId == stage.id, accent: VesselTheme.butter) {
                            stageId = stage.id
                        }
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    chip(title: "全部类别", active: category.isEmpty, accent: VesselTheme.mint) {
                        category = ""
                    }
                    ForEach(VesselLabels.categories, id: \.self) { item in
                        chip(title: VesselLabels.name(item), active: category == item, accent: VesselTheme.mint) {
                            category = item
                        }
                    }
                }
            }
        }
    }

    private func chip(title: String, active: Bool, accent: Color, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.16)) { action() }
            VesselHaptics.shared.play(.tab)
        } label: {
            Text(title)
                .font(.caption.weight(active ? .bold : .medium))
                .foregroundStyle(active ? VesselTheme.canvas : VesselTheme.ink.opacity(0.85))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(active ? accent : VesselTheme.card, in: Capsule())
                .overlay(Capsule().strokeBorder(active ? .clear : VesselTheme.hairlineSoft, lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }
}
