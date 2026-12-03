import Alamofire
import Foundation

enum LearningStatsEndpoint: Endpoint {
    case me

    var path: String { "v1/users/me/learning-stats" }
    var method: HTTPMethod { .get }
}

struct LearningStatsDTO: Decodable, Equatable {
    let streakDays: Int?
    let learnedWords: Int?
    let completedLessons: Int?

    func toDomain() -> LearningStats {
        LearningStats(
            streakDays: max(streakDays ?? 0, 0),
            learnedWords: max(learnedWords ?? 0, 0),
            completedLessons: max(completedLessons ?? 0, 0)
        )
    }
}

final class LearningStatsRepositoryImpl: LearningStatsRepository, @unchecked Sendable {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func learningStats() async throws -> LearningStats {
        try await client.request(LearningStatsEndpoint.me, as: LearningStatsDTO.self).toDomain()
    }
}

/// Dữ liệu mẫu (USE_MOCK_API = YES).
struct MockLearningStatsRepository: LearningStatsRepository {
    func learningStats() async throws -> LearningStats {
        try await Task.sleep(for: .milliseconds(150))
        return LearningStats(streakDays: 7, learnedWords: 248, completedLessons: 12)
    }
}
