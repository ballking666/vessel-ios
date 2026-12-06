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

    private static let studyTags = ["刷题", "推导公式", "复盘错题", "写代码", "看讲义", "备课"]

    init(draft: DepositDraft) {
        self.draft = draft
        _kind = State(initialValue: draft.kind)
        _minutes = State(initialValue: String(draft.minutes))
        _mode = State(initialValue: draft.mode)
    }

    private var accent: VesselAccent { VesselAccent(tone: draft.container.accentRaw) }

    private var value: Int? {
        if kind != "time" { return 1 }
        return Int(minutes).flatMap { (1...9_007_199_254_740_991).contains($0) ? $0 : nil }
    }

    private var available: Bool {
        draft.container.isVisible && (draft.timerVersion == nil || draft.timerVersion == timer.snapshot.updatedAt)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if available {
                    // Container header badge
                    HStack(spacing: 10) {
                        Circle().fill(accent.primary).frame(width: 9, height: 9)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(draft.container.title)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(VesselTheme.butter)
                            Text(draft.timerVersion == nil ? "记一笔真实投入" : "把刚才的专注时长存入容器")
                                .font(.caption)
                                .foregroundStyle(VesselTheme.muted)
                        }
                        Spacer()
                    }
                    .vesselCard(accent: accent.primary, padding: 15)

                    if draft.timerVersion == nil {
                        DuskSegmentedControl(
                            options: [("time", "时间"), ("milestone", "里程碑"), ("entry", "记录")],
                            selection: $kind
                        )
                    }

                    if kind == "time" {
                        VStack(spacing: 14) {
                            HStack(spacing: 16) {
                                stepperButton("-5") { adjust(-5) }
                                Spacer()
                                HStack(alignment: .firstTextBaseline, spacing: 4) {
                                    TextField("30", text: $minutes)
                                        .keyboardType(.numberPad)
                                        .multilineTextAlignment(.center)
                                        .font(.system(size: 40, weight: .heavy, design: .rounded).monospacedDigit())
                                        .foregroundStyle(VesselTheme.butter)
                                        .frame(minWidth: 72, maxWidth: 130)
                                    Text("分钟")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(VesselTheme.muted)
                                }
                                Spacer()
                                stepperButton("+5") { adjust(5) }
                            }

                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                                ForEach([15, 30, 45, 60, 90, 120], id: \.self) { preset in
                                    let active = value == preset
                                    Button("\(preset)m") {
                                        minutes = String(preset)
                                        VesselHaptics.shared.play(.tab)
                                    }
                                    .buttonStyle(DuskButton(primary: active, accent: accent.primary, fullWidth: true))
                                }
                            }
                        }
                        .vesselCard(padding: 16)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("参与方式")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(VesselTheme.muted)
                            VesselPills(choices: VesselLabels.modes, selection: $mode)
                        }
                        .vesselCard(padding: 15)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("快捷标签与备注（选填）")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(VesselTheme.muted)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 7) {
                                ForEach(Self.studyTags, id: \.self) { tag in
                                    let active = note.contains(tag)
                                    Button(tag) {
                                        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
                                        if trimmed.isEmpty {
                                            note = tag
                                        } else if !trimmed.contains(tag) {
                                            note = "\(trimmed) · \(tag)"
                                        }
                                        VesselHaptics.shared.play(.tab)
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(active ? VesselTheme.canvas : VesselTheme.ink)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(active ? accent.primary : VesselTheme.elevated, in: Capsule())
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        TextField("记下本次进度或复盘…", text: $note, axis: .vertical)
                            .lineLimit(2...5)
                            .font(.subheadline)
                            .foregroundStyle(VesselTheme.ink)
                            .padding(12)
                            .background(VesselTheme.glassDark, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(VesselTheme.hairlineSoft))
                    }
                    .vesselCard(padding: 15)

                    Button(action: save) {
                        Label("确认存入", systemImage: "checkmark.circle.fill")
                            .font(.headline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(DuskButton(primary: true, accent: VesselTheme.butter, fullWidth: true))
                    .disabled(!available || value == nil)
                } else {
                    Text("计时或容器已有更新，请重新打开。")
                        .font(.subheadline)
                        .foregroundStyle(VesselTheme.muted)
                        .vesselCard()
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(VesselTheme.apricot)
                }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(DuskBackdrop(accentTint: accent.primary))
        .navigationTitle(draft.timerVersion == nil ? "存入容器" : "结算专注")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("存入", action: save).disabled(!available || value == nil)
            }
        }
    }

    private func stepperButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.subheadline.monospacedDigit().weight(.bold))
            .foregroundStyle(VesselTheme.ink)
            .frame(width: 48, height: 38)
            .background(VesselTheme.elevated, in: Capsule())
            .overlay(Capsule().strokeBorder(VesselTheme.hairline, lineWidth: 0.8))
            .buttonStyle(.plain)
    }

    private func adjust(_ delta: Int) {
        let current = value ?? 0
        let next = max(1, current + delta)
        minutes = String(next)
        VesselHaptics.shared.play(.tab)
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
            deposit.note = note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note.trimmingCharacters(in: .whitespacesAndNewlines)
            deposit.sourceTag = draft.timerVersion == nil ? nil : "focus"
            context.insert(deposit)
        }
        guard saved else { errorMessage = sync.localError; return }
        if draft.timerVersion != nil { timer.reset() }
        VesselHaptics.shared.play(.deposit)
        dismiss()
    }
}
