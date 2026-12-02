import Foundation

/// Thẻ bài nghe trong danh sách (`GET v1/lessons`).
struct LessonSummary: Identifiable, Hashable, Sendable {
    let id: String
    let revision: Int
    let title: String
    /// Chữ Hán lớn trên ảnh bìa (vd. "问价格").
    let coverText: String
    let topic: String
    let hskLevel: Int
    /// Chỉ số bảng màu nền ảnh bìa.
    let coverGradient: Int
    /// "01:15".
    let duration: String
    /// Server trả dạng chữ (vd. "12.1k").
    let listenCount: String
    let sentenceCount: Int
}

/// Nguồn phát của bài.
enum LessonMedia: Hashable, Sendable {
    /// Video YouTube; mốc câu tính từ `clipStart`.
    case youtube(videoID: String, clipStart: Double, clipEnd: Double?)
    /// Tệp video trên server (cần Bearer token, hỗ trợ tua); mốc câu dùng trực tiếp.
    case file(URL)
}

struct LessonSentence: Identifiable, Hashable, Sendable {
    let id: String
    /// Giây, tính từ đầu đoạn (YouTube: từ `clipStart`).
    let start: Double
    let end: Double
    /// Đáp án chép (chữ Hán, có dấu câu).
    let text: String
    let pinyin: String?
    let vi: String?
}

struct LessonDetail: Identifiable, Hashable, Sendable {
    let summary: LessonSummary
    let media: LessonMedia?
    let sentences: [LessonSentence]

    var id: String { summary.id }
}

struct LessonPage: Equatable, Sendable {
    let items: [LessonSummary]
    let page: Int
    let totalItems: Int
    let totalPages: Int

    var hasMore: Bool { page + 1 < totalPages }
}

protocol LessonsRepository: Sendable {
    /// Chỉ bài đã xuất bản. `hskLevel = nil`: mọi cấp.
    func lessons(hskLevel: Int?, topic: String?, page: Int, size: Int) async throws -> LessonPage
    /// 404 nếu bài nháp, đã xóa hoặc không tồn tại.
    func lesson(id: String) async throws -> LessonDetail
}
