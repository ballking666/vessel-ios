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

    private var visible: [VesselContainer] { containers.filter(\.isVisible) }
    private var filtered: [VesselContainer] {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return visible.filter { row in
            (stageId.isEmpty || row.stageId == stageId) && (category.isEmpty || row.categoryRaw == category) &&
            (text.isEmpty || row.title.localizedCaseInsensitiveContains(text) || row.code?.localizedCaseInsensitiveContains(text) == true)
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                HStack {
                    Picker("阶段", selection: $stageId) {
                        Text("全部阶段").tag("")
                        ForEach(stages.filter { $0.deletedAt == nil }, id: \.id) { Text($0.title).tag($0.id) }
                    }
                    Picker("类别", selection: $category) {
                        Text("全部类别").tag("")
                        ForEach(VesselLabels.categories, id: \.self) { Text(VesselLabels.name($0)).tag($0) }
                    }
                }.pickerStyle(.menu).background(VesselTheme.elevated, in: Capsule())
                if visible.isEmpty {
                    EmptyVessels(connected: sync.config.lastSyncAt != nil, create: { nav.sheet = .editor(nil) }, settings: { nav.sheet = .settings })
                } else if filtered.isEmpty {
                    ContentUnavailableView("没有匹配的容器", systemImage: "magnifyingglass")
                } else {
                    ForEach(filtered, id: \.id) { row in
                        VesselContainerCard(container: row, stats: VesselStats(containers: [row], deposits: deposits, checks: checks))
                    }
                }
            }.padding().frame(maxWidth: 760).frame(maxWidth: .infinity)
        }.background(VesselTheme.canvas).navigationTitle("容器")
            .searchable(text: $search, prompt: "搜索标题或编号")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { nav.sheet = .editor(nil) } label: { Label("新建容器", systemImage: "plus") }
                }
            }
    }
}
