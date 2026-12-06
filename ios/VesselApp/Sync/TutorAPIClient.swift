import Combine
import Foundation

// MARK: - Native Tutor API DTOs (matching Vessel /api/tutor/* contracts)

struct TutorOverviewDTO: Codable {
    let students: [TutorStudentDTO]?
    let wechatDrafts: [TutorWechatDraftDTO]?
    let recentSessions: [TutorSessionDTO]?

    enum CodingKeys: String, CodingKey {
        case students
        case wechatDrafts = "wechat_drafts"
        case recentSessions = "recent_sessions"
    }
}

struct TutorStudentDTO: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let status: String
    let rateLabel: String?
    let scheduleText: String?
    let progressSummary: String?
    let weekdays: [Int]?
    let dueErrorCount: Int?
    let latestLabel: String?
    let latestDeliveryStatus: String?
    let latestStudentFiles: [String]?
    let latestStudentPath: String?
    let latestTeacherPath: String?

    enum CodingKeys: String, CodingKey {
        case id, name, status, weekdays
        case rateLabel = "rate_label"
        case scheduleText = "schedule_text"
        case progressSummary = "progress_summary"
        case dueErrorCount = "due_error_count"
        case latestLabel = "latest_label"
        case latestDeliveryStatus = "latest_delivery_status"
        case latestStudentFiles = "latest_student_files"
        case latestStudentPath = "latest_student_path"
        case latestTeacherPath = "latest_teacher_path"
    }

    var compactSchedule: String {
        let raw = (scheduleText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? "排课待定" : raw
    }

    func classDayBadge(now: Date = .now, calendar: Calendar = .current) -> (label: String, isToday: Bool)? {
        guard status == "active", let days = weekdays, !days.isEmpty else { return nil }
        func isoWeekday(_ date: Date) -> Int {
            let w = calendar.component(.weekday, from: date)
            return w == 1 ? 7 : w - 1
        }
        if days.contains(isoWeekday(now)) { return ("今天上课", true) }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           days.contains(isoWeekday(tomorrow)) {
            return ("明天上课", false)
        }
        return nil
    }
}

struct TutorWechatDraftDTO: Codable, Identifiable, Equatable {
    var id: String { label + "|" + text }
    let label: String
    let text: String
}

struct TutorSessionDTO: Codable, Identifiable {
    var id: String { "\(studentId ?? studentName)-\(date)-\(sessionId ?? "regular")" }
    let date: String
    let studentId: String?
    let sessionId: String?
    let studentName: String
    let hours: Double
    let paymentStatus: String
    let amountRmb: Double?
    let note: String?

    enum CodingKeys: String, CodingKey {
        case date, hours, note
        case studentId = "student_id"
        case sessionId = "session_id"
        case studentName = "student_name"
        case paymentStatus = "payment_status"
        case amountRmb = "amount_rmb"
    }
}

struct TutorFileItemDTO: Codable, Identifiable, Equatable {
    var id: String { path }
    let name: String
    let path: String
    let ext: String
}

struct TutorLessonFolderDTO: Codable, Identifiable, Equatable {
    var id: String { path }
    let name: String
    let path: String
    let updatedAt: String?
    let deliveryStatus: String?
    let wechatDraft: String?
    let studentFiles: [TutorFileItemDTO]?
    let teacherFiles: [TutorFileItemDTO]?
    let audioFiles: [TutorFileItemDTO]?
    let studentAudioFiles: [TutorFileItemDTO]?

    enum CodingKeys: String, CodingKey {
        case name, path
        case updatedAt = "updated_at"
        case deliveryStatus = "delivery_status"
        case wechatDraft = "wechat_draft"
        case studentFiles = "student_files"
        case teacherFiles = "teacher_files"
        case audioFiles = "audio_files"
        case studentAudioFiles = "student_audio_files"
    }

    var allStudentDeliverables: [TutorFileItemDTO] {
        var seen = Set<String>()
        let combined = (studentFiles ?? []) + (studentAudioFiles ?? audioFiles ?? [])
        return combined.filter { seen.insert($0.path).inserted }
    }
}

struct TutorLessonsResponseDTO: Codable {
    let ok: Bool
    let lessons: [TutorLessonFolderDTO]?
    let error: String?
}

struct TutorErrorRecordDTO: Codable, Identifiable, Equatable {
    var id: String { recordId ?? (item + "|" + (addedDate ?? "")) }
    let recordId: String?
    let retestStatus: String?
    let item: String
    let note: String?
    let addedDate: String?
    let mastered: Bool?
    let dueForReview: Bool?

    enum CodingKeys: String, CodingKey {
        case item, note, mastered
        case recordId = "id"
        case retestStatus = "retest_status"
        case addedDate = "added_date"
        case dueForReview = "due_for_review"
    }

    var effectiveStatus: String {
        if let s = retestStatus, !s.isEmpty { return s }
        return mastered == true ? "retested" : "open"
    }
}

struct TutorPlanBlockDTO: Codable, Identifiable, Equatable {
    let id: String
    let timeRange: String
    let title: String
    let minutes: Int

    enum CodingKeys: String, CodingKey {
        case id, title, minutes
        case timeRange = "time_range"
    }
}

struct TutorVocabQuizItemDTO: Codable, Identifiable, Equatable {
    var id: String { text + "|" + (printedPage ?? "") }
    let text: String
    let note: String?
    let printedPage: String?

    enum CodingKeys: String, CodingKey {
        case text, note
        case printedPage = "printed_page"
    }
}

