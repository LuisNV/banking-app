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

    /// Thông tin bài vừa mở (để Trang chủ hiện "Học tiếp" mà không cần gọi API).
    struct OpenedLesson: Codable, Equatable {
        let id: String
        let revision: Int
        let title: String
        let coverText: String
        let topic: String
        let hskLevel: Int
        let coverGradient: Int
        let duration: String
        let listenCount: String
        let sentenceCount: Int
        var openedAt: Date

        init(_ summary: LessonSummary, openedAt: Date) {
            id = summary.id
            revision = summary.revision
            title = summary.title
            coverText = summary.coverText
            topic = summary.topic
            hskLevel = summary.hskLevel
            coverGradient = summary.coverGradient
            duration = summary.duration
            listenCount = summary.listenCount
            sentenceCount = summary.sentenceCount
            self.openedAt = openedAt
        }

        var summary: LessonSummary {
            LessonSummary(
                id: id, revision: revision, title: title, coverText: coverText, topic: topic,
                hskLevel: hskLevel, coverGradient: coverGradient, duration: duration,
                listenCount: listenCount, sentenceCount: sentenceCount
            )
        }
    }

    private let defaults: UserDefaults
    private let key = "lessons.progress.v1"
    private let openedKey = "lessons.opened.v1"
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

    /// Ghi nhận người học vừa mở bài (màn chi tiết hoặc nghe chép).
    func markOpened(_ summary: LessonSummary, at date: Date = Date()) {
        queue.sync {
            var map = opened()
            map[summary.id] = OpenedLesson(summary, openedAt: date)
            // Giữ 20 bài mở gần nhất.
            if map.count > 20 {
                for key in map.sorted(by: { $0.value.openedAt > $1.value.openedAt }).dropFirst(20).map(\.key) {
                    map[key] = nil
                }
            }
            if let data = try? JSONEncoder().encode(map) { defaults.set(data, forKey: openedKey) }
        }
    }

    /// Bài đang nghe dở: bài mở hoặc chép gần nhất mà chưa chép hết câu.
    func currentLesson() -> (lesson: LessonSummary, done: Int)? {
        let lessons = queue.sync { opened() }
        let progress = queue.sync { all() }
        return lessons.values
            .map { item -> (LessonSummary, Int, Date) in
                let saved = progress[Self.key(item.id, item.revision)]
                let lastActivity = max(item.openedAt, saved?.updatedAt ?? .distantPast)
                return (item.summary, saved?.completed.count ?? 0, lastActivity)
            }
            .filter { $0.0.sentenceCount > 0 && $0.1 < $0.0.sentenceCount }
            .max { $0.2 < $1.2 }
            .map { ($0.0, $0.1) }
    }

    private func opened() -> [String: OpenedLesson] {
        guard let data = defaults.data(forKey: openedKey) else { return [:] }
        return (try? JSONDecoder().decode([String: OpenedLesson].self, from: data)) ?? [:]
    }

    private func all() -> [String: Progress] {
        guard let data = defaults.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([String: Progress].self, from: data)) ?? [:]
    }

    private static func key(_ id: String, _ revision: Int) -> String { "\(id)#\(revision)" }
}
