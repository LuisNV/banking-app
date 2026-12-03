import Foundation
import Observation

/// Lượt nghe mới nhất server trả sau khi ghi lượt nghe, dùng chung cho danh sách và chi tiết bài
/// (thẻ bài cập nhật ngay, không cần tải lại danh sách).
@Observable
@MainActor
final class LessonListenCounts {
    static let shared = LessonListenCounts()

    private var counts: [String: String] = [:]

    func count(for lesson: LessonSummary) -> String {
        counts[lesson.id] ?? lesson.listenCount
    }

    func update(_ count: String, lessonID: String) {
        counts[lessonID] = count
    }
}

/// Ghi một lượt nghe cho mỗi lần mở bài (màn chi tiết hoặc nghe chép) khi bắt đầu phát lần đầu.
///
/// Mỗi lượt có một `playbackID` cố định: lỗi mạng thì thử lại (kể cả lần phát sau) với đúng UUID đó
/// để server không đếm trùng.
@MainActor
final class LessonListenTracker {
    private let lessonID: String
    private let repository: any LessonsRepository
    private let counts: LessonListenCounts
    private let playbackID = UUID()
    private var isRecorded = false
    private var isSending = false

    init(
        lessonID: String,
        repository: any LessonsRepository,
        counts: LessonListenCounts = .shared
    ) {
        self.lessonID = lessonID
        self.repository = repository
        self.counts = counts
    }

    func playbackStarted() {
        guard !isRecorded, !isSending else { return }
        isSending = true
        Task { await send() }
    }

    private func send() async {
        defer { isSending = false }
        for attempt in 0..<3 {
            do {
                let count = try await repository.recordListen(lessonID: lessonID, playbackID: playbackID)
                isRecorded = true
                counts.update(count, lessonID: lessonID)
                return
            } catch {
                guard attempt < 2 else { return }
                try? await Task.sleep(for: .seconds(1 << attempt))
            }
        }
    }
}