struct TutorLiveNoteEntryDTO: Codable, Identifiable, Equatable {
    var id: String { (createdAt ?? "") + "|" + kind + "|" + text }
    let date: String?
    let kind: String
    let text: String
    let note: String?
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case date, kind, text, note
        case createdAt = "created_at"
    }
}

struct TutorBriefingLessonDTO: Codable, Equatable {
    let name: String
    let path: String
    let teacherPdf: String?
    let studentPdf: String?
    let audioFiles: [TutorFileItemDTO]?

    enum CodingKeys: String, CodingKey {
        case name, path
        case teacherPdf = "teacher_pdf"
        case studentPdf = "student_pdf"
        case audioFiles = "audio_files"
    }
}

struct TutorBriefingDTO: Codable, Equatable {
    let carryoverScope: String?
    let stagedInboxCount: Int?
    let vocabPadCount: Int?
    let effectiveTeachingStyle: String?
    let planBlocks: [TutorPlanBlockDTO]?
    let todayLiveNotes: [TutorLiveNoteEntryDTO]?
    let latestLesson: TutorBriefingLessonDTO?
    let answerQuickCheck: [String]?
    let vocabQuizItems: [TutorVocabQuizItemDTO]?
    let retestErrors: [TutorErrorRecordDTO]?

    enum CodingKeys: String, CodingKey {
        case carryoverScope = "carryover_scope"
        case stagedInboxCount = "staged_inbox_count"
        case vocabPadCount = "vocab_pad_count"
        case effectiveTeachingStyle = "effective_teaching_style"
        case planBlocks = "plan_blocks"
        case todayLiveNotes = "today_live_notes"
        case latestLesson = "latest_lesson"
        case answerQuickCheck = "answer_quick_check"
        case vocabQuizItems = "vocab_quiz_items"
        case retestErrors = "retest_errors"
    }
}

struct TutorInboxItemDTO: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let kind: String
    let sizeBytes: Int?
    let path: String
    let note: String?
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id, name, kind, path, note
        case sizeBytes = "size_bytes"
        case createdAt = "created_at"
    }
}

struct TutorInboxResponseDTO: Codable {
    let ok: Bool?
    let items: [TutorInboxItemDTO]?
    let added: [TutorInboxItemDTO]?
    let error: String?
}

struct TutorLiveNoteResponseDTO: Codable {
    let ok: Bool?
    let kind: String?
    let briefing: TutorBriefingDTO?
    let error: String?
}

struct TutorErrorStatusResponseDTO: Codable {
    let ok: Bool?
    let entry: TutorErrorRecordDTO?
    let error: String?
}

struct TutorRadarItemDTO: Codable, Identifiable, Equatable {
    var id: String { "\(studentId)-\(date)" }
    let studentId: String
    let studentName: String
    let date: String
    let weekday: Int
    let dayBadge: String
    let timeLabel: String
    let sessionTypeHint: String
    let isPostponed: Bool
    let hasPreparedLesson: Bool
    let deliveryStatus: String?
    let hasLoggedSession: Bool
    let paymentStatus: String?
    let pendingErrorsCount: Int
    let stagedInboxCount: Int
    let carryoverScope: String?

    enum CodingKeys: String, CodingKey {
        case date, weekday
        case studentId = "student_id"
        case studentName = "student_name"
        case dayBadge = "day_badge"
        case timeLabel = "time_label"
        case sessionTypeHint = "session_type_hint"
        case isPostponed = "is_postponed"
        case hasPreparedLesson = "has_prepared_lesson"
        case deliveryStatus = "delivery_status"
        case hasLoggedSession = "has_logged_session"
        case paymentStatus = "payment_status"
        case pendingErrorsCount = "pending_errors_count"
        case stagedInboxCount = "staged_inbox_count"
        case carryoverScope = "carryover_scope"
    }
}

struct TutorRadarResponseDTO: Codable {
    let ok: Bool?
    let today: String?
    let items: [TutorRadarItemDTO]?
    let error: String?
}

// MARK: - Native Chat, Studio, Sources & Grading DTOs

struct TutorChatAttachmentDTO: Codable, Identifiable, Equatable {
    var id: String { path }
    let name: String
    let kind: String
    let path: String
}

struct TutorChatArtifactFileDTO: Codable, Identifiable, Equatable {
    var id: String { path }
    let label: String
    let path: String
    let kind: String
    let side: String
    let lessonFolder: String?

    enum CodingKeys: String, CodingKey {
        case label, path, kind, side
        case lessonFolder = "lesson_folder"
    }
}

struct TutorChatDeliverableDTO: Codable, Identifiable, Equatable {
    var id: String { folder ?? files.first?.path ?? "deliverable" }
    let folder: String?
    let title: String?
    let files: [TutorChatArtifactFileDTO]
}

struct TutorChatArtifactsDTO: Codable, Equatable {
    let folder: String?
    let deliverables: [TutorChatDeliverableDTO]?
    let files: [TutorChatArtifactFileDTO]?
    let wechatDrafts: [TutorWechatDraftDTO]?
    let suggestedReplies: [String]?

    enum CodingKeys: String, CodingKey {
        case folder, deliverables, files
        case wechatDrafts = "wechat_drafts"
        case suggestedReplies = "suggested_replies"
    }

    var allFiles: [TutorChatArtifactFileDTO] {
        var seen = Set<String>()
        var result: [TutorChatArtifactFileDTO] = []
        for group in deliverables ?? [] {
            for f in group.files where seen.insert(f.path).inserted {
                result.append(f)
            }
        }
        for f in files ?? [] where seen.insert(f.path).inserted {
            result.append(f)
        }
        return result
    }
}

