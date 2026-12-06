import SwiftUI
import SwiftData

@MainActor struct ContainerEditorSheet: View {
    let container: VesselContainer?
    @Query(sort: \VesselStage.sortOrder) private var stages: [VesselStage]
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var sync: VesselSyncClient
    @State private var title: String
    @State private var code: String
    @State private var stageId: String
    @State private var category: String
    @State private var archetype: String
    @State private var accent: String
    @State private var status: String
    @State private var budget: String
    @State private var deadlineStatus: String
    @State private var deadline: String
    @State private var notes: String
    @State private var steps: String
    @State private var pinned: Bool
    @State private var errorMessage: String?
    @State private var openedAt: Date?

    init(container c: VesselContainer?) {
        container = c
        _openedAt = State(initialValue: c?.updatedAt)
        _title = State(initialValue: c?.title ?? "")
        _code = State(initialValue: c?.code ?? "")
        _stageId = State(initialValue: c?.stageId ?? "")
        _category = State(initialValue: c?.categoryRaw ?? "interest")
        _archetype = State(initialValue: c?.archetypeRaw ?? "time")
        _accent = State(initialValue: c?.accentRaw ?? "coral")
        _status = State(initialValue: c?.statusRaw ?? "active")
        _budget = State(initialValue: c?.softBudgetMinutes.map(String.init) ?? "")
        _deadlineStatus = State(initialValue: c?.deadlineStatusRaw ?? "none")
        _deadline = State(initialValue: c?.deadlineDate ?? "")
        _notes = State(initialValue: c?.notesMd ?? "")
        _steps = State(initialValue: c?.steps.joined(separator: "\n") ?? "")
        _pinned = State(initialValue: c?.pinnedOnNow ?? false)
    }

    private var available: [VesselStage] { stages.filter { $0.deletedAt == nil } }
    private var defaultStage: VesselStage? { available.first { $0.statusRaw == "active" && $0.id != "long-term" } ?? available.first }
    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            if container?.isVisible == false {
                Text("这个容器已不可用。")
            } else {
                Section("容器") {
                    TextField("名称", text: $title)
                    TextField("编号（选填）", text: $code)
                    if available.isEmpty { LabeledContent("阶段", value: "我的阶段") }
                    else {
                        Picker("阶段", selection: $stageId) {
                            ForEach(available, id: \.id) { Text($0.title).tag($0.id) }
                        }
                    }
                    picker("类别", category == "finance" ? VesselLabels.categories + ["finance"] : VesselLabels.categories, $category)
                    picker("形态", VesselLabels.archetypes, $archetype)
                    picker("颜色", VesselAccent.allCases.map(\.rawValue), $accent)
                    picker("状态", VesselLabels.statuses, $status)
                    Toggle("置顶到当前", isOn: $pinned)
                }
                Section("预算与期限") {
                    TextField("软预算（分钟，选填）", text: $budget).keyboardType(.numberPad)
                    picker("期限状态", VesselLabels.deadlines, $deadlineStatus)
                    TextField("日期（YYYY-MM-DD，选填）", text: $deadline).keyboardType(.numbersAndPunctuation)
                }
                Section("步骤与备注") {
                    TextField("每行一个步骤", text: $steps, axis: .vertical).lineLimit(2...6)
                    TextField("备注", text: $notes, axis: .vertical).lineLimit(2...6)
                }
                if let errorMessage { Text(errorMessage).foregroundStyle(VesselTheme.apricot) }
            }
        }.vesselList().navigationTitle(container == nil ? "新建容器" : "编辑容器")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { if stageId.isEmpty { stageId = defaultStage?.id ?? "" } }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save).disabled(trimmedTitle.isEmpty || container?.isVisible == false)
                }
            }
    }

    private func picker(_ label: String, _ values: [String], _ selection: Binding<String>) -> some View {
        Picker(label, selection: selection) { ForEach(values, id: \.self) { Text(VesselLabels.name($0)).tag($0) } }
    }

    private func save() {
        guard !trimmedTitle.isEmpty, container?.isVisible != false else { return }
        guard container?.updatedAt == openedAt else { errorMessage = "容器刚有更新，请重新打开后编辑。"; return }
        let amount = Int(budget)
        guard budget.isEmpty || amount.map({ (0...9_007_199_254_740_991).contains($0) }) == true else {
            errorMessage = "请输入有效的预算分钟数。"; return
        }
        if !deadline.isEmpty {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = "yyyy-MM-dd"
            guard let day = formatter.date(from: deadline), formatter.string(from: day) == deadline else {
                errorMessage = "日期请使用 YYYY-MM-DD。"; return
            }
        }
        let chosen = available.first { $0.id == stageId } ?? defaultStage
        let saved = sync.saveLocal { context in
            let stage = chosen ?? VesselStage(title: "我的阶段", code: "STAGE 01")
            if chosen == nil {
                context.insert(stage)
            }
            let row = container ?? VesselContainer(stageId: stage.id)
            if container == nil { context.insert(row) }
            row.title = trimmedTitle
            row.code = code.isEmpty ? nil : code
            row.stageId = stage.id
            row.categoryRaw = category
            row.archetypeRaw = archetype
            row.accentRaw = accent
            row.statusRaw = status
            row.pinnedOnNow = pinned
            row.softBudgetMinutes = amount
            row.deadlineDate = deadline.isEmpty ? nil : deadline
            row.deadlineStatusRaw = deadlineStatus
            row.steps = steps.split(separator: "\n").map(String.init)
            row.notesMd = notes.isEmpty ? nil : notes
            row.touch()
        }
        if saved { dismiss() } else { errorMessage = sync.localError }
    }
}
