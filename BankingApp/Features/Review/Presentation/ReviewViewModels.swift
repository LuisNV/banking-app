import Factory
import Foundation
import Observation

enum ReviewMistakesTab: Hashable {
    case words, sentences
}

enum ReviewRoute: Hashable {
    case mistakes(ReviewMistakesTab)
}

// MARK: - Tab Ôn tập

@Observable
@MainActor
final class ReviewViewModel {
    private(set) var summary: ReviewSummary?
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    private let repository: any ReviewRepository

    init(repository: any ReviewRepository = Container.shared.reviewRepository()) {
        self.repository = repository
    }

    /// Tải lại mỗi lần mở tab / quay về sau khi ôn. Lỗi thì giữ số đang hiện.
    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            summary = try await repository.summary()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Cấp mở thẻ ghi nhớ / kiểm tra: cấp có nhiều từ đến hạn nhất, mặc định HSK 1.
    var level: Int { summary?.dueLevel ?? 1 }

    var isDoneToday: Bool { (summary?.totalDue ?? 1) == 0 }
}

// MARK: - Sổ lỗi

@Observable
@MainActor
final class ReviewMistakesViewModel {
    var tab: ReviewMistakesTab
    private(set) var words: [WordMistake] = []
    private(set) var sentences: [SentenceMistake] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    /// Câu đang tải bài để mở nghe chép.
    private(set) var openingSentenceID: String?

    private let repository: any ReviewRepository
    private let lessons: any LessonsRepository

    init(
        tab: ReviewMistakesTab,
        repository: any ReviewRepository = Container.shared.reviewRepository(),
        lessons: any LessonsRepository = Container.shared.lessonsRepository()
    ) {
        self.tab = tab
        self.repository = repository
        self.lessons = lessons
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            async let wordList = repository.wordMistakes()
            async let sentenceList = repository.sentenceMistakes()
            (words, sentences) = try await (wordList, sentenceList)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Tải bài để nghe chép lại câu sai; trả về route (bài đã sửa/xoá thì báo lỗi).
    func dictationRoute(for mistake: SentenceMistake) async -> LessonRoute? {
        guard openingSentenceID == nil else { return nil }
        openingSentenceID = mistake.id
        defer { openingSentenceID = nil }
        do {
            let detail = try await lessons.lesson(id: mistake.lessonID)
            let index = detail.sentences.firstIndex { $0.id == mistake.sentenceID } ?? max(mistake.sentenceIndex - 1, 0)
            return .dictation(detail, startIndex: index)
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    var ctaTitle: String {
        switch tab {
        case .words: return words.isEmpty ? "Không còn từ sai" : "Ôn \(words.count) từ này"
        case .sentences: return sentences.isEmpty ? "Không còn câu sai" : "Nghe chép lại \(sentences.count) câu"
        }
    }

    var hint: String {
        switch tab {
        case .words: return "Từ trả lời sai trong thẻ ghi nhớ và bài kiểm tra. Đúng 3 lần liên tiếp sẽ tự rời sổ."
        case .sentences: return "Câu chép dưới 80% hoặc phải xem đáp án. Chữ đỏ là chữ bạn chép sai."
        }
    }
}