struct TutorChatMessageDTO: Codable, Identifiable, Equatable {
    let id: String
    let role: String
    let text: String
    let createdAt: String?
    let attachments: [TutorChatAttachmentDTO]?
    let artifacts: TutorChatArtifactsDTO?

    enum CodingKeys: String, CodingKey {
        case id, role, text, attachments, artifacts
        case createdAt = "created_at"
    }
}

struct TutorChatJobDTO: Codable, Identifiable, Equatable {
    var id: String { jobId }
    let jobId: String
    let scope: String
    let status: String
    let stage: String?
    let partialText: String?
    let error: String?
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case scope, status, stage, error
        case jobId = "job_id"
        case partialText = "partial_text"
        case updatedAt = "updated_at"
    }

    var isRunning: Bool { status == "pending" || status == "running" }
}

struct TutorChatHistoryDTO: Codable, Equatable {
    let ok: Bool?
    let scope: String?
    let messages: [TutorChatMessageDTO]?
    let activeJob: TutorChatJobDTO?
    let latestJob: TutorChatJobDTO?
    let error: String?

    enum CodingKeys: String, CodingKey {
        case ok, scope, messages, error
        case activeJob = "active_job"
        case latestJob = "latest_job"
    }
}

struct TutorChatStartResponseDTO: Codable {
    let ok: Bool?
    let scope: String?
    let job: TutorChatJobDTO?
    let messages: [TutorChatMessageDTO]?
    let error: String?
}

struct TutorSourceItemDTO: Codable, Identifiable, Equatable {
    let id: String
    let group: String
    let label: String
    let subtitle: String?
    let path: String?
    let defaultChecked: Bool?

    enum CodingKeys: String, CodingKey {
        case id, group, label, subtitle, path
        case defaultChecked = "default_checked"
    }
}

struct TutorSourcesResponseDTO: Codable {
    let ok: Bool?
    let sources: [TutorSourceItemDTO]?
    let selectedSourceIds: [String]?
    let error: String?

    enum CodingKeys: String, CodingKey {
        case ok, sources, error
        case selectedSourceIds = "selected_source_ids"
    }
}

struct TutorStudioBlueprintDTO: Codable, Identifiable, Equatable {
    let id: String
    let card: String
    let title: String
    let subtitle: String
    let accent: String?
    let recommended: Bool?
}

struct TutorStudioNoteDTO: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let content: String
    let pinned: Bool?
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, title, content, pinned
        case updatedAt = "updated_at"
    }
}

struct TutorStudioResponseDTO: Codable {
    let ok: Bool?
    let teachingStyle: String?
    let effectiveTeachingStyle: String?
    let notes: [TutorStudioNoteDTO]?
    let selectedSourceIds: [String]?
    let benchmarkSourceIds: [String]?
    let blueprints: [TutorStudioBlueprintDTO]?
    let error: String?

    enum CodingKeys: String, CodingKey {
        case ok, notes, blueprints, error
        case teachingStyle = "teaching_style"
        case effectiveTeachingStyle = "effective_teaching_style"
        case selectedSourceIds = "selected_source_ids"
        case benchmarkSourceIds = "benchmark_source_ids"
    }
}

struct TutorGradeDictationItemDTO: Codable, Identifiable, Equatable {
    var id: String { "\(no)|\(target)|\(studentWritten)" }
    let no: String
    let target: String
    let studentWritten: String
    let status: String
    let note: String?

    enum CodingKeys: String, CodingKey {
        case no, target, status, note
        case studentWritten = "student_written"
    }
}

struct TutorGradeSuggestedErrorDTO: Codable, Identifiable, Equatable {
    var id: String { item + "|" + (note ?? "") }
    let item: String
    let note: String?
}

struct TutorGradePayloadDTO: Codable, Equatable {
    let summary: String?
    let scoreText: String?
    let items: [TutorGradeDictationItemDTO]?
    let overallComment: String?
    let transcribedText: String?
    let topTwoRevisions: [String]?
    let upgradedVersion: String?
    let wechatDraft: String?
    let suggestedErrors: [TutorGradeSuggestedErrorDTO]?

    enum CodingKeys: String, CodingKey {
        case summary, items
        case scoreText = "score_text"
        case overallComment = "overall_comment"
        case transcribedText = "transcribed_text"
        case topTwoRevisions = "top_two_revisions"
        case upgradedVersion = "upgraded_version"
        case wechatDraft = "wechat_draft"
        case suggestedErrors = "suggested_errors"
    }
}

struct TutorGradeResponseDTO: Codable, Equatable {
    let ok: Bool?
    let mode: String?
    let folder: String?
    let pdf: String?
    let summary: String?
    let scoreText: String?
    let items: [TutorGradeDictationItemDTO]?
    let data: TutorGradePayloadDTO?
    let wechatDraft: String?
    let suggestedErrors: [TutorGradeSuggestedErrorDTO]?
    let error: String?

    enum CodingKeys: String, CodingKey {
        case ok, mode, folder, pdf, summary, items, data, error
        case scoreText = "score_text"
        case wechatDraft = "wechat_draft"
        case suggestedErrors = "suggested_errors"
    }

