import Foundation

/// Tổng quan tab Ôn tập (`GET v1/review/summary`).
struct ReviewSummary: Equatable, Sendable {
    /// Từ đến hạn ôn trước hết hôm nay (kể cả quá hạn).
    let dueWords: Int
    /// Cấp có nhiều từ đến hạn nhất (mở thẻ ghi nhớ cấp này); `nil` nếu không có.
    let dueLevel: Int?
    /// Câu nghe chép dưới 80% còn trong Sổ lỗi.
    let weakSentences: Int
    /// Số từ trong Sổ lỗi.
    let wordMistakes: Int
    let estimatedMinutes: Int
    /// Số từ đã ôn hôm nay.
    let reviewedToday: Int
    let streakDays: Int
    /// Thứ Hai → Chủ nhật tuần này.
    let week: [ReviewWeekDay]
    /// Số từ đến hạn 7 ngày tới (từ ngày mai).
    let forecast: [ReviewDayCount]
    /// Vài từ sai nhiều nhất.
    let frequentMistakes: [WordMistake]

    var totalDue: Int { dueWords + weakSentences }
    var mistakeCount: Int { wordMistakes + weakSentences }
    /// Lượt ôn gần nhất sắp tới (ngày đầu tiên có từ đến hạn).
    var nextDue: ReviewDayCount? { forecast.first { $0.count > 0 } }
}

struct ReviewWeekDay: Equatable, Sendable, Identifiable {
    let date: Date
    let studied: Bool
    let isToday: Bool
    var id: Date { date }
}

struct ReviewDayCount: Equatable, Sendable, Identifiable {
    let date: Date
    let count: Int
    var id: Date { date }
}

/// Một từ trong Sổ lỗi.
struct WordMistake: Equatable, Sendable, Identifiable {
    let level: Int
    let entryNumber: Int
    let hanzi: String
    let pinyin: String
    let meaning: String
    let audioURL: URL?
    let wrongCount: Int
    /// Đáp án người học đã chọn nhầm gần nhất.
    let confusedWith: String?
    let lastWrongAt: Date?

    var id: String { "hsk\(level)-\(entryNumber)" }

    /// Dùng cho thẻ ghi nhớ / phát âm.
    var word: VocabWord {
        VocabWord(
            id: id, level: level, entryNumber: entryNumber, hanzi: hanzi, pinyin: pinyin,
            meaning: meaning, audioURL: audioURL, hasDetail: false
        )
    }
}

/// Một câu nghe chép điểm thấp trong Sổ lỗi.
struct SentenceMistake: Equatable, Sendable, Identifiable {
    let lessonID: String
    let lessonTitle: String
    let coverGradient: Int
    let hskLevel: Int
    let sentenceID: String
    /// Bắt đầu từ 1.
    let sentenceIndex: Int
    let text: String
    let pinyin: String?
    let vi: String?
    let score: Int
    /// Vị trí ký tự (tính cả dấu câu) bị chép sai hoặc phải xem.
    let wrongIndexes: Set<Int>
    let updatedAt: Date?

    var id: String { lessonID + "#" + sentenceID }
}

protocol ReviewRepository: Sendable {
    func summary() async throws -> ReviewSummary
    func wordMistakes() async throws -> [WordMistake]
    func sentenceMistakes() async throws -> [SentenceMistake]
}
