import AVFoundation
import QuickLook
import SwiftUI
import UIKit

@MainActor struct TutorStudentDetailView: View {
    let student: TutorStudentDTO
    @ObservedObject var api: TutorAPIClient

    @State private var segment = 0 // 0 = 成品与发微信, 1 = 课前简报, 2 = 课后收尾
    @State private var lessons: [TutorLessonFolderDTO] = []
    @State private var briefing: TutorBriefingDTO?
    @State private var loading = false
    @State private var busyFile: String?
    @State private var statusBusyFolder: String?
    @State private var errorMessage: String?
    @State private var toastText: String?

    // Native PDF QuickLook & Multi-File WeChat Share
    @State private var previewURL: URL?
    @State private var sharePayload: SharePayload?

    // Native Audio Player
    @StateObject private var audioPlayer = TutorAudioPlayer()

    // Post-Class Wrap-Up Form
    @State private var wrapHours: Double = 1.0
    @State private var wrapPayment = "paid"
    @State private var wrapSummary = ""
    @State private var wrapFeedback = true
    @State private var wrapSubmitting = false
    @State private var generatedFeedback: String?

    private struct SharePayload: Identifiable {
        let id = UUID()
        let items: [URL]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                studentHeaderCard

                DuskSegmentedControl(
                    options: [(0, "成品发微信"), (1, "课前简报"), (2, "课后收尾")],
                    selection: $segment
                )

                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(VesselTheme.apricot)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .vesselCard(padding: 12)
                }

