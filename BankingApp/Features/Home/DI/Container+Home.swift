import Factory
import Foundation

extension Container {
    // MARK: Data
    var homeRepository: Factory<any HomeRepository> {
        // Chưa có API Trang chủ: dùng dữ liệu mẫu.
        self { MockHomeRepository() }.singleton
    }

    var learningStatsRepository: Factory<any LearningStatsRepository> {
        self { () -> any LearningStatsRepository in
            if self.appConfig().useMockAPI {
                return MockLearningStatsRepository()
            }
            return LearningStatsRepositoryImpl(client: self.apiClient())
        }
    }

    // MARK: Domain
    var getHomeDashboardUseCase: Factory<any GetHomeDashboardUseCaseProtocol> {
        self { GetHomeDashboardUseCase(repository: self.homeRepository()) }
    }

    // MARK: Services
    var pronunciationService: Factory<any PronunciationServiceProtocol> {
        self { PronunciationService() }.singleton
    }
}
