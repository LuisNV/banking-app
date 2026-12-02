import Foundation

/// Bản sao tiến độ chép trên máy: điểm từng câu (server không lưu điểm) và câu đã xong
/// (gộp với server qua `GET/PUT v1/lessons/{id}/progress`). Dùng cho thẻ trong danh sách và
/// "Đang chép dở" mà không phải gọi API cho từng bài.
/// Khóa theo `id` + `revision`: bài được sửa (revision mới) thì tiến độ cũ không áp dụng.
final class LessonProgressStore: @unchecked Sendable {
    struct Progress: Codable, Equatable {
        /// sentenceId → điểm 0…100 (chỉ câu chép trên máy này).
        var scores: [String: Int] = [:]
        /// Câu đã xong theo server (có thể chép ở máy khác, không có điểm).
        var syncedCompleted: Set<String> = []
        /// Câu đã chấm trên máy nhưng chưa gửi được lên server.
        var pendingUpload: Set<String> = []
        var updatedAt = Date()

        init() {}

        var completed: Set<String> { syncedCompleted.union(scores.keys) }

        var averageScore: Int? {
            scores.isEmpty ? nil : scores.values.reduce(0, +) / scores.count
        }

        enum CodingKeys: String, CodingKey { case scores, syncedCompleted, pendingUpload, updatedAt }

        // Đọc được cả dữ liệu cũ (chỉ có `scores`).
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            scores = try container.decodeIfPresent([String: Int].self, forKey: .scores) ?? [:]
            syncedCompleted = try container.decodeIfPresent(Set<String>.self, forKey: .syncedCompleted) ?? []
            pendingUpload = try container.decodeIfPresent(Set<String>.self, forKey: .pendingUpload)
                ?? Set(scores.keys) // dữ liệu từ trước khi có API: cần đưa lên server
            updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        }
    }

    private let defaults: UserDefaults
    private let key = "lessons.progress.v1"
    private let queue = DispatchQueue(label: "LessonProgressStore")

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func progress(lessonID: String, revision: Int) -> Progress {
        queue.sync { all()[Self.key(lessonID, revision)] ?? Progress() }
    }

    /// Lưu điểm câu vừa chấm; đánh dấu chờ gửi server.
    func save(score: Int, sentenceID: String, lessonID: String, revision: Int) {
        update(lessonID, revision) { item in
            item.scores[sentenceID] = min(max(score, 0), 100)
            item.pendingUpload.insert(sentenceID)
        }
    }

    /// Ghi nhận trạng thái server trả về: các câu đó đã đồng bộ, không còn chờ gửi.
    func applyServer(_ server: LessonServerProgress) {
        update(server.lessonID, server.revision) { item in
            item.syncedCompleted = server.completedSentenceIDs
            item.pendingUpload.subtract(server.completedSentenceIDs)
        }
    }

    private func update(_ lessonID: String, _ revision: Int, _ change: (inout Progress) -> Void) {
        queue.sync {
            var map = all()
            var item = map[Self.key(lessonID, revision)] ?? Progress()
            change(&item)
            item.updatedAt = Date()
            map[Self.key(lessonID, revision)] = item
            if let data = try? JSONEncoder().encode(map) { defaults.set(data, forKey: key) }
        }
    }

    /// Bài đang chép dở gần nhất: (lessonID, số câu đã chép).
    func lastInProgress() -> (lessonID: String, revision: Int, done: Int)? {
        queue.sync {
            all().max { $0.value.updatedAt < $1.value.updatedAt }.flatMap { key, value in
                let parts = key.split(separator: "#")
                guard parts.count == 2, let revision = Int(parts[1]) else { return nil }
                return (String(parts[0]), revision, value.completed.count)
            }
        }
    }

    private func all() -> [String: Progress] {
        guard let data = defaults.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([String: Progress].self, from: data)) ?? [:]
    }

    private static func key(_ id: String, _ revision: Int) -> String { "\(id)#\(revision)" }
}
