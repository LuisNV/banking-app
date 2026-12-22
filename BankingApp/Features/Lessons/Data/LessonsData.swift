import Alamofire
import Foundation

enum LessonsEndpoint: Endpoint {
    case list(hskLevel: Int?, topic: String?, page: Int, size: Int)
    case detail(id: String)
    case progress(id: String)
    case saveProgress(id: String, body: LessonProgressPutDTO)
    case recordListen(id: String, body: LessonListenPostDTO)
    case sentenceResult(id: String, sentenceID: String, body: SentenceResultPutDTO)

    var path: String {
        switch self {
        case .list: return "v1/lessons"
        case .detail(let id): return "v1/lessons/\(id)"
        case .progress(let id), .saveProgress(let id, _): return "v1/lessons/\(id)/progress"
        case .recordListen(let id, _): return "v1/lessons/\(id)/listens"
        case .sentenceResult(let id, let sentenceID, _):
            let encoded = sentenceID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? sentenceID
            return "v1/lessons/\(id)/sentences/\(encoded)/result"
        }
    }

    var method: HTTPMethod {
        switch self {
        case .saveProgress, .sentenceResult: return .put
        case .recordListen: return .post
        case .list, .detail, .progress: return .get
        }
    }

    var body: (any Encodable)? {
        switch self {
        case .saveProgress(_, let body): return body
        case .recordListen(_, let body): return body
        case .sentenceResult(_, _, let body): return body
        case .list, .detail, .progress: return nil
        }
    }

    var queryItems: [String: String]? {
        switch self {
        case .list(let level, let topic, let page, let size):
            var items = ["page": String(page), "size": String(size)]
            if let level { items["hskLevel"] = String(level) }
            if let topic, !topic.isEmpty { items["topic"] = topic }
            return items
        case .detail, .progress, .saveProgress, .recordListen, .sentenceResult:
            return nil
        }
    }
}

/// Body `PUT v1/lessons/{id}/progress` (khóa snake_case như server).
struct LessonProgressPutDTO: Encodable, Equatable {
    let revision: Int
    let positionSeconds: Double
    let completedSentenceIds: [String]

    enum CodingKeys: String, CodingKey {
        case revision
        case positionSeconds = "position_seconds"
        case completedSentenceIds = "completed_sentence_ids"
    }
}

/// Body `PUT v1/lessons/{id}/sentences/{sentenceId}/result`.
struct SentenceResultPutDTO: Encodable, Equatable {
    let score: Int
    let wrongIndexes: [Int]

    enum CodingKeys: String, CodingKey {
        case score
        case wrongIndexes = "wrong_indexes"
    }
}

struct SentenceResultDTO: Decodable, Equatable {
    let inMistakes: Bool
}

/// Body `POST v1/lessons/{id}/listens`.
struct LessonListenPostDTO: Encodable, Equatable {
    let playbackId: String

    enum CodingKeys: String, CodingKey {
        case playbackId = "playback_id"
    }
}

/// `data` của `POST v1/lessons/{id}/listens`: `listen_count` dạng chuỗi (chấp nhận cả số).
struct LessonListenResultDTO: Decodable, Equatable {
    let listenCount: String

    enum CodingKeys: String, CodingKey {
        case listenCount
    }

    init(listenCount: String) { self.listenCount = listenCount }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let text = try? container.decode(String.self, forKey: .listenCount) {
            listenCount = text
        } else {
            listenCount = String(try container.decode(Int.self, forKey: .listenCount))
        }
    }
}

struct LessonProgressDTO: Decodable, Equatable {
    let lessonId: String
    let revision: Int
    let positionSeconds: Double?
    let completedSentenceIds: [String]?
    let sentenceCount: Int?
    let completed: Bool?

    func toDomain() -> LessonServerProgress {
        LessonServerProgress(
            lessonID: lessonId,
            revision: revision,
            positionSeconds: positionSeconds ?? 0,
            completedSentenceIDs: Set(completedSentenceIds ?? []),
            sentenceCount: sentenceCount ?? 0,
            completed: completed ?? false
        )
    }
}

/// Khóa JSON dạng snake_case (`cover_text`) được APIClient đổi sẵn sang camelCase.
struct LessonSummaryDTO: Decodable, Equatable {
    let id: String
    let revision: Int?
    let title: String
    let coverText: String?
    let topic: String?
    let hskLevel: Int?
    let coverGradient: Int?
    let duration: String?
    let listenCount: String?
    let status: String?
    let videoSource: String?
    let sentenceCount: Int?

    func toDomain() -> LessonSummary {
        LessonSummary(
            id: id,
            revision: revision ?? 0,
            title: title,
            coverText: coverText ?? "",
            topic: topic ?? "Khác",
            hskLevel: hskLevel ?? 1,
            coverGradient: coverGradient ?? 0,
            duration: duration ?? "",
            listenCount: listenCount ?? "0",
            sentenceCount: sentenceCount ?? 0
        )
    }
}

struct LessonPageDTO: Decodable, Equatable {
    let items: [LessonSummaryDTO]
    let page: Int
    let size: Int?
    let totalItems: Int
    let totalPages: Int