    var effectiveItems: [TutorGradeDictationItemDTO] { items ?? data?.items ?? [] }
    var effectiveSummary: String { summary ?? data?.summary ?? data?.overallComment ?? "" }
    var effectiveScoreText: String { scoreText ?? data?.scoreText ?? "" }
    var effectiveWechatDraft: String { wechatDraft ?? data?.wechatDraft ?? "" }
    var effectiveSuggestedErrors: [TutorGradeSuggestedErrorDTO] { suggestedErrors ?? data?.suggestedErrors ?? [] }
}

struct TutorUploadFile {
    let filename: String
    let mimeType: String
    let data: Data
}

struct TutorWrapUpPayload: Encodable {
    let date: String
    let summaryNote: String
    let hours: Double
    let paymentStatus: String
    let carryoverScope: String?
    let logSession: Bool
    let generateParentFeedback: Bool
    let generateAccumulation: Bool
    let newErrors: [String]

    enum CodingKeys: String, CodingKey {
        case date, hours
        case summaryNote = "summary_note"
        case paymentStatus = "payment_status"
        case carryoverScope = "carryover_scope"
        case logSession = "log_session"
        case generateParentFeedback = "generate_parent_feedback"
        case generateAccumulation = "generate_accumulation"
        case newErrors = "new_errors"
    }
}

struct TutorWrapUpResponseDTO: Decodable {
    let ok: Bool?
    let parentFeedback: String?
    let error: String?

    enum CodingKeys: String, CodingKey {
        case ok, error
        case parentFeedback = "parent_feedback"
    }
}

struct TutorStatusReplyDTO: Decodable {
    let ok: Bool
    let status: String?
    let error: String?
}

struct TutorQuickPhrase: Identifiable {
    let id: String
    let label: String
    let text: String

    static let defaults: [TutorQuickPhrase] = [
        TutorQuickPhrase(id: "meeting", label: "沿用会议", text: "还是上次那个会议哈。"),
        TutorQuickPhrase(id: "files", label: "发资料与听力", text: "练习和听力我放一起了，做题的时候用这段就行哈。"),
        TutorQuickPhrase(id: "paper", label: "请拍卷子", text: "卷子方便的时候拍给我哈，我先看一下，等会上课好讲。"),
        TutorQuickPhrase(id: "late", label: "收到晚交", text: "没事，发过来我现在看。"),
        TutorQuickPhrase(id: "postpone", label: "请假顺延", text: "好的没问题，那这次的材料我们顺延到下次课用哈。")
    ]
}

// MARK: - Native Tutor API Client

enum TutorAPIError: LocalizedError {
    case noServer
    case authRequired
    case badPasscode
    case serverError(String)
    case unreachable

    var errorDescription: String? {
        switch self {
        case .noServer: return "尚未配置电脑家教隧道地址。"
        case .authRequired: return "请先输入电脑端远程访问口令。"
        case .badPasscode: return "远程访问口令不正确，请核对后重试。"
        case .serverError(let msg): return msg
        case .unreachable: return "暂时连不上电脑家教库，请确认隧道正在运行。"
        }
    }
}

@MainActor final class TutorAPIClient: ObservableObject {
    static let passcodeAccount = "tutor.remote.passcode"

    @Published private(set) var students: [TutorStudentDTO] = []
    @Published private(set) var radarItems: [TutorRadarItemDTO] = []
    @Published private(set) var wechatDrafts: [TutorWechatDraftDTO] = []
    @Published private(set) var loading = false
    @Published private(set) var needsPasscode = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var connectedOrigin: String?
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var isUsingOfflineCache = false

    let offlineCache: TutorOfflineCache
    private let session: URLSession
    private var activeOrigin: URL?

    init(offlineCache: TutorOfflineCache = .shared) {
        self.offlineCache = offlineCache
        let cfg = URLSessionConfiguration.default
        cfg.httpShouldSetCookies = true
        cfg.httpCookieAcceptPolicy = .always
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 180
        session = URLSession(configuration: cfg)

        if let cached = offlineCache.loadOverview() {
            self.students = cached.students
            self.radarItems = cached.radarItems
            self.wechatDrafts = cached.wechatDrafts
            self.lastSyncedAt = cached.savedAt
            self.isUsingOfflineCache = true
        }
    }

    static func originString(for url: URL) -> String {
        guard let scheme = url.scheme, let host = url.host else { return "" }
        if let port = url.port { return "\(scheme)://\(host):\(port)" }
        return "\(scheme)://\(host)"
    }

    static func nextDeliveryStatus(after current: String?) -> String {
        switch current {
        case "ready": return "sent"
        case "sent": return "postponed"
        default: return "ready"
        }
    }

    static func deliveryLabel(for status: String?) -> String {
        switch status {
        case "sent": return "已发"
        case "postponed": return "顺延"
        case "ready": return "待发"
        default: return "待发"
        }
    }

    static func nextErrorStatus(after current: String) -> String {
        switch current {
        case "open": return "corrected"
        case "corrected": return "retested"
        default: return "open"
        }
    }

    static func errorStatusLabel(for status: String) -> String {
        switch status {
        case "retested": return "已复测通过"
        case "corrected": return "已订正"
        default: return "待复测"
        }
    }

    static func buildMultipartBody(boundary: String, files: [TutorUploadFile], note: String) -> Data {
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let fields: [(String, String)] = cleanNote.isEmpty ? [] : [("note", cleanNote)]
        return buildMultipartForm(boundary: boundary, fields: fields, fileFieldName: "files", files: files)
    }

