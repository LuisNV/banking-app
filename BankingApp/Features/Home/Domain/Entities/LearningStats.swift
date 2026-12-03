import Foundation

/// Thống kê cá nhân (`GET v1/users/me/learning-stats`).
struct LearningStats: Equatable, Sendable {
    /// Ngày học liên tiếp (giờ Việt Nam). Hôm nay chưa học vẫn giữ chuỗi nếu hôm qua có học.
    let streakDays: Int
    /// Từ HSK đang học hoặc đã thuộc, mỗi từ tính một lần.
    let learnedWords: Int
    /// Bài nghe đã chép đủ mọi câu, mỗi bài tính một lần.
    let completedLessons: Int
}

protocol LearningStatsRepository: Sendable {
    func learningStats() async throws -> LearningStats
}