    func toDomain() -> LessonPage {
        LessonPage(items: items.map { $0.toDomain() }, page: page, totalItems: totalItems, totalPages: totalPages)
    }
}

struct LessonDetailDTO: Decodable, Equatable {
    struct YouTube: Decodable, Equatable {
        let url: String?
        let videoId: String?
        let clipStart: Double?
        let clipEnd: Double?
    }

    struct Sentence: Decodable, Equatable {
        let id: String
        let start: Double
        let end: Double
        let text: String
        let pinyin: String?
        let vi: String?
    }

    let id: String
    let revision: Int?
    let title: String
    let coverText: String?
    let topic: String?
    let hskLevel: Int?
    let coverGradient: Int?
    let duration: String?
    let listenCount: String?
    let videoSource: String?
    let videoUrl: String?
    let youtube: YouTube?
    let sentences: [Sentence]?

    func toDomain(apiOrigin: URL) -> LessonDetail {
        let sentences = (sentences ?? []).filter { $0.end > $0.start && !$0.text.isEmpty }.map {
            LessonSentence(id: $0.id, start: $0.start, end: $0.end, text: $0.text, pinyin: $0.pinyin, vi: $0.vi)
        }
        return LessonDetail(
            summary: LessonSummaryDTO(
                id: id, revision: revision, title: title, coverText: coverText, topic: topic, hskLevel: hskLevel,
                coverGradient: coverGradient, duration: duration, listenCount: listenCount, status: nil,
                videoSource: videoSource, sentenceCount: sentences.count
            ).toDomain(),
            media: media(apiOrigin: apiOrigin),
            sentences: sentences
        )
    }

    private func media(apiOrigin: URL) -> LessonMedia? {
        if videoSource == "youtube" || (videoSource == nil && youtube != nil) {
            guard let videoID = youtube?.videoId ?? youtube?.url.flatMap(Self.youtubeID(from:)), !videoID.isEmpty else { return nil }
            return .youtube(videoID: videoID, clipStart: youtube?.clipStart ?? 0, clipEnd: youtube?.clipEnd)
        }
        guard let videoUrl, !videoUrl.isEmpty else { return nil }
        return HSKVocabularyMapping.audioURL(videoUrl, base: apiOrigin).map(LessonMedia.file)
    }

    /// Lấy mã video từ link `watch?v=…` hoặc `youtu.be/…`.
    static func youtubeID(from link: String) -> String? {
        guard let components = URLComponents(string: link) else { return nil }
        if let id = components.queryItems?.first(where: { $0.name == "v" })?.value { return id }
        if components.host?.contains("youtu.be") == true {
            return components.path.split(separator: "/").first.map(String.init)
        }
        return nil
    }
}

final class LessonsRepositoryImpl: LessonsRepository, @unchecked Sendable {
    private let client: APIClient
    private let apiOrigin: URL

    init(client: APIClient, apiBaseURL: URL) {
        self.client = client
        self.apiOrigin = HSKVocabularyMapping.serverOrigin(of: apiBaseURL)
    }

    func lessons(hskLevel: Int?, topic: String?, page: Int, size: Int) async throws -> LessonPage {
        try await client.request(
            LessonsEndpoint.list(hskLevel: hskLevel, topic: topic, page: page, size: min(max(size, 1), 100)),
            as: LessonPageDTO.self
        ).toDomain()
    }

    func lesson(id: String) async throws -> LessonDetail {
        try await client.request(LessonsEndpoint.detail(id: id), as: LessonDetailDTO.self).toDomain(apiOrigin: apiOrigin)
    }

    func progress(lessonID: String) async throws -> LessonServerProgress {
        try await client.request(LessonsEndpoint.progress(id: lessonID), as: LessonProgressDTO.self).toDomain()
    }

    func saveProgress(lessonID: String, revision: Int, positionSeconds: Double, completedSentenceIDs: [String]) async throws -> LessonServerProgress {
        let body = LessonProgressPutDTO(
            revision: revision,
            positionSeconds: max(positionSeconds, 0),
            completedSentenceIds: completedSentenceIDs
        )
        do {
            return try await client.request(LessonsEndpoint.saveProgress(id: lessonID, body: body), as: LessonProgressDTO.self).toDomain()
        } catch let error as NetworkError where Self.isConflict(error) {
            throw LessonsError.revisionOutdated
        }
    }

    func recordListen(lessonID: String, playbackID: UUID) async throws -> String {
        let body = LessonListenPostDTO(playbackId: playbackID.uuidString.lowercased())
        return try await client.request(LessonsEndpoint.recordListen(id: lessonID, body: body), as: LessonListenResultDTO.self).listenCount
    }

    func saveSentenceResult(lessonID: String, sentenceID: String, score: Int, wrongIndexes: [Int]) async throws -> Bool {
        let body = SentenceResultPutDTO(score: min(max(score, 0), 100), wrongIndexes: wrongIndexes)
        return try await client.request(
            LessonsEndpoint.sentenceResult(id: lessonID, sentenceID: sentenceID, body: body),
            as: SentenceResultDTO.self
        ).inMistakes
    }