    static func buildMultipartForm(
        boundary: String,
        fields: [(String, String)],
        fileFieldName: String,
        files: [TutorUploadFile]
    ) -> Data {
        var body = Data()
        func append(_ string: String) {
            if let data = string.data(using: .utf8) { body.append(data) }
        }
        for (name, value) in fields {
            append("--\(boundary)\r\n")
            append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
            append("\(value)\r\n")
        }
        for file in files {
            let safe = safeName(file.filename).replacingOccurrences(of: "\"", with: "_")
            append("--\(boundary)\r\n")
            append("Content-Disposition: form-data; name=\"\(fileFieldName)\"; filename=\"\(safe)\"\r\n")
            append("Content-Type: \(file.mimeType)\r\n\r\n")
            body.append(file.data)
            append("\r\n")
        }
        append("--\(boundary)--\r\n")
        return body
    }

    static func safeName(_ suggestion: String) -> String {
        let leaf = (suggestion.replacingOccurrences(of: "\\", with: "/") as NSString).lastPathComponent
        let clean = leaf.components(separatedBy: .controlCharacters).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty || clean.hasPrefix(".") || clean == "/" ? "教学文件" : clean
    }

    static func mimeType(for filename: String) -> String {
        let ext = (filename as NSString).pathExtension.lowercased()
        switch ext {
        case "pdf": return "application/pdf"
        case "docx": return "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        case "txt", "md": return "text/plain"
        case "mp3": return "audio/mpeg"
        case "m4a": return "audio/mp4"
        case "wav": return "audio/wav"
        case "png": return "image/png"
        case "webp": return "image/webp"
        case "mp4", "mov": return "video/mp4"
        default: return "image/jpeg"
        }
    }

    func setTunnelOrigin(_ pageURL: URL?) {
        guard let pageURL, let scheme = pageURL.scheme, let host = pageURL.host else {
            activeOrigin = nil
            connectedOrigin = nil
            if !students.isEmpty { isUsingOfflineCache = true }
            return
        }
        var comp = URLComponents()
        comp.scheme = scheme
        comp.host = host
        comp.port = pageURL.port
        activeOrigin = comp.url
    }

    func savedPasscode() -> String {
        (try? KeychainStore.read(account: Self.passcodeAccount)) ?? ""
    }

    func clearPasscode() {
        try? KeychainStore.write("", account: Self.passcodeAccount)
        needsPasscode = true
    }