                if segment == 0 {
                    deliverablesSection
                } else if segment == 1 {
                    briefingSection
                } else {
                    wrapUpSection
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 32)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(DuskBackdrop(accentTint: VesselTheme.mint))
        .navigationTitle(student.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await loadData() } } label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel("刷新")
            }
        }
        .task { await loadData() }
        .onDisappear { audioPlayer.stop() }
        .sheet(item: $sharePayload) { payload in
            NativeShareSheet(items: payload.items)
        }
        .quickLookPreview($previewURL)
        .overlay(alignment: .top) {
            if let toastText {
                Text(toastText)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(VesselTheme.canvas)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(VesselTheme.mint, in: Capsule())
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }

    private var studentHeaderCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(student.compactSchedule)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(VesselTheme.mint)
                Spacer()
                if let rate = student.rateLabel, !rate.isEmpty {
                    Text(rate)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(VesselTheme.muted)
                }
            }
            if let summary = student.progressSummary, !summary.isEmpty {
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(VesselTheme.ink.opacity(0.85))
                    .lineLimit(3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .vesselCard(accent: VesselTheme.mint, padding: 14)
    }

    // MARK: - Segment 0: Deliverables & WeChat Share

    @ViewBuilder private var deliverablesSection: some View {
        if loading && lessons.isEmpty {
            HStack(spacing: 10) {
                ProgressView().tint(VesselTheme.mint)
                Text("正在读取成品目录…").font(.subheadline).foregroundStyle(VesselTheme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .vesselCard()
        } else if lessons.isEmpty {
            Text("这个学生还没有已生成的课次成品。")
                .font(.subheadline)
                .foregroundStyle(VesselTheme.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .vesselCard()
        } else {
            ForEach(lessons.prefix(10)) { lesson in
                lessonCard(lesson)
            }
        }
    }

    private func lessonCard(_ lesson: TutorLessonFolderDTO) -> some View {
        let status = lesson.deliveryStatus ?? "ready"
        let statusColor: Color = status == "sent" ? VesselTheme.mint : (status == "postponed" ? VesselTheme.apricot : VesselTheme.flamingo)
        let studentFiles = lesson.studentFiles ?? []
        let teacherFiles = lesson.teacherFiles ?? []
        let audioFiles = lesson.studentAudioFiles ?? lesson.audioFiles ?? []
        let bundle = lesson.allStudentDeliverables

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(lesson.name)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(VesselTheme.butter)
                    .lineLimit(2)
                Spacer()
                Button {
                    Task { await cycleStatus(lesson) }
                } label: {
                    Text(statusBusyFolder == lesson.path ? "…" : TutorAPIClient.deliveryLabel(for: status))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(statusColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(statusColor.opacity(0.16), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(statusBusyFolder != nil)
            }

            if !bundle.isEmpty {
                Button {
                    Task { await shareBundle(bundle, key: lesson.path) }
                } label: {
                    Label(busyFile == lesson.path ? "正在准备学生文件…" : "一键发学生文件给微信（\(bundle.count) 份）",
                          systemImage: "paperplane.fill")
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 2)
                }
                .buttonStyle(DuskButton(primary: true, accent: VesselTheme.mint, fullWidth: true))
                .disabled(busyFile != nil)
            }

            if !studentFiles.isEmpty {
                fileGroup(title: "学生版文档", files: studentFiles, isAudio: false)
            }
            if !audioFiles.isEmpty {
                fileGroup(title: "配套音频", files: audioFiles, isAudio: true)
            }
            if !teacherFiles.isEmpty {
                fileGroup(title: "教师版（仅自用）", files: teacherFiles, isAudio: false)
            }
        }
        .vesselCard(padding: 15)
    }

    private func fileGroup(title: String, files: [TutorFileItemDTO], isAudio: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(VesselTheme.muted)
            ForEach(files) { file in
                let isPlaying = audioPlayer.playingPath == file.path && audioPlayer.isPlaying
                HStack(spacing: 10) {
                    Button {
                        if isAudio {
                            Task { await toggleAudio(file) }
                        } else {
                            Task { await openPreview(file) }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: isAudio ? (isPlaying ? "pause.circle.fill" : "play.circle.fill") : "doc.richtext")
                                .font(.body)
                                .foregroundStyle(isAudio ? VesselTheme.mint : VesselTheme.butter)
                            Text(file.name)
                                .font(.caption)
                                .foregroundStyle(VesselTheme.ink)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if busyFile == file.path {
                                ProgressView().scaleEffect(0.75).tint(VesselTheme.mint)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(busyFile != nil)

                    Button {
                        Task { await shareSingle(file) }
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.caption)
                            .foregroundStyle(VesselTheme.ink)
                            .frame(width: 30, height: 30)
                            .background(VesselTheme.elevated, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(busyFile != nil)
                    .accessibilityLabel("分享 \(file.name)")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(VesselTheme.glassDark.opacity(0.75), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
        }
    }

    // MARK: - Segment 1: Pre-Class Briefing

    @ViewBuilder private var briefingSection: some View {
        if let briefing {
            if let carry = briefing.carryoverScope, !carry.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("本节接续范围").font(.caption.weight(.bold)).foregroundStyle(VesselTheme.mint)
                    Text(carry).font(.subheadline).foregroundStyle(VesselTheme.ink)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .vesselCard(accent: VesselTheme.mint, padding: 15)
            }

            if let checks = briefing.answerQuickCheck, !checks.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("课堂速查要点").font(.headline.weight(.bold)).foregroundStyle(VesselTheme.butter)
                    ForEach(Array(checks.enumerated()), id: \.offset) { _, line in
                        Text("• \(line)").font(.subheadline).foregroundStyle(VesselTheme.ink)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .vesselCard(padding: 15)
            }

            if let errors = briefing.retestErrors, !errors.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("待复测错题（\(errors.count)）").font(.headline.weight(.bold)).foregroundStyle(VesselTheme.apricot)
                    ForEach(errors.prefix(20)) { err in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(err.item).font(.subheadline.weight(.semibold)).foregroundStyle(VesselTheme.ink)
                            if let note = err.note, !note.isEmpty {
                                Text(note).font(.caption).foregroundStyle(VesselTheme.muted)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .vesselCard(padding: 15)
            }

            if let quiz = briefing.vocabQuizItems, !quiz.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("课前听写 / 抽查词条").font(.headline.weight(.bold)).foregroundStyle(VesselTheme.flamingo)
                    ForEach(quiz.prefix(20)) { item in
                        HStack {
                            Text(item.text).font(.subheadline.weight(.semibold)).foregroundStyle(VesselTheme.ink)
                            Spacer()
                            if let note = item.note, !note.isEmpty {
                                Text(note).font(.caption).foregroundStyle(VesselTheme.muted).lineLimit(1)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .vesselCard(padding: 15)
            }

            if (briefing.carryoverScope?.isEmpty ?? true)
                && (briefing.answerQuickCheck?.isEmpty ?? true)
                && (briefing.retestErrors?.isEmpty ?? true)
                && (briefing.vocabQuizItems?.isEmpty ?? true) {
                Text("暂无待复测错题或课前简报要点。")
                    .font(.subheadline)
                    .foregroundStyle(VesselTheme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .vesselCard()
            }
        } else {
            HStack(spacing: 10) {
                ProgressView().tint(VesselTheme.mint)
                Text("正在加载课前简报…").font(.subheadline).foregroundStyle(VesselTheme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .vesselCard()
        }
    }

    // MARK: - Segment 2: 10-Second Post-Class Wrap-Up

    private var wrapUpSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("本节课时").font(.caption.weight(.semibold)).foregroundStyle(VesselTheme.muted)
                HStack(spacing: 8) {
                    ForEach([1.0, 1.5, 2.0], id: \.self) { h in
                        Button(h == floor(h) ? "\(Int(h)) 小时" : String(format: "%.1f 小时", h)) {
                            wrapHours = h
                            VesselHaptics.shared.play(.tab)
                        }
                        .buttonStyle(DuskButton(primary: wrapHours == h, accent: VesselTheme.butter, fullWidth: true))
                    }
                }
            }
            .vesselCard(padding: 15)

            VStack(alignment: .leading, spacing: 8) {
                Text("收款状态").font(.caption.weight(.semibold)).foregroundStyle(VesselTheme.muted)
                DuskSegmentedControl(
                    options: [("paid", "已收款"), ("unpaid", "待收款"), ("postponed", "顺延")],
                    selection: $wrapPayment
                )
            }
            .vesselCard(padding: 15)

            VStack(alignment: .leading, spacing: 8) {
                Text("课堂小结").font(.caption.weight(.semibold)).foregroundStyle(VesselTheme.muted)
                TextField("记下本节重点、学生掌握情况或下节接续…", text: $wrapSummary, axis: .vertical)
                    .lineLimit(3...6)
                    .font(.subheadline)
                    .foregroundStyle(VesselTheme.ink)
                    .padding(12)
                    .background(VesselTheme.glassDark, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(VesselTheme.hairlineSoft))
                Toggle("同时拟定家长微信反馈", isOn: $wrapFeedback)
                    .font(.subheadline)
                    .tint(VesselTheme.mint)
                    .padding(.top, 4)
            }
            .vesselCard(padding: 15)

            Button {
                Task { await submitWrapUp() }
            } label: {
                Label(wrapSubmitting ? "正在保存…" : "提交课后收尾", systemImage: "checkmark.circle.fill")
                    .font(.headline.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)
            }
            .buttonStyle(DuskButton(primary: true, accent: VesselTheme.butter, fullWidth: true))
            .disabled(wrapSubmitting || wrapSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if let fb = generatedFeedback, !fb.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("家长微信反馈草稿").font(.subheadline.weight(.bold)).foregroundStyle(VesselTheme.mint)
                        Spacer()
                        Button("复制发微信") {
                            UIPasteboard.general.string = fb
                            VesselHaptics.shared.play(.check)
                            showToast("已复制家长反馈")
                        }
                        .buttonStyle(DuskButton(primary: true, accent: VesselTheme.mint))
                    }
                    Text(fb).font(.subheadline).foregroundStyle(VesselTheme.ink).textSelection(.enabled)
                }
                .vesselCard(accent: VesselTheme.mint, padding: 15)
            }
        }
    }

    // MARK: - Actions

    private func loadData() async {
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            async let lessonsTask = api.fetchLessons(studentId: student.id)
            async let briefingTask = api.fetchBriefing(studentId: student.id)
            lessons = try await lessonsTask
            briefing = try? await briefingTask
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func cycleStatus(_ lesson: TutorLessonFolderDTO) async {
        let next = TutorAPIClient.nextDeliveryStatus(after: lesson.deliveryStatus)
        statusBusyFolder = lesson.path
        defer { statusBusyFolder = nil }
        do {
            let confirmed = try await api.setDeliveryStatus(folder: lesson.path, status: next)
            VesselHaptics.shared.play(.check)
            showToast("已标记为「\(TutorAPIClient.deliveryLabel(for: confirmed))」")
            lessons = (try? await api.fetchLessons(studentId: student.id)) ?? lessons
            await api.refreshOverview()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func openPreview(_ file: TutorFileItemDTO) async {
        busyFile = file.path
        defer { busyFile = nil }
        do {
            previewURL = try await api.downloadFile(remotePath: file.path, suggestedName: file.name)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func shareSingle(_ file: TutorFileItemDTO) async {
        busyFile = file.path
        defer { busyFile = nil }
        do {
            let local = try await api.downloadFile(remotePath: file.path, suggestedName: file.name)
            sharePayload = SharePayload(items: [local])
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func shareBundle(_ files: [TutorFileItemDTO], key: String) async {
        busyFile = key
        defer { busyFile = nil }
        do {
            var urls: [URL] = []
            for f in files.prefix(10) {
                urls.append(try await api.downloadFile(remotePath: f.path, suggestedName: f.name))
            }
            if !urls.isEmpty { sharePayload = SharePayload(items: urls) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func toggleAudio(_ file: TutorFileItemDTO) async {
        if audioPlayer.playingPath == file.path {
            audioPlayer.togglePause()
            return
        }
        busyFile = file.path
        defer { busyFile = nil }
        do {
            let local = try await api.downloadFile(remotePath: file.path, suggestedName: file.name)
            audioPlayer.play(url: local, path: file.path)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func submitWrapUp() async {
        let note = wrapSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !note.isEmpty else { return }
        wrapSubmitting = true
        errorMessage = nil
        defer { wrapSubmitting = false }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let payload = TutorWrapUpPayload(
            date: formatter.string(from: .now),
            summaryNote: note,
            hours: wrapHours,
            paymentStatus: wrapPayment,
            logSession: true,
            generateParentFeedback: wrapFeedback,
            generateAccumulation: false,
            newErrors: []
        )
        do {
            let reply = try await api.submitWrapUp(studentId: student.id, payload: payload)
            generatedFeedback = reply.parentFeedback
            wrapSummary = ""
            VesselHaptics.shared.play(.deposit)
            showToast("课后收尾已记录")
            await api.refreshOverview()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func showToast(_ text: String) {
        withAnimation(.easeOut(duration: 0.2)) { toastText = text }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(.easeIn(duration: 0.2)) { toastText = nil }
        }
    }
}

private struct NativeShareSheet: UIViewControllerRepresentable {
    let items: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

@MainActor private final class TutorAudioPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var playingPath: String?
    @Published private(set) var isPlaying = false
    private var player: AVAudioPlayer?

    func play(url: URL, path: String) {
        stop()
        do {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .default)
            try? session.setActive(true)
            let p = try AVAudioPlayer(contentsOf: url)
            p.delegate = self
            p.prepareToPlay()
            p.play()
            player = p
            playingPath = path
            isPlaying = true
        } catch {
            stop()
        }
    }

    func togglePause() {
        guard let player else { return }
        if player.isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
    }

    func stop() {
        player?.stop()
        player = nil
        playingPath = nil
        isPlaying = false
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.isPlaying = false
            self.playingPath = nil
        }
    }
}
