import Factory
import Foundation

extension Container {
    var lessonsRepository: Factory<any LessonsRepository> {
        self { () -> any LessonsRepository in
            if self.appConfig().useMockAPI {
                return MockLessonsRepository()
            }
            return LessonsRepositoryImpl(client: self.apiClient(), apiBaseURL: self.appConfig().baseURL)
        }.singleton
    }

    var lessonProgressStore: Factory<LessonProgressStore> {
        self { LessonProgressStore() }.singleton
    }
}
