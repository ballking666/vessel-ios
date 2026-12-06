import CryptoKit
import Foundation

struct TutorOverviewCacheSnapshot: Codable {
    let savedAt: Date
    let students: [TutorStudentDTO]
    let radarItems: [TutorRadarItemDTO]
    let wechatDrafts: [TutorWechatDraftDTO]
}

final class TutorOfflineCache {
    static let shared = TutorOfflineCache()

    private let baseDir: URL
    private let filesDir: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(baseDirectory: URL? = nil) {
        let root: URL
        if let baseDirectory {
            root = baseDirectory
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            root = support.appendingPathComponent("VesselTutorCache", isDirectory: true)
        }
        self.baseDir = root
        self.filesDir = root.appendingPathComponent("Files", isDirectory: true)
        self.encoder = JSONEncoder()
        self.encoder.dateEncodingStrategy = .iso8601
        self.decoder = JSONDecoder()
        self.decoder.dateDecodingStrategy = .iso8601
        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: filesDir, withIntermediateDirectories: true)
    }

    private func safeKey(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-"))
        let cleaned = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let out = String(cleaned)
        return out.isEmpty ? "default" : out
    }

    private func writeJSON<T: Encodable>(_ value: T, name: String) {
        let url = baseDir.appendingPathComponent(name)
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func readJSON<T: Decodable>(_ type: T.Type, name: String) -> T? {
        let url = baseDir.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(type, from: data)
    }

    // MARK: - Overview, Lessons, Briefing, Chat

    func saveOverview(students: [TutorStudentDTO], radarItems: [TutorRadarItemDTO], wechatDrafts: [TutorWechatDraftDTO]) {
        writeJSON(
            TutorOverviewCacheSnapshot(savedAt: Date(), students: students, radarItems: radarItems, wechatDrafts: wechatDrafts),
            name: "overview.json"
        )
    }

    func loadOverview() -> TutorOverviewCacheSnapshot? {
        readJSON(TutorOverviewCacheSnapshot.self, name: "overview.json")
    }

    func saveLessons(_ lessons: [TutorLessonFolderDTO], studentId: String) {
        writeJSON(lessons, name: "lessons_\(safeKey(studentId)).json")
    }

    func loadLessons(studentId: String) -> [TutorLessonFolderDTO]? {
        readJSON([TutorLessonFolderDTO].self, name: "lessons_\(safeKey(studentId)).json")
    }

    func saveBriefing(_ briefing: TutorBriefingDTO, studentId: String) {
        writeJSON(briefing, name: "briefing_\(safeKey(studentId)).json")
    }

    func loadBriefing(studentId: String) -> TutorBriefingDTO? {
        readJSON(TutorBriefingDTO.self, name: "briefing_\(safeKey(studentId)).json")
    }

    func saveChat(_ history: TutorChatHistoryDTO, studentId: String) {
        writeJSON(history, name: "chat_\(safeKey(studentId)).json")
    }

    func loadChat(studentId: String) -> TutorChatHistoryDTO? {
        readJSON(TutorChatHistoryDTO.self, name: "chat_\(safeKey(studentId)).json")
    }

    // MARK: - Persistent Local File Cache (PDF & Audio Offline Playback)

    func localFileURL(remotePath: String, fileName: String) -> URL {
        let digest = SHA256.hash(data: Data(remotePath.utf8))
        let prefix = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        let folder = filesDir.appendingPathComponent(prefix, isDirectory: true)
        return folder.appendingPathComponent(fileName)
    }

    func existingCachedFile(remotePath: String, fileName: String) -> URL? {
        let url = localFileURL(remotePath: remotePath, fileName: fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func saveFileData(_ data: Data, remotePath: String, fileName: String) throws -> URL {
        let dest = localFileURL(remotePath: remotePath, fileName: fileName)
        try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: dest, options: .atomic)
        return dest
    }
}
