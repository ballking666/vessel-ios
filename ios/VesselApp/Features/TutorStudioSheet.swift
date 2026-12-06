import SwiftUI

@MainActor struct TutorStudioSheet: View {
    let student: TutorStudentDTO
    @ObservedObject var api: TutorAPIClient
    let onProduced: (TutorChatStartResponseDTO) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var sources: [TutorSourceItemDTO] = []
    @State private var selectedIds: Set<String> = []
    @State private var benchmarkIds: Set<String> = []
    @State private var blueprints: [TutorStudioBlueprintDTO] = []
    @State private var notes: [TutorStudioNoteDTO] = []
    @State private var customInstruction = ""
    @State private var loading = false
    @State private var savingSources = false
    @State private var producingId: String?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(VesselTheme.apricot)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .vesselCard(padding: 12)
                    }

                    if loading && blueprints.isEmpty && sources.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView().tint(VesselTheme.mint)
                            Text("正在读取资料源与 Studio 蓝图…")
                                .font(.subheadline)
                                .foregroundStyle(VesselTheme.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .vesselCard()
                    } else {
                        blueprintsSection
                        sourcesSection
                        if !notes.isEmpty {
                            lockedNotesSection
                        }
                    }
                }
                .padding(16)
            }
            .background(DuskBackdrop(accentTint: VesselTheme.butter))
            .navigationTitle("\(student.name) · 资料与蓝图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await load() } } label: { Image(systemName: "arrow.clockwise") }
                }
            }
            .task { await load() }
        }
    }

    private var blueprintsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "sparkles").foregroundStyle(VesselTheme.butter)
                Text("Studio 一键出稿")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(VesselTheme.butter)
                Spacer()
                Text("已锁 \(selectedIds.count) 源 · ★ \(benchmarkIds.count)")
                    .font(.caption2.monospacedDigit().bold())
                    .foregroundStyle(VesselTheme.mint)
            }

            TextField("补充要求（可选，如：第226-240行、多留手写空间）", text: $customInstruction)
                .font(.caption)
                .foregroundStyle(VesselTheme.ink)
                .padding(10)
                .background(VesselTheme.glassDark, in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(VesselTheme.hairlineSoft))

            if blueprints.isEmpty {
                Text("暂无预设蓝图，可直接在对话页发指令。")
                    .font(.caption)
                    .foregroundStyle(VesselTheme.muted)
            } else {
                ForEach(blueprints) { bp in
                    let accent: Color = {
                        switch bp.accent {
                        case "mint": return VesselTheme.mint
                        case "apricot": return VesselTheme.apricot
                        case "flamingo": return VesselTheme.flamingo
                        default: return VesselTheme.butter
                        }
                    }()
                    Button {
                        Task { await triggerBlueprint(bp) }
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(bp.title)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(VesselTheme.ink)
                                    if bp.recommended == true {
                                        Text("推荐")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(VesselTheme.canvas)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(accent, in: Capsule())
                                    }
                                }
                                Text(bp.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(VesselTheme.muted)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer()
                            if producingId == bp.id {
                                ProgressView().tint(accent)
                            } else {
                                Image(systemName: "play.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(accent)
                            }
                        }
                        .padding(12)
                        .background(VesselTheme.glassDark.opacity(0.8), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(accent.opacity(0.35)))
                    }
                    .buttonStyle(.plain)
                    .disabled(producingId != nil)
                }
            }
        }
        .vesselCard(accent: VesselTheme.butter, padding: 15)
    }

    private var sourcesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "books.vertical.fill").foregroundStyle(VesselTheme.mint)
                Text("本课资料源与 ★ 标杆范本")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(VesselTheme.butter)
                Spacer()
                if savingSources { ProgressView().scaleEffect(0.75).tint(VesselTheme.mint) }
            }
            Text("勾选本次参考的资料；点右侧 ★ 将高质量 ChatGPT 范本设为视觉排版标杆。")
                .font(.caption)
                .foregroundStyle(VesselTheme.muted)

            ForEach(sources) { item in
                let checked = selectedIds.contains(item.id)
                let starred = benchmarkIds.contains(item.id)
                let canStar = item.path != nil && (item.path?.lowercased().hasSuffix(".pdf") == true)
                HStack(spacing: 10) {
                    Button {
                        Task { await toggleSource(item.id) }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(checked ? VesselTheme.mint : VesselTheme.muted)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.label)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(VesselTheme.ink)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                if let sub = item.subtitle, !sub.isEmpty {
                                    Text(sub)
                                        .font(.caption2)
                                        .foregroundStyle(VesselTheme.muted)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 4)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if canStar {
                        Button {
                            Task { await toggleBenchmark(item.id) }
                        } label: {
                            Image(systemName: starred ? "star.fill" : "star")
                                .font(.caption)
                                .foregroundStyle(starred ? VesselTheme.butter : VesselTheme.muted)
                                .frame(width: 30, height: 30)
                                .background(starred ? VesselTheme.butter.opacity(0.18) : VesselTheme.glassDark, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(starred ? "取消标杆" : "设为排版标杆")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(VesselTheme.glassDark.opacity(0.75), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
        }
        .vesselCard(accent: VesselTheme.mint, padding: 15)
    }

    private var lockedNotesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("已锁定方案（\(notes.count)）")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(VesselTheme.butter)
            ForEach(notes.prefix(5)) { note in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        if note.pinned == true {
                            Image(systemName: "pin.fill").font(.caption2).foregroundStyle(VesselTheme.butter)
                        }
                        Text(note.title)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(VesselTheme.ink)
                    }
                    Text(note.content)
                        .font(.caption2)
                        .foregroundStyle(VesselTheme.muted)
                        .lineLimit(3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(VesselTheme.glassDark.opacity(0.7), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .vesselCard(padding: 15)
    }

    private func load() async {
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            async let srcRes = api.fetchSources(studentId: student.id)
            async let studioRes = api.fetchStudio(studentId: student.id)
            let s = try await srcRes
            let st = try await studioRes
            sources = s.sources ?? []
            selectedIds = Set(s.selectedSourceIds ?? [])
            benchmarkIds = Set(st.benchmarkSourceIds ?? [])
            blueprints = st.blueprints ?? []
            notes = st.notes ?? []
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func toggleSource(_ id: String) async {
        var next = selectedIds
        if next.contains(id) { next.remove(id) } else { next.insert(id) }
        selectedIds = next
        savingSources = true
        defer { savingSources = false }
        do {
            let confirmed = try await api.saveSelectedSources(studentId: student.id, ids: Array(next))
            selectedIds = Set(confirmed)
            VesselHaptics.shared.play(.tab)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func toggleBenchmark(_ id: String) async {
        var next = benchmarkIds
        if next.contains(id) { next.remove(id) } else { next.insert(id) }
        benchmarkIds = next
        savingSources = true
        defer { savingSources = false }
        do {
            let confirmed = try await api.saveBenchmarks(studentId: student.id, ids: Array(next))
            benchmarkIds = Set(confirmed)
            VesselHaptics.shared.play(.check)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func triggerBlueprint(_ bp: TutorStudioBlueprintDTO) async {
        producingId = bp.id
        errorMessage = nil
        defer { producingId = nil }
        do {
            let pinnedNoteId = notes.first(where: { $0.pinned == true })?.id ?? notes.first?.id
            let start = try await api.produceStudioCard(
                studentId: student.id,
                card: bp.card,
                blueprintId: bp.id,
                customInstruction: customInstruction,
                noteId: pinnedNoteId,
                selectedSourceIds: Array(selectedIds)
            )
            VesselHaptics.shared.play(.deposit)
            onProduced(start)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
