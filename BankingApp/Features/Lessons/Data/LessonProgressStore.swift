import Foundation

/// Tiến độ chép của người học, lưu trên máy (server chưa có API tiến độ bài nghe).
/// Khóa theo `id` + `revision`: bài được sửa (revision mới) thì tiến độ cũ không áp dụng.
final class LessonProgressStore: @unchecked Sendable {
    struct Progress: Codable, Equatable {
        /// sentenceId → điểm 0…100.
        var scores: [String: Int] = [:]
        var updatedAt = Date()

        var averageScore: Int? {
            scores.isEmpty ? nil : scores.values.reduce(0, +) / scores.count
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

    func save(score: Int, sentenceID: String, lessonID: String, revision: Int) {
        queue.sync {
            var map = all()
            var item = map[Self.key(lessonID, revision)] ?? Progress()
            item.scores[sentenceID] = min(max(score, 0), 100)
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
                return (String(parts[0]), revision, value.scores.count)
            }
        }
    }

    private func all() -> [String: Progress] {
        guard let data = defaults.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([String: Progress].self, from: data)) ?? [:]
    }

    private static func key(_ id: String, _ revision: Int) -> String { "\(id)#\(revision)" }
}
