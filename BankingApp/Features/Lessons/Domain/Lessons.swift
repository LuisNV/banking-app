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

/// Tiến độ của người học trên server (`GET/PUT v1/lessons/{id}/progress`), theo revision hiện tại.
struct LessonServerProgress: Equatable, Sendable {
    let lessonID: String
    let revision: Int
    /// Giây, tính từ đầu bài nghe (YouTube: từ `clipStart`).
    let positionSeconds: Double
    let completedSentenceIDs: Set<String>
    let sentenceCount: Int
    let completed: Bool
}

enum LessonsError: LocalizedError, Equatable {
    /// 409: bài đã được sửa (revision mới), cần tải lại.
    case revisionOutdated

    var errorDescription: String? {
        "Bài nghe vừa được cập nhật. Hãy mở lại bài để học bản mới."
    }
}

protocol LessonsRepository: Sendable {
    /// Chỉ bài đã xuất bản. `hskLevel = nil`: mọi cấp.
    func lessons(hskLevel: Int?, topic: String?, page: Int, size: Int) async throws -> LessonPage
    /// 404 nếu bài nháp, đã xóa hoặc không tồn tại.
    func lesson(id: String) async throws -> LessonDetail
    /// Chưa học thì vẫn trả tiến độ rỗng.
    func progress(lessonID: String) async throws -> LessonServerProgress
    /// Server gộp câu đã xong từ nhiều máy; `revision` cũ → `LessonsError.revisionOutdated`.
    func saveProgress(lessonID: String, revision: Int, positionSeconds: Double, completedSentenceIDs: [String]) async throws -> LessonServerProgress
    /// Ghi một lượt nghe (`POST v1/lessons/{id}/listens`), trả tổng lượt nghe mới (vd. "12.1k").
    /// Gửi lại cùng `playbackID` khi lỗi mạng: server không đếm trùng.
    func recordListen(lessonID: String, playbackID: UUID) async throws -> String
    /// Kết quả chép một câu (`PUT v1/lessons/{id}/sentences/{sentenceId}/result`): dưới 80 điểm thì câu
    /// vào Sổ lỗi ở tab Ôn tập, chép lại đạt thì rời sổ. Trả về câu còn trong sổ hay không.
    func saveSentenceResult(lessonID: String, sentenceID: String, score: Int, wrongIndexes: [Int]) async throws -> Bool
}
