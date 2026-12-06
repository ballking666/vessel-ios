import SwiftUI

@MainActor struct QuickDepositSheet: View {
    let draft: DepositDraft
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var sync: VesselSyncClient
    @EnvironmentObject private var timer: FocusTimerEngine
    @State private var kind: String
    @State private var minutes: String
    @State private var mode: String
    @State private var note = ""
    @State private var errorMessage: String?

    init(draft: DepositDraft) {
        self.draft = draft
        _kind = State(initialValue: draft.kind)
        _minutes = State(initialValue: String(draft.minutes))
        _mode = State(initialValue: draft.mode)
    }

    private var value: Int? {
        if kind != "time" { return 1 }
        return Int(minutes).flatMap { (1...9_007_199_254_740_991).contains($0) ? $0 : nil }
    }
    private var available: Bool {
        draft.container.isVisible && (draft.timerVersion == nil || draft.timerVersion == timer.snapshot.updatedAt)
    }

    var body: some View {
        Form {
            if available {
                Section(draft.container.title) {
                    if draft.timerVersion == nil {
                        Picker("类型", selection: $kind) {
                            ForEach(["time", "milestone", "entry"], id: \.self) { Text(VesselLabels.name($0)).tag($0) }
                        }.pickerStyle(.segmented)
                    }
                    if kind == "time" {
                        LabeledContent("投入分钟") {
                            TextField("分钟", text: $minutes).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                        }
                        Picker("参与方式", selection: $mode) {
                            ForEach(VesselLabels.modes, id: \.self) { Text(VesselLabels.name($0)).tag($0) }
                        }
                    }
                    TextField("备注（选填）", text: $note, axis: .vertical).lineLimit(2...5)
                }
            } else { Text("计时或容器已有更新，请重新打开。") }
            if let errorMessage { Text(errorMessage).foregroundStyle(VesselTheme.apricot) }
        }.vesselList().navigationTitle(draft.timerVersion == nil ? "存入容器" : "结算专注")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("确认存入", action: save).disabled(!available || value == nil) }
            }
    }

    private func save() {
        guard available, let value else { return }
        let saved = sync.saveLocal { context in
            let id: String
            if let version = draft.timerVersion {
                if try VesselDeposit.hasSettlement(containerId: draft.container.id, version: version, in: context) { return }
                id = VesselDeposit.settlementId(containerId: draft.container.id, version: version)
            } else { id = UUID().uuidString }
            let deposit = VesselDeposit(id: id, containerId: draft.container.id, kind: kind, value: value, mode: kind == "time" ? mode : "na")
            deposit.note = note.isEmpty ? nil : note
            deposit.sourceTag = draft.timerVersion == nil ? nil : "focus"
            context.insert(deposit)
        }
        guard saved else { errorMessage = sync.localError; return }
        if draft.timerVersion != nil { timer.reset() }
        VesselHaptics.shared.play(.deposit)
        dismiss()
    }
}