    func unlock(passcode: String) async -> Bool {
        let trimmed = passcode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let origin = activeOrigin else {
            errorMessage = "请输入电脑终端里显示的远程访问口令。"
            return false
        }
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            try await performLogin(origin: origin, passcode: trimmed)
            try? KeychainStore.write(trimmed, account: Self.passcodeAccount)
            needsPasscode = false
            await refreshOverview()
            return errorMessage == nil
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func refreshOverview() async {
        guard activeOrigin != nil else {
            connectedOrigin = nil
            errorMessage = nil
            if !students.isEmpty { isUsingOfflineCache = true }
            return
        }
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            let data = try await requestData(path: "/api/tutor/state", method: "GET")
            let decoded = try JSONDecoder().decode(TutorOverviewDTO.self, from: data)
            students = decoded.students ?? []
            wechatDrafts = decoded.wechatDrafts ?? []
            connectedOrigin = activeOrigin?.host
            needsPasscode = false
            isUsingOfflineCache = false
            lastSyncedAt = Date()
            if let radarData = try? await requestData(path: "/api/tutor/dashboard/radar", method: "GET"),
               let decodedRadar = try? JSONDecoder().decode(TutorRadarResponseDTO.self, from: radarData),
               decodedRadar.ok != false {
                radarItems = decodedRadar.items ?? []
            }
            offlineCache.saveOverview(students: students, radarItems: radarItems, wechatDrafts: wechatDrafts)
        } catch TutorAPIError.authRequired {
            needsPasscode = true
            errorMessage = nil
        } catch {
            connectedOrigin = nil
            if !students.isEmpty {
                isUsingOfflineCache = true
            }
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Briefing, Lessons & Delivery

    func fetchBriefing(studentId: String) async throws -> TutorBriefingDTO {
        let escaped = studentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentId
        do {
            let data = try await requestData(path: "/api/tutor/students/\(escaped)/briefing", method: "GET")
            let decoded = try JSONDecoder().decode(TutorBriefingDTO.self, from: data)
            offlineCache.saveBriefing(decoded, studentId: studentId)
            return decoded
        } catch {
            if let cached = offlineCache.loadBriefing(studentId: studentId) {
                return cached
            }
            throw error
        }
    }

    func fetchLessons(studentId: String) async throws -> [TutorLessonFolderDTO] {
        let escaped = studentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentId
        do {
            let data = try await requestData(path: "/api/tutor/students/\(escaped)/lessons", method: "GET")
            let decoded = try JSONDecoder().decode(TutorLessonsResponseDTO.self, from: data)
            if !decoded.ok, let err = decoded.error { throw TutorAPIError.serverError(err) }
            let list = decoded.lessons ?? []
            offlineCache.saveLessons(list, studentId: studentId)
            return list
        } catch {
            if let cached = offlineCache.loadLessons(studentId: studentId) {
                return cached
            }
            throw error
        }
    }

    func setDeliveryStatus(folder: String, status: String) async throws -> String {
        let body = try JSONSerialization.data(withJSONObject: ["lesson_folder": folder, "status": status])
        let data = try await requestData(path: "/api/tutor/lessons/status", method: "POST", body: body)
        let decoded = try JSONDecoder().decode(TutorStatusReplyDTO.self, from: data)
        if !decoded.ok { throw TutorAPIError.serverError(decoded.error ?? "更新状态失败。") }
        return decoded.status ?? status
    }

    func submitWrapUp(studentId: String, payload: TutorWrapUpPayload) async throws -> TutorWrapUpResponseDTO {
        let escaped = studentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentId
        let body = try JSONEncoder().encode(payload)
        let data = try await requestData(path: "/api/tutor/students/\(escaped)/wrap-up", method: "POST", body: body)
        let decoded = try JSONDecoder().decode(TutorWrapUpResponseDTO.self, from: data)
        if let err = decoded.error, !err.isEmpty { throw TutorAPIError.serverError(err) }
        return decoded
    }

    // MARK: - Native AI Chat & Streaming/Reconnect

    func fetchChat(studentId: String) async throws -> TutorChatHistoryDTO {
        let escaped = studentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentId
        do {
            let data = try await requestData(path: "/api/tutor/chat/\(escaped)", method: "GET")
            let decoded = try JSONDecoder().decode(TutorChatHistoryDTO.self, from: data)
            if decoded.ok == false, let err = decoded.error { throw TutorAPIError.serverError(err) }
            offlineCache.saveChat(decoded, studentId: studentId)
            return decoded
        } catch {
            if let cached = offlineCache.loadChat(studentId: studentId) {
                return cached
            }
            throw error
        }
    }

    func startChat(
        studentId: String,
        message: String,
        turnMode: String = "discuss",
        files: [TutorUploadFile] = [],
        selectedSources: [String]? = nil,
        lockedPlan: String = ""
    ) async throws -> TutorChatStartResponseDTO {
        guard let origin = activeOrigin else { throw TutorAPIError.noServer }
        let escaped = studentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentId
        guard let url = URL(string: "/api/tutor/chat/\(escaped)", relativeTo: origin)?.absoluteURL else {
            throw TutorAPIError.unreachable
        }
        var fields: [(String, String)] = [
            ("message", message),
            ("client_turn_id", UUID().uuidString),
            ("turn_mode", turnMode)
        ]
        if let selectedSources,
           let json = try? JSONSerialization.data(withJSONObject: selectedSources),
           let str = String(data: json, encoding: .utf8) {
            fields.append(("selected_sources", str))
        }
        if !lockedPlan.isEmpty {
            fields.append(("locked_plan", lockedPlan))
        }
        let boundary = "VesselChat-\(UUID().uuidString)"
        let payload = Self.buildMultipartForm(boundary: boundary, fields: fields, fileFieldName: "files", files: files)
        let data = try await requestRaw(
            url: url,
            method: "POST",
            body: payload,
            contentType: "multipart/form-data; boundary=\(boundary)",
            allowRetry: true
        )
        let decoded = try JSONDecoder().decode(TutorChatStartResponseDTO.self, from: data)
        if decoded.ok == false, let err = decoded.error { throw TutorAPIError.serverError(err) }
        return decoded
    }

    func cancelChat(studentId: String) async throws {
        let escaped = studentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentId
        _ = try await requestData(path: "/api/tutor/chat/\(escaped)/cancel", method: "POST", body: Data("{}".utf8))
    }

    func resetChat(studentId: String) async throws {
        let escaped = studentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentId
        _ = try await requestData(path: "/api/tutor/chat/\(escaped)", method: "DELETE")
    }

    // MARK: - Sources, ★ Benchmarks & Studio Blueprints

    func fetchSources(studentId: String) async throws -> TutorSourcesResponseDTO {
        let escaped = studentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentId
        let data = try await requestData(path: "/api/tutor/students/\(escaped)/sources", method: "GET")
        let decoded = try JSONDecoder().decode(TutorSourcesResponseDTO.self, from: data)
        if decoded.ok == false, let err = decoded.error { throw TutorAPIError.serverError(err) }
        return decoded
    }

    func saveSelectedSources(studentId: String, ids: [String]) async throws -> [String] {
        let escaped = studentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentId
        let body = try JSONSerialization.data(withJSONObject: ["selected_source_ids": ids])
        let data = try await requestData(path: "/api/tutor/students/\(escaped)/sources/selection", method: "PUT", body: body)
        let decoded = try JSONDecoder().decode(TutorSourcesResponseDTO.self, from: data)
        return decoded.selectedSourceIds ?? ids
    }

    func fetchStudio(studentId: String) async throws -> TutorStudioResponseDTO {
        let escaped = studentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentId
        let data = try await requestData(path: "/api/tutor/students/\(escaped)/studio", method: "GET")
        let decoded = try JSONDecoder().decode(TutorStudioResponseDTO.self, from: data)
        if decoded.ok == false, let err = decoded.error { throw TutorAPIError.serverError(err) }
        return decoded
    }

    func saveBenchmarks(studentId: String, ids: [String]) async throws -> [String] {
        let escaped = studentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentId
        let body = try JSONSerialization.data(withJSONObject: ["benchmark_source_ids": ids])
        let data = try await requestData(path: "/api/tutor/students/\(escaped)/studio/benchmarks", method: "PUT", body: body)
        let decoded = try JSONDecoder().decode(TutorStudioResponseDTO.self, from: data)
        return decoded.benchmarkSourceIds ?? ids
    }

    func savePlanNote(studentId: String, title: String, content: String) async throws {
        let escaped = studentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentId
        let body = try JSONSerialization.data(withJSONObject: ["title": title, "content": content, "pinned": true])
        _ = try await requestData(path: "/api/tutor/students/\(escaped)/studio/notes", method: "POST", body: body)
    }

    func produceStudioCard(
        studentId: String,
        card: String,
        blueprintId: String? = nil,
        customInstruction: String = "",
        noteId: String? = nil,
        selectedSourceIds: [String]? = nil
    ) async throws -> TutorChatStartResponseDTO {
        let escaped = studentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentId
        var payload: [String: Any] = ["card": card]
        if let blueprintId, !blueprintId.isEmpty { payload["blueprint_id"] = blueprintId }
        if !customInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            payload["custom_instruction"] = customInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let noteId, !noteId.isEmpty { payload["note_id"] = noteId }
        if let selectedSourceIds { payload["selected_source_ids"] = selectedSourceIds }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let data = try await requestData(path: "/api/tutor/students/\(escaped)/studio/produce", method: "POST", body: body)
        let decoded = try JSONDecoder().decode(TutorChatStartResponseDTO.self, from: data)
        if decoded.ok == false, let err = decoded.error { throw TutorAPIError.serverError(err) }
        return decoded
    }

    // MARK: - Staging Inbox & Dispatch

    func fetchInbox(studentId: String) async throws -> [TutorInboxItemDTO] {
        let escaped = studentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentId
        let data = try await requestData(path: "/api/tutor/students/\(escaped)/inbox", method: "GET")
        let decoded = try JSONDecoder().decode(TutorInboxResponseDTO.self, from: data)
        if decoded.ok == false, let err = decoded.error { throw TutorAPIError.serverError(err) }
        return decoded.items ?? []
    }

    func uploadToInbox(studentId: String, files: [TutorUploadFile], note: String = "") async throws -> [TutorInboxItemDTO] {
        guard let origin = activeOrigin else { throw TutorAPIError.noServer }
        let escaped = studentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentId
        guard let url = URL(string: "/api/tutor/students/\(escaped)/inbox", relativeTo: origin)?.absoluteURL else {
            throw TutorAPIError.unreachable
        }
        let boundary = "VesselInbox-\(UUID().uuidString)"
        let payload = Self.buildMultipartBody(boundary: boundary, files: files, note: note)
        let data = try await requestRaw(
            url: url,
            method: "POST",
            body: payload,
            contentType: "multipart/form-data; boundary=\(boundary)",
            allowRetry: true
        )
        let decoded = try JSONDecoder().decode(TutorInboxResponseDTO.self, from: data)
        if decoded.ok == false, let err = decoded.error { throw TutorAPIError.serverError(err) }
        return decoded.items ?? []
    }

    func deleteInboxItem(studentId: String, itemId: String) async throws -> [TutorInboxItemDTO] {
        let escaped = studentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentId
        let escapedItem = itemId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? itemId
        let data = try await requestData(path: "/api/tutor/students/\(escaped)/inbox/\(escapedItem)", method: "DELETE")
        let decoded = try JSONDecoder().decode(TutorInboxResponseDTO.self, from: data)
        if decoded.ok == false, let err = decoded.error { throw TutorAPIError.serverError(err) }
        return decoded.items ?? []
    }

    func dispatchInbox(
        studentId: String,
        mode: String,
        prompt: String = "",
        clearAfter: Bool = true
    ) async throws -> TutorChatStartResponseDTO {
        let escaped = studentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentId
        let payload: [String: Any] = [
            "mode": mode,
            "prompt": prompt,
            "clear_after": clearAfter
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let data = try await requestData(path: "/api/tutor/students/\(escaped)/inbox/dispatch", method: "POST", body: body)
        let decoded = try JSONDecoder().decode(TutorChatStartResponseDTO.self, from: data)
        if decoded.ok == false, let err = decoded.error { throw TutorAPIError.serverError(err) }
        return decoded
    }

    // MARK: - Native Photo Grading (Dictation & Essay) + Error Bank Batch Commit

    func submitGrade(
        studentId: String,
        mode: String,
        images: [TutorUploadFile],
        title: String = "",
        referenceText: String = "",
        promptText: String = ""
    ) async throws -> TutorGradeResponseDTO {
        guard let origin = activeOrigin else { throw TutorAPIError.noServer }
        guard let url = URL(string: "/api/tutor/run/grade", relativeTo: origin)?.absoluteURL else {
            throw TutorAPIError.unreachable
        }
        var fields: [(String, String)] = [
            ("student", studentId),
            ("mode", mode)
        ]
        if !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fields.append(("title", title.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        if !referenceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fields.append(("reference_text", referenceText.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        if !promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fields.append(("prompt_text", promptText.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        let boundary = "VesselGrade-\(UUID().uuidString)"
        let payload = Self.buildMultipartForm(boundary: boundary, fields: fields, fileFieldName: "images", files: images)
        let data = try await requestRaw(
            url: url,
            method: "POST",
            body: payload,
            contentType: "multipart/form-data; boundary=\(boundary)",
            allowRetry: true
        )
        let decoded = try JSONDecoder().decode(TutorGradeResponseDTO.self, from: data)
        if decoded.ok == false, let err = decoded.error { throw TutorAPIError.serverError(err) }
        return decoded
    }

    func addErrorsBatch(studentId: String, items: [TutorGradeSuggestedErrorDTO]) async throws {
        let escaped = studentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentId
        let mapped = items.map { ["item": $0.item, "note": $0.note ?? ""] }
        let body = try JSONSerialization.data(withJSONObject: ["items": mapped])
        _ = try await requestData(path: "/api/tutor/errors/\(escaped)/batch", method: "POST", body: body)
    }

    func captureLiveNote(studentId: String, kind: String, text: String, note: String = "") async throws -> TutorBriefingDTO? {
        let escaped = studentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentId
        let body = try JSONSerialization.data(withJSONObject: ["kind": kind, "text": text, "note": note])
        let data = try await requestData(path: "/api/tutor/students/\(escaped)/live-note", method: "POST", body: body)
        let decoded = try JSONDecoder().decode(TutorLiveNoteResponseDTO.self, from: data)
        if decoded.ok == false, let err = decoded.error { throw TutorAPIError.serverError(err) }
        if let b = decoded.briefing { offlineCache.saveBriefing(b, studentId: studentId) }
        return decoded.briefing
    }

    func updateErrorStatus(errorId: String, status: String) async throws -> TutorErrorRecordDTO? {
        let escaped = errorId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? errorId
        let body = try JSONSerialization.data(withJSONObject: ["retest_status": status])
        let data = try await requestData(path: "/api/tutor/errors/\(escaped)/status", method: "POST", body: body)
        let decoded = try JSONDecoder().decode(TutorErrorStatusResponseDTO.self, from: data)
        if decoded.ok == false, let err = decoded.error { throw TutorAPIError.serverError(err) }
        return decoded.entry
    }

    // MARK: - Persistent Offline-Aware File Download (PDF & Audio)

    func cachedFileURL(remotePath: String, suggestedName: String? = nil) -> URL? {
        let fallbackName = (remotePath.replacingOccurrences(of: "\\", with: "/") as NSString).lastPathComponent
        let fileName = Self.safeName(suggestedName ?? fallbackName)
        return offlineCache.existingCachedFile(remotePath: remotePath, fileName: fileName)
    }

    func downloadFile(remotePath: String, suggestedName: String? = nil, forceRefresh: Bool = false) async throws -> URL {
        let fallbackName = (remotePath.replacingOccurrences(of: "\\", with: "/") as NSString).lastPathComponent
        let fileName = Self.safeName(suggestedName ?? fallbackName)
        if !forceRefresh, let cached = offlineCache.existingCachedFile(remotePath: remotePath, fileName: fileName) {
            if activeOrigin == nil || isUsingOfflineCache {
                return cached
            }
        }
        guard let origin = activeOrigin else {
            if let cached = offlineCache.existingCachedFile(remotePath: remotePath, fileName: fileName) {
                return cached
            }
            throw TutorAPIError.noServer
        }
        var comp = URLComponents(url: origin.appendingPathComponent("api/tutor/file"), resolvingAgainstBaseURL: false)
        comp?.queryItems = [
            URLQueryItem(name: "path", value: remotePath),
            URLQueryItem(name: "download", value: "true")
        ]
        guard let url = comp?.url else { throw TutorAPIError.unreachable }
        do {
            let data = try await requestRaw(url: url, method: "GET", body: nil, allowRetry: true)
            return try offlineCache.saveFileData(data, remotePath: remotePath, fileName: fileName)
        } catch {
            if let cached = offlineCache.existingCachedFile(remotePath: remotePath, fileName: fileName) {
                return cached
            }
            throw error
        }
    }

    // MARK: - Internal Request Plumbing

    private func requestData(path: String, method: String, body: Data? = nil) async throws -> Data {
        guard let origin = activeOrigin else { throw TutorAPIError.noServer }
        guard let url = URL(string: path, relativeTo: origin)?.absoluteURL else { throw TutorAPIError.unreachable }
        return try await requestRaw(url: url, method: method, body: body, allowRetry: true)
    }

    private func requestRaw(url: URL, method: String, body: Data?, contentType: String = "application/json", allowRetry: Bool) async throws -> Data {
        guard let origin = activeOrigin else { throw TutorAPIError.noServer }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("VesselApp/1.0", forHTTPHeaderField: "User-Agent")
        if method != "GET" && method != "HEAD" {
            req.setValue(Self.originString(for: origin), forHTTPHeaderField: "Origin")
            if body != nil {
                req.setValue(contentType, forHTTPHeaderField: "Content-Type")
                req.httpBody = body
            }
        }
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw TutorAPIError.unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw TutorAPIError.unreachable }
        if http.statusCode == 401 {
            let saved = savedPasscode()
            if allowRetry && !saved.isEmpty {
                try await performLogin(origin: origin, passcode: saved)
                return try await requestRaw(url: url, method: method, body: body, contentType: contentType, allowRetry: false)
            }
            throw TutorAPIError.authRequired
        }
        guard (200..<300).contains(http.statusCode) else {
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let msg = obj["error"] as? String, !msg.isEmpty {
                throw TutorAPIError.serverError(msg)
            }
            throw TutorAPIError.serverError("电脑家教服务返回异常（HTTP \(http.statusCode)）。")
        }
        return data
    }

    private func performLogin(origin: URL, passcode: String) async throws {
        guard let url = URL(string: "/api/remote/login", relativeTo: origin)?.absoluteURL else {
            throw TutorAPIError.unreachable
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("VesselApp/1.0", forHTTPHeaderField: "User-Agent")
        req.setValue(Self.originString(for: origin), forHTTPHeaderField: "Origin")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["passcode": passcode])
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw TutorAPIError.unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw TutorAPIError.unreachable }
        if http.statusCode == 401 { throw TutorAPIError.badPasscode }
        guard (200..<300).contains(http.statusCode) else {
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let msg = obj["error"] as? String, !msg.isEmpty {
                throw TutorAPIError.serverError(msg)
            }
            throw TutorAPIError.serverError("远程验证失败（HTTP \(http.statusCode)）。")
        }
    }
}
