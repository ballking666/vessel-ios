import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor struct TutorChatSectionView: View {
    let student: TutorStudentDTO
    @ObservedObject var api: TutorAPIClient
    @Binding var chatHistory: TutorChatHistoryDTO?
    let onOpenStudio: () -> Void
    let onPreviewPath: (String, String) -> Void
    let onSharePaths: ([String], String?) -> Void
    let onPlayAudioPath: (String, String) -> Void
    let onToast: (String) -> Void
    let onLessonsMayHaveChanged: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var turnMode = "discuss"
    @State private var draftText = ""
    @State private var pendingFiles: [TutorUploadFile] = []
    @State private var pickedPhotos: [PhotosPickerItem] = []
    @State private var showFileImporter = false
    @State private var sending = false
    @State private var stopping = false
    @State private var lockingId: String?
    @State private var errorMessage: String?

    private var messages: [TutorChatMessageDTO] { chatHistory?.messages ?? [] }
    private var activeJob: TutorChatJobDTO? {
        if let active = chatHistory?.activeJob, active.isRunning { return active }
        if let latest = chatHistory?.latestJob, latest.isRunning { return latest }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            modeAndStudioBar

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(VesselTheme.apricot)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .vesselCard(padding: 10)
            }

            if messages.isEmpty && activeJob == nil {
                emptyStarterCard
            } else {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(messages.suffix(24)) { msg in
                        messageBubble(msg)
                    }
                    if let job = activeJob {
                        activeJobBubble(job)
                    }
                }
            }

            composerCard
        }
        .task(id: activeJob?.jobId ?? "idle") {
            await pollWhileRunning()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await refreshChat() }
            }
        }
        .onChange(of: pickedPhotos) { _, items in
            guard !items.isEmpty else { return }
            Task { await attachPhotos(items) }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.pdf, .plainText, .audio, .data],
            allowsMultipleSelection: true
        ) { result in
            handleImportedFiles(result)
        }
    }

    private var modeAndStudioBar: some View {
        HStack(spacing: 8) {
            DuskSegmentedControl(
                options: [("discuss", "先聊方案"), ("produce", "直接出稿")],
                selection: $turnMode
            )

            Button {
                onOpenStudio()
            } label: {
                Label("蓝图", systemImage: "sparkles")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(VesselTheme.canvas)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(VesselTheme.butter, in: Capsule())
            }
            .buttonStyle(.plain)

            if !messages.isEmpty && activeJob == nil {
                Button {
                    Task { await clearChat() }
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(VesselTheme.muted)
                        .frame(width: 32, height: 32)
                        .background(VesselTheme.card, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空新开一轮")
            }
        }
    }

    private var emptyStarterCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "bubble.left.and.text.bubble.right.fill")
                    .foregroundStyle(VesselTheme.mint)
                Text("原生 AI 教研对话")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(VesselTheme.butter)
            }
            Text("自动带入 \(student.name) 的进度、错词本与已勾选资料源；聊妥后可一键锁定方案或点右上角「蓝图」直接出稿。")
                .font(.caption)
                .foregroundStyle(VesselTheme.muted)
                .fixedSize(horizontal: false, vertical: true)

            let starters = [
                "结合上次进度和待复测错词，帮我规划下节课的讲练节奏与重点。",
                "帮我核对已勾选材料里的易错点和考法，先讨论不出 PDF。",
                "帮我给家长拟一条自然、不官腔的课前提醒微信。"
            ]
            ForEach(starters, id: \.self) { prompt in
                Button {
                    draftText = prompt
                } label: {
                    HStack {
                        Text(prompt)
                            .font(.caption)
                            .foregroundStyle(VesselTheme.ink)
                            .multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: "arrow.up.left")
                            .font(.caption2)
                            .foregroundStyle(VesselTheme.mint)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 9)
                    .background(VesselTheme.glassDark.opacity(0.8), in: RoundedRectangle(cornerRadius: 11))
                }
                .buttonStyle(.plain)
            }
        }
        .vesselCard(accent: VesselTheme.mint, padding: 14)
    }

    private func messageBubble(_ msg: TutorChatMessageDTO) -> some View {
        let isUser = msg.role == "user"
        return VStack(alignment: isUser ? .trailing : .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                if !msg.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(msg.text)
                        .font(.subheadline)
                        .foregroundStyle(isUser ? VesselTheme.butter : VesselTheme.ink)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let attachments = msg.attachments, !attachments.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(attachments) { att in
                                Label(att.name, systemImage: att.kind == "image" ? "photo.fill" : "doc.fill")
                                    .font(.caption2)
                                    .foregroundStyle(VesselTheme.mint)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(VesselTheme.glassDark, in: Capsule())
                            }
                        }
                    }
                }

                if let artifacts = msg.artifacts {
                    let files = artifacts.allFiles
                    if !files.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("本轮产出文件")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(VesselTheme.mint)
                            ForEach(files) { file in
                                let isAudio = file.kind == "audio" || file.path.lowercased().hasSuffix(".mp3")
                                HStack(spacing: 8) {
                                    Button {
                                        if isAudio {
                                            onPlayAudioPath(file.path, file.label)
                                        } else {
                                            onPreviewPath(file.path, file.label)
                                        }
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: isAudio ? "play.circle.fill" : "doc.richtext")
                                                .foregroundStyle(isAudio ? VesselTheme.mint : VesselTheme.butter)
                                            Text(file.label)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(VesselTheme.ink)
                                                .lineLimit(1)
                                            Spacer()
                                        }
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        onSharePaths([file.path], nil)
                                    } label: {
                                        Image(systemName: "square.and.arrow.up")
                                            .font(.caption2)
                                            .foregroundStyle(VesselTheme.ink)
                                            .frame(width: 26, height: 26)
                                            .background(VesselTheme.elevated, in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 7)
                                .background(VesselTheme.glassDark.opacity(0.85), in: RoundedRectangle(cornerRadius: 10))
                            }
                        }
                    }

                    if let drafts = artifacts.wechatDrafts, !drafts.isEmpty {
                        ForEach(drafts) { draft in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(draft.label)
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(VesselTheme.apricot)
                                    Spacer()
                                    Button("复制") {
                                        UIPasteboard.general.string = draft.text
                                        VesselHaptics.shared.play(.check)
                                        onToast("已复制\(draft.label)")
                                    }
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(VesselTheme.mint)
                                }
                                Text(draft.text)
                                    .font(.caption)
                                    .foregroundStyle(VesselTheme.ink)
                                    .textSelection(.enabled)
                            }
                            .padding(10)
                            .background(VesselTheme.glassDark.opacity(0.8), in: RoundedRectangle(cornerRadius: 11))
                        }
                    }

                    if !isUser, let replies = artifacts.suggestedReplies, !replies.isEmpty, msg.id == messages.last?.id, activeJob == nil {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(replies.prefix(3), id: \.self) { reply in
                                    Button(reply) {
                                        draftText = reply
                                        Task { await sendMessage() }
                                    }
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(VesselTheme.mint)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(VesselTheme.mint.opacity(0.14), in: Capsule())
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                if !isUser && msg.text.count >= 24 {
                    HStack {
                        Spacer()
                        Button {
                            Task { await lockAsPlan(msg) }
                        } label: {
                            Label(lockingId == msg.id ? "锁定中…" : "锁定为本课方案", systemImage: "pin.fill")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(VesselTheme.butter)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(VesselTheme.butter.opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(lockingId != nil)
                    }
                }
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                (isUser ? VesselTheme.butter.opacity(0.12) : VesselTheme.card.opacity(0.95)),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isUser ? VesselTheme.butter.opacity(0.28) : VesselTheme.hairlineSoft, lineWidth: 0.9)
            )
        }
    }

    private func activeJobBubble(_ job: TutorChatJobDTO) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let partial = job.partialText, !partial.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(partial)
                    .font(.subheadline)
                    .foregroundStyle(VesselTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                ProgressView().tint(VesselTheme.mint).scaleEffect(0.85)
                VStack(alignment: .leading, spacing: 2) {
                    Text(job.stage ?? "正在思考与处理…")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(VesselTheme.mint)
                    Text("切去回微信不影响后台生成，切回来自动续接")
                        .font(.caption2)
                        .foregroundStyle(VesselTheme.muted)
                }
                Spacer()
                Button {
                    Task { await stopActiveJob() }
                } label: {
                    Text(stopping ? "停止中" : "停止")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(VesselTheme.flamingo)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(VesselTheme.flamingo.opacity(0.16), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(stopping)
            }
        }
        .vesselCard(accent: VesselTheme.mint, padding: 13)
    }

    private var composerCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            if !pendingFiles.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(pendingFiles.enumerated()), id: \.offset) { idx, file in
                            HStack(spacing: 5) {
                                Text(file.filename).font(.caption2).foregroundStyle(VesselTheme.mint).lineLimit(1)
                                Button {
                                    pendingFiles.remove(at: idx)
                                } label: {
                                    Image(systemName: "xmark.circle.fill").font(.caption2).foregroundStyle(VesselTheme.muted)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(VesselTheme.glassDark, in: Capsule())
                        }
                    }
                }
            }

            TextField(
                turnMode == "discuss" ? "聊学情方案、核对原稿细节（只读不出 PDF）…" : "输入指令直接出课件、音频或改稿…",
                text: $draftText,
                axis: .vertical
            )
            .lineLimit(2...5)
            .font(.subheadline)
            .foregroundStyle(VesselTheme.ink)
            .padding(11)
            .background(VesselTheme.glassDark, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(VesselTheme.hairlineSoft))

            HStack(spacing: 8) {
                PhotosPicker(selection: $pickedPhotos, maxSelectionCount: 6, matching: .images) {
                    Label("照片", systemImage: "photo")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(VesselTheme.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(VesselTheme.glassDark, in: Capsule())
                }

                Button {
                    showFileImporter = true
                } label: {
                    Label("文件", systemImage: "paperclip")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(VesselTheme.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(VesselTheme.glassDark, in: Capsule())
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    Task { await sendMessage() }
                } label: {
                    HStack(spacing: 5) {
                        if sending { ProgressView().tint(VesselTheme.canvas).scaleEffect(0.75) }
                        else { Image(systemName: "paperplane.fill") }
                        Text(turnMode == "discuss" ? "发送" : "出稿")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(VesselTheme.canvas)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(turnMode == "discuss" ? VesselTheme.mint : VesselTheme.butter, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(
                    sending || activeJob != nil ||
                    (draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pendingFiles.isEmpty)
                )
            }
        }
        .vesselCard(padding: 13)
    }

    // MARK: - Actions

    private func refreshChat() async {
        do {
            let latest = try await api.fetchChat(studentId: student.id)
            let wasRunning = activeJob != nil
            chatHistory = latest
            if wasRunning && !(latest.activeJob?.isRunning ?? false) {
                onLessonsMayHaveChanged()
            }
        } catch {
            // Silently keep cached view on background refresh
        }
    }

    private func pollWhileRunning() async {
        while !Task.isCancelled {
            guard activeJob != nil else { return }
            try? await Task.sleep(for: .milliseconds(1200))
            if Task.isCancelled { return }
            do {
                let latest = try await api.fetchChat(studentId: student.id)
                chatHistory = latest
                if !(latest.activeJob?.isRunning ?? false) {
                    onLessonsMayHaveChanged()
                    return
                }
            } catch {
                // Keep trying while app returns from background
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func sendMessage() async {
        let text = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !pendingFiles.isEmpty else { return }
        sending = true
        errorMessage = nil
        let filesToSend = pendingFiles
        defer { sending = false }
        do {
            let start = try await api.startChat(
                studentId: student.id,
                message: text,
                turnMode: turnMode,
                files: filesToSend
            )
            draftText = ""
            pendingFiles = []
            chatHistory = TutorChatHistoryDTO(
                ok: true,
                scope: start.scope,
                messages: start.messages ?? messages,
                activeJob: start.job,
                latestJob: start.job,
                error: nil
            )
            VesselHaptics.shared.play(.deposit)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func stopActiveJob() async {
        stopping = true
        defer { stopping = false }
        do {
            try await api.cancelChat(studentId: student.id)
            await refreshChat()
            onToast("已停止生成")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func clearChat() async {
        do {
            try await api.resetChat(studentId: student.id)
            await refreshChat()
            onToast("已归档旧对话，开启新回合")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func lockAsPlan(_ msg: TutorChatMessageDTO) async {
        lockingId = msg.id
        defer { lockingId = nil }
        let firstLine = msg.text.split(separator: "\n")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { $0.count >= 4 }) ?? "\(student.name) 本课方案"
        let title = String(firstLine.prefix(24))
        do {
            try await api.savePlanNote(studentId: student.id, title: title, content: msg.text)
            VesselHaptics.shared.play(.check)
            onToast("已锁定方案到 Studio")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func attachPhotos(_ items: [PhotosPickerItem]) async {
        defer { pickedPhotos = [] }
        let stamp = Int(Date().timeIntervalSince1970)
        for (idx, item) in items.enumerated() {
            if let raw = try? await item.loadTransferable(type: Data.self) {
                let jpeg = UIImage(data: raw)?.jpegData(compressionQuality: 0.85) ?? raw
                pendingFiles.append(TutorUploadFile(
                    filename: "chat_\(stamp)_\(idx + 1).jpg",
                    mimeType: "image/jpeg",
                    data: jpeg
                ))
            }
        }
    }

    private func handleImportedFiles(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result else { return }
        for url in urls.prefix(6) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url), !data.isEmpty {
                let name = url.lastPathComponent
                pendingFiles.append(TutorUploadFile(
                    filename: name,
                    mimeType: TutorAPIClient.mimeType(for: name),
                    data: data
                ))
            }
        }
    }
}
