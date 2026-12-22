import Alamofire
import Foundation

enum ReviewEndpoint: Endpoint {
    case summary
    case wordMistakes
    case sentenceMistakes

    var path: String {
        switch self {
        case .summary: return "v1/review/summary"
        case .wordMistakes: return "v1/review/mistakes/words"
        case .sentenceMistakes: return "v1/review/mistakes/sentences"
        }
    }

    var method: HTTPMethod { .get }
}

/// Ngày (`yyyy-MM-dd`, giờ Việt Nam) và thời điểm ISO 8601 (có/không phần lẻ giây) server trả dạng chữ.
enum ReviewDates {
    static func day(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: text)
    }

    static func instant(_ text: String?) -> Date? {
        guard let text else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }
}

struct ReviewSummaryDTO: Decodable, Equatable {
    struct Day: Decodable, Equatable {
        let date: String
        let studied: Bool?
        let today: Bool?
        let count: Int?
    }

    let dueWords: Int?
    let dueLevel: Int?
    let weakSentences: Int?
    let wordMistakes: Int?
    let estimatedMinutes: Int?
    let reviewedToday: Int?
    let streakDays: Int?
    let week: [Day]?
    let forecast: [Day]?
    let frequentMistakes: [WordMistakeDTO]?

    func toDomain(apiOrigin: URL) -> ReviewSummary {
        ReviewSummary(
            dueWords: max(dueWords ?? 0, 0),
            dueLevel: dueLevel,
            weakSentences: max(weakSentences ?? 0, 0),
            wordMistakes: max(wordMistakes ?? 0, 0),
            estimatedMinutes: max(estimatedMinutes ?? 0, 0),
            reviewedToday: max(reviewedToday ?? 0, 0),
            streakDays: max(streakDays ?? 0, 0),
            week: (week ?? []).compactMap { day in
                ReviewDates.day(day.date).map { ReviewWeekDay(date: $0, studied: day.studied ?? false, isToday: day.today ?? false) }
            },
            forecast: (forecast ?? []).compactMap { day in
                ReviewDates.day(day.date).map { ReviewDayCount(date: $0, count: max(day.count ?? 0, 0)) }
            },
            frequentMistakes: (frequentMistakes ?? []).map { $0.toDomain(apiOrigin: apiOrigin) }
        )
    }
}

struct WordMistakeDTO: Decodable, Equatable {
    let level: Int
    let entryNumber: Int
    let hanzi: String
    let pinyin: String?
    let meaning: String?
    let audioPath: String?
    let wrongCount: Int?
    let confusedWith: String?
    let lastWrongAt: String?

    func toDomain(apiOrigin: URL) -> WordMistake {
        WordMistake(
            level: level, entryNumber: entryNumber, hanzi: hanzi, pinyin: pinyin ?? "", meaning: meaning ?? "",
            audioURL: HSKVocabularyMapping.audioURL(audioPath, base: apiOrigin),
            wrongCount: max(wrongCount ?? 1, 1), confusedWith: confusedWith,
            lastWrongAt: ReviewDates.instant(lastWrongAt)
        )
    }
}

struct SentenceMistakeDTO: Decodable, Equatable {
    let lessonId: String
    let lessonTitle: String?
    let coverGradient: Int?
    let hskLevel: Int?
    let sentenceId: String
    let sentenceIndex: Int?
    let text: String
    let pinyin: String?
    let vi: String?
    let score: Int?
    let wrongIndexes: [Int]?
    let updatedAt: String?

    func toDomain() -> SentenceMistake {
        SentenceMistake(
            lessonID: lessonId, lessonTitle: lessonTitle ?? "", coverGradient: coverGradient ?? 0,
            hskLevel: hskLevel ?? 1, sentenceID: sentenceId, sentenceIndex: max(sentenceIndex ?? 1, 1),
            text: text, pinyin: pinyin, vi: vi, score: min(max(score ?? 0, 0), 100),
            wrongIndexes: Set(wrongIndexes ?? []), updatedAt: ReviewDates.instant(updatedAt)
        )
    }
}

final class ReviewRepositoryImpl: ReviewRepository, @unchecked Sendable {
    private let client: APIClient
    private let apiOrigin: URL

    init(client: APIClient, apiBaseURL: URL) {
        self.client = client
        self.apiOrigin = HSKVocabularyMapping.serverOrigin(of: apiBaseURL)
    }

    func summary() async throws -> ReviewSummary {
        try await client.request(ReviewEndpoint.summary, as: ReviewSummaryDTO.self).toDomain(apiOrigin: apiOrigin)
    }

    func wordMistakes() async throws -> [WordMistake] {
        try await client.request(ReviewEndpoint.wordMistakes, as: [WordMistakeDTO].self).map { $0.toDomain(apiOrigin: apiOrigin) }
    }

    func sentenceMistakes() async throws -> [SentenceMistake] {
        try await client.request(ReviewEndpoint.sentenceMistakes, as: [SentenceMistakeDTO].self).map { $0.toDomain() }
    }
}

// MARK: - Dữ liệu giả (USE_MOCK_API = YES)

