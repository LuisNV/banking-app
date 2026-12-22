import Factory
import Foundation

extension Container {
    var reviewRepository: Factory<any ReviewRepository> {
        self { () -> any ReviewRepository in
            if self.appConfig().useMockAPI {
                return MockReviewRepository()
            }
            return ReviewRepositoryImpl(client: self.apiClient(), apiBaseURL: self.appConfig().baseURL)
        }.singleton
    }
}