    static func isConflict(_ error: NetworkError) -> Bool {
        switch error {
        case .api(_, let httpStatus, _, _): return httpStatus == 409
        case .server(let statusCode): return statusCode == 409
        default: return false
        }
    }
}

/// Dữ liệu mẫu (USE_MOCK_API = YES). Video YouTube mẫu vẫn cần mạng để phát.
struct MockLessonsRepository: LessonsRepository {
    static let sample = LessonDetail(
        summary: LessonSummary(
            id: "mock-1", revision: 1, title: "Hỏi giá ở chợ", coverText: "问价格", topic: "Mua sắm",
            hskLevel: 1, coverGradient: 0, duration: "01:15", listenCount: "1.2k", sentenceCount: 4
        ),
        media: .youtube(videoID: "q8Tz3mLr0Vk", clipStart: 260, clipEnd: 335),
        sentences: [
            LessonSentence(id: "s1", start: 2, end: 6.5, text: "你好，这个多少钱？", pinyin: "nǐ hǎo, zhè ge duō shǎo qián?", vi: "Chào bạn, cái này bao nhiêu tiền?"),
            LessonSentence(id: "s2", start: 7, end: 9, text: "十五块。", pinyin: "shí wǔ kuài.", vi: "Mười lăm tệ."),
            LessonSentence(id: "s3", start: 9.5, end: 13, text: "太贵了，便宜一点儿吧。", pinyin: "tài guì le, pián yi yì diǎnr ba.", vi: "Đắt quá, rẻ chút đi."),
            LessonSentence(id: "s4", start: 13.5, end: 17, text: "可以用手机付钱吗？", pinyin: "kě yǐ yòng shǒu jī fù qián ma?", vi: "Trả bằng điện thoại được không?"),
        ]
    )

    func lessons(hskLevel: Int?, topic: String?, page: Int, size: Int) async throws -> LessonPage {
        try await Task.sleep(for: .milliseconds(200))
        let all = [
            Self.sample.summary,
            LessonSummary(id: "mock-2", revision: 1, title: "Rùa và thỏ chạy thi", coverText: "龟兔赛跑", topic: "Truyện ngắn",
                          hskLevel: 2, coverGradient: 3, duration: "02:45", listenCount: "8.4k", sentenceCount: 18),
        ]
        let items = all.filter { (hskLevel == nil || $0.hskLevel == hskLevel) && (topic == nil || $0.topic == topic) }
        return LessonPage(items: items, page: 0, totalItems: items.count, totalPages: items.isEmpty ? 0 : 1)
    }

    func lesson(id: String) async throws -> LessonDetail {
        try await Task.sleep(for: .milliseconds(200))
        return Self.sample
    }

    func progress(lessonID: String) async throws -> LessonServerProgress {
        try await Task.sleep(for: .milliseconds(100))
        return await MockProgressServer.shared.progress(lessonID: lessonID)
    }

    func saveProgress(lessonID: String, revision: Int, positionSeconds: Double, completedSentenceIDs: [String]) async throws -> LessonServerProgress {
        try await Task.sleep(for: .milliseconds(100))
        guard revision == Self.sample.summary.revision else { throw LessonsError.revisionOutdated }
        return await MockProgressServer.shared.save(lessonID: lessonID, position: positionSeconds, ids: completedSentenceIDs)
    }

    func recordListen(lessonID: String, playbackID: UUID) async throws -> String {
        try await Task.sleep(for: .milliseconds(100))
        return await MockProgressServer.shared.recordListen(lessonID: lessonID, playbackID: playbackID)
    }

    func saveSentenceResult(lessonID: String, sentenceID: String, score: Int, wrongIndexes: [Int]) async throws -> Bool {
        let inMistakes = score < 80
        await MockReviewStore.shared.saveSentence(
            lessonID: lessonID, sentenceID: sentenceID, score: score, wrongIndexes: wrongIndexes, inMistakes: inMistakes
        )
        return inMistakes
    }
}

/// "Server" giả: gộp câu đã xong giống server thật.
private actor MockProgressServer {
    static let shared = MockProgressServer()
    private var store: [String: (Double, Set<String>)] = [:]
    private var listens: [String: Set<UUID>] = [:]

    /// Cùng `playbackID` gửi lại không đếm thêm.
    func recordListen(lessonID: String, playbackID: UUID) -> String {
        listens[lessonID, default: []].insert(playbackID)
        return String(1200 + (listens[lessonID]?.count ?? 0))
    }

    func progress(lessonID: String) -> LessonServerProgress {
        let (position, ids) = store[lessonID] ?? (0, [])
        let count = MockLessonsRepository.sample.sentences.count
        return LessonServerProgress(
            lessonID: lessonID, revision: MockLessonsRepository.sample.summary.revision, positionSeconds: position,
            completedSentenceIDs: ids, sentenceCount: count, completed: ids.count >= count
        )
    }

    func save(lessonID: String, position: Double, ids: [String]) -> LessonServerProgress {
        let current = store[lessonID]?.1 ?? []
        store[lessonID] = (position, current.union(ids))
        return progress(lessonID: lessonID)
    }
}