/// Sổ lỗi trong bộ nhớ, dùng chung cho mock Từ vựng và Bài học để tab Ôn tập phản ánh việc vừa làm.
actor MockReviewStore {
    static let shared = MockReviewStore()

    private struct WordEntry {
        var word: VocabWord
        var wrongCount: Int
        var correctInRow: Int
        var confusedWith: String?
        var lastWrongAt: Date
    }

    private var words: [String: WordEntry] = [:]
    private var sentences: [String: SentenceMistake] = [:]

    init() {
        let now = Date()
        for (index, item) in [("再见", "zàijiàn", "tạm biệt", 4, "谢谢"), ("认识", "rènshi", "quen biết", 3, "知道")].enumerated() {
            let word = VocabWord(id: "mock-mistake-\(index)", level: 1, entryNumber: 900 + index,
                                 hanzi: item.0, pinyin: item.1, meaning: item.2, hasDetail: false)
            words[word.id] = WordEntry(word: word, wrongCount: item.3, correctInRow: 0, confusedWith: item.4,
                                       lastWrongAt: now.addingTimeInterval(Double(-index) * 86_400))
        }
        let sample = MockLessonsRepository.sample
        if let sentence = sample.sentences.first {
            sentences[sample.summary.id + "#" + sentence.id] = SentenceMistake(
                lessonID: sample.summary.id, lessonTitle: sample.summary.title, coverGradient: sample.summary.coverGradient,
                hskLevel: sample.summary.hskLevel, sentenceID: sentence.id, sentenceIndex: 1, text: sentence.text,
                pinyin: sentence.pinyin, vi: sentence.vi, score: 60, wrongIndexes: [3, 4], updatedAt: now
            )
        }
    }

    func recordWord(_ word: VocabWord, correct: Bool, answer: String?) {
        if correct {
            guard var entry = words[word.id] else { return }
            entry.correctInRow += 1
            words[word.id] = entry.correctInRow >= 3 ? nil : entry
        } else {
            var entry = words[word.id] ?? WordEntry(word: word, wrongCount: 0, correctInRow: 0, lastWrongAt: Date())
            entry.wrongCount += 1
            entry.correctInRow = 0
            entry.confusedWith = answer ?? entry.confusedWith
            entry.lastWrongAt = Date()
            words[word.id] = entry
        }
    }

    func saveSentence(lessonID: String, sentenceID: String, score: Int, wrongIndexes: [Int], inMistakes: Bool) {
        let key = lessonID + "#" + sentenceID
        guard inMistakes else {
            sentences[key] = nil
            return
        }
        let sample = MockLessonsRepository.sample
        let index = sample.sentences.firstIndex { $0.id == sentenceID } ?? 0
        let sentence = sample.sentences.indices.contains(index) ? sample.sentences[index] : nil
        sentences[key] = SentenceMistake(
            lessonID: lessonID, lessonTitle: sample.summary.title, coverGradient: sample.summary.coverGradient,
            hskLevel: sample.summary.hskLevel, sentenceID: sentenceID, sentenceIndex: index + 1,
            text: sentence?.text ?? "", pinyin: sentence?.pinyin, vi: sentence?.vi, score: score,
            wrongIndexes: Set(wrongIndexes), updatedAt: Date()
        )
    }

    func wordMistakes() -> [WordMistake] {
        words.values
            .sorted { ($0.wrongCount, $0.lastWrongAt) > ($1.wrongCount, $1.lastWrongAt) }
            .map {
                WordMistake(level: $0.word.level, entryNumber: $0.word.entryNumber, hanzi: $0.word.hanzi,
                            pinyin: $0.word.pinyin, meaning: $0.word.meaning, audioURL: $0.word.audioURL,
                            wrongCount: $0.wrongCount, confusedWith: $0.confusedWith, lastWrongAt: $0.lastWrongAt)
            }
    }

    func sentenceMistakes() -> [SentenceMistake] {
        sentences.values.sorted { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
    }
}

struct MockReviewRepository: ReviewRepository {
    func summary() async throws -> ReviewSummary {
        try await Task.sleep(for: .milliseconds(200))
        let words = await MockReviewStore.shared.wordMistakes()
        let sentences = await MockReviewStore.shared.sentenceMistakes()
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        let today = calendar.startOfDay(for: Date())
        let monday = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let week = (0..<7).map { offset -> ReviewWeekDay in
            let day = calendar.date(byAdding: .day, value: offset, to: monday) ?? today
            return ReviewWeekDay(date: day, studied: day < today, isToday: day == today)
        }
        let forecast = [12, 8, 15, 4, 9, 6, 11].enumerated().map { offset, count in
            ReviewDayCount(date: calendar.date(byAdding: .day, value: offset + 1, to: today) ?? today, count: count)
        }
        let dueWords = 18
        return ReviewSummary(
            dueWords: dueWords, dueLevel: 1, weakSentences: sentences.count, wordMistakes: words.count,
            estimatedMinutes: max(1, (dueWords * 15 + sentences.count * 40) / 60), reviewedToday: 0,
            streakDays: week.filter(\.studied).count, week: week, forecast: forecast,
            frequentMistakes: Array(words.prefix(3))
        )
    }

    func wordMistakes() async throws -> [WordMistake] {
        try await Task.sleep(for: .milliseconds(150))
        return await MockReviewStore.shared.wordMistakes()
    }

    func sentenceMistakes() async throws -> [SentenceMistake] {
        try await Task.sleep(for: .milliseconds(150))
        return await MockReviewStore.shared.sentenceMistakes()
    }
}
