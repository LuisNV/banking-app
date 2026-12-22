import XCTest
@testable import BankingApp

final class DictationSentenceTests: XCTestCase {
    func test_tokenize_keepsAllCharacters_andPunctuationSeparately() {
        let sentence = DictationSentence("可以用手机付钱吗？")
        XCTAssertEqual(sentence.words.joined(), "可以用手机付钱吗", "Tách từ không làm mất hay thêm chữ")
        XCTAssertEqual(String(sentence.target), "可以用手机付钱吗")
        XCTAssertEqual(sentence.pieces.last, .punctuation("？"))
        XCTAssertTrue(sentence.words.allSatisfy { !$0.isEmpty })
    }

    func test_tokenize_punctuationInMiddle() {
        let sentence = DictationSentence("你好，这个多少钱？")
        XCTAssertEqual(sentence.words.joined(), "你好这个多少钱")
        XCTAssertTrue(sentence.pieces.contains(.punctuation("，")))
    }

    func test_evaluate_prefixMatching_andScore() {
        let sentence = DictationSentence("十五块。")
        var result = sentence.evaluate(typed: "十五", revealed: [])
        XCTAssertEqual(result.correctPrefix, 2)
        XCTAssertFalse(result.isComplete)

        result = sentence.evaluate(typed: "十五块", revealed: [])
        XCTAssertTrue(result.isComplete)
        XCTAssertEqual(result.score, 100)

        // Dấu câu và khoảng trắng người học gõ thêm không ảnh hưởng.
        XCTAssertEqual(sentence.evaluate(typed: " 十五 块。", revealed: []).score, 100)

        // Sai một chữ: chữ đó vẫn ẩn, chữ sau gõ đúng vị trí vẫn hiện.
        let wrong = sentence.evaluate(typed: "十午块", revealed: [])
        XCTAssertEqual(wrong.correctPrefix, 1)
        XCTAssertEqual(wrong.correctCount, 2)
        XCTAssertFalse(wrong.isComplete)
        let states = wrong.slots.flatMap { $0.characters.map(\.1) }
        XCTAssertEqual(states, [.typed, .hidden, .typed])
    }

    func test_wrongOffsets_pointToOriginalSentencePositions() {
        // "你好，" + "这个" → vị trí trong câu gốc tính cả dấu phẩy.
        let sentence = DictationSentence("你好，这个")
        XCTAssertEqual(sentence.targetOffsets, [0, 1, 3, 4])
        let result = sentence.evaluate(typed: "你x这", revealed: [])
        XCTAssertEqual(sentence.wrongOffsets(in: result), [1, 4])
        XCTAssertEqual(sentence.wrongOffsets(in: sentence.evaluate(typed: "你好这个", revealed: [])), [])
    }

    func test_sentenceResult_endpoint_snakeCaseBody() throws {
        let endpoint = LessonsEndpoint.sentenceResult(id: "abc", sentenceID: "s1",
                                                      body: SentenceResultPutDTO(score: 50, wrongIndexes: [0, 2]))
        XCTAssertEqual(endpoint.path, "v1/lessons/abc/sentences/s1/result")
        XCTAssertEqual(endpoint.method, .put)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(SentenceResultPutDTO(score: 50, wrongIndexes: [0, 2]))) as? [String: Any]
        XCTAssertEqual(json?["score"] as? Int, 50)
        XCTAssertEqual(json?["wrong_indexes"] as? [Int], [0, 2])
    }

    func test_evaluate_positional_firstWrongSecondRight() {
        let sentence = DictationSentence("你好")
        let result = sentence.evaluate(typed: "我好", revealed: [])
        let states = result.slots.flatMap { $0.characters.map(\.1) }
        XCTAssertEqual(states, [.hidden, .typed])
        XCTAssertEqual(result.score, 50)
        XCTAssertFalse(result.isComplete)
        XCTAssertTrue(sentence.evaluate(typed: "你好", revealed: []).isComplete)
    }

    func test_pinyin_alignedFromServer_perCharacter() {
        let sentence = DictationSentence("你好，这个多少钱？", pinyin: "nǐ hǎo, zhè ge duō shǎo qián?")
        XCTAssertEqual(sentence.characterPinyin, ["nǐ", "hǎo", "zhè", "ge", "duō", "shǎo", "qián"])
        let slots = sentence.evaluate(typed: "", revealed: []).slots
        XCTAssertEqual(slots.flatMap(\.pinyin), sentence.characterPinyin)
    }

    func test_pinyin_erhua_doesNotTakeOwnSyllable() {
        let sentence = DictationSentence("便宜一点儿吧。", pinyin: "pián yi yì diǎnr ba.")
        XCTAssertEqual(sentence.characterPinyin, ["pián", "yi", "yì", "diǎnr", nil, "ba"])
    }

    func test_pinyin_mismatch_fallsBackToTransform() {
        let sentence = DictationSentence("你好", pinyin: "nǐhǎo")
        XCTAssertEqual(sentence.characterPinyin.count, 2)
        XCTAssertTrue(sentence.characterPinyin.allSatisfy { $0 != nil })
    }

    func test_reveal_countsAsError() {
        let sentence = DictationSentence("十五块。")
        let all = Set(sentence.words.indices)
        let result = sentence.evaluate(typed: "", revealed: all)
        XCTAssertTrue(result.isComplete, "Xem hết từ thì câu coi như xong")
        XCTAssertEqual(result.score, 0)
        XCTAssertTrue(result.slots.allSatisfy(\.isRevealed))

        // Gõ đúng phần đầu, xem phần còn lại: chỉ phần gõ được tính điểm.
        let lastWord = sentence.words.count - 1
        let partial = sentence.evaluate(typed: String(sentence.words[0]), revealed: Set(1...max(lastWord, 1)).intersection(all))
        XCTAssertEqual(partial.score, sentence.words[0].count * 100 / sentence.target.count)
    }
}

final class LessonsDataTests: XCTestCase {
    private func decode<T: Decodable>(_ json: String, as type: T.Type) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try XCTUnwrap(decoder.decode(APIResponse<T>.self, from: Data(json.utf8)).data)
    }

    func test_decode_list() throws {
        let page = try decode("""
        {"code":0,"httpStatus":200,"message":"OK","traceId":"t","data":{"items":[
          {"id":"2d1b","revision":2,"title":"Hỏi giá ở chợ","cover_text":"问价格","topic":"Mua sắm","hsk_level":1,
           "cover_gradient":0,"duration":"01:15","listen_count":"0","status":"live","video_source":"youtube","sentence_count":1}],
          "page":0,"size":20,"totalItems":1,"totalPages":1}}
        """, as: LessonPageDTO.self).toDomain()

        let lesson = try XCTUnwrap(page.items.first)
        XCTAssertEqual(lesson.coverText, "问价格")
        XCTAssertEqual(lesson.hskLevel, 1)
        XCTAssertEqual(lesson.sentenceCount, 1)
        XCTAssertEqual(lesson.revision, 2)
        XCTAssertFalse(page.hasMore)
    }

    func test_decode_detail_youtube() throws {
        let detail = try decode("""
        {"code":0,"httpStatus":200,"message":"OK","traceId":"t","data":{
          "id":"2d1b","revision":2,"title":"Hỏi giá ở chợ","cover_text":"问价格","topic":"Mua sắm","hsk_level":1,"cover_gradient":0,
          "duration":"01:15","media_duration_seconds":null,"listen_count":"0","status":"live","video_source":"youtube","video_url":"",
          "youtube":{"url":"https://www.youtube.com/watch?v=q8Tz3mLr0Vk","video_id":"q8Tz3mLr0Vk","title":"Hội thoại tại chợ",
                     "video_duration":510,"clip_start":260,"clip_end":335},
          "dictation_level":"Dễ · gợi ý pinyin",
          "sentences":[{"id":"sentence-1","start":2,"end":6.5,"text":"你好，这个多少钱？","pinyin":"nǐ hǎo","vi":"Chào bạn"}]}}
        """, as: LessonDetailDTO.self).toDomain(apiOrigin: URL(string: "http://localhost:8081/")!)

        XCTAssertEqual(detail.media, .youtube(videoID: "q8Tz3mLr0Vk", clipStart: 260, clipEnd: 335))
        XCTAssertEqual(detail.sentences.first?.end, 6.5)
        XCTAssertEqual(detail.summary.sentenceCount, 1)
    }

    func test_decode_detail_file_resolvesAgainstServer() throws {
        let detail = try decode("""
        {"code":0,"httpStatus":200,"message":"OK","traceId":"t","data":{
          "id":"f1","revision":1,"title":"Tệp","video_source":"file","video_url":"/api/v1/media/lessons/f1.mp4","youtube":null,
          "sentences":[{"id":"a","start":0,"end":2,"text":"你好。"},{"id":"bad","start":3,"end":3,"text":"错"}]}}
        """, as: LessonDetailDTO.self).toDomain(apiOrigin: URL(string: "http://localhost:8081/")!)

        XCTAssertEqual(detail.media, .file(URL(string: "http://localhost:8081/api/v1/media/lessons/f1.mp4")!))
        XCTAssertEqual(detail.sentences.map(\.id), ["a"], "Bỏ câu có mốc không hợp lệ")
    }

    func test_youtubeID_fromLinks() {
        XCTAssertEqual(LessonDetailDTO.youtubeID(from: "https://www.youtube.com/watch?v=abc123&t=5"), "abc123")
        XCTAssertEqual(LessonDetailDTO.youtubeID(from: "https://youtu.be/xyz789"), "xyz789")
    }

    func test_endpoint_query() {
        let list = LessonsEndpoint.list(hskLevel: 1, topic: "Mua sắm", page: 0, size: 20)
        XCTAssertEqual(list.queryItems, ["hskLevel": "1", "topic": "Mua sắm", "page": "0", "size": "20"])
        XCTAssertEqual(LessonsEndpoint.list(hskLevel: nil, topic: nil, page: 1, size: 100).queryItems, ["page": "1", "size": "100"])
        XCTAssertEqual(LessonsEndpoint.detail(id: "abc").path, "v1/lessons/abc")
    }

    func test_listen_endpoint_body_andResult() throws {
        let id = UUID()
        let endpoint = LessonsEndpoint.recordListen(id: "abc", body: LessonListenPostDTO(playbackId: id.uuidString))
        XCTAssertEqual(endpoint.path, "v1/lessons/abc/listens")
        XCTAssertEqual(endpoint.method, .post)
        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(LessonListenPostDTO(playbackId: "p1"))) as? [String: String]
        XCTAssertEqual(body, ["playback_id": "p1"])

        let text = try decode(#"{"code":0,"httpStatus":200,"message":"OK","data":{"listen_count":"12.1k"}}"#, as: LessonListenResultDTO.self)
        XCTAssertEqual(text.listenCount, "12.1k")
        let number = try decode(#"{"code":0,"httpStatus":200,"message":"OK","data":{"listen_count":42}}"#, as: LessonListenResultDTO.self)
        XCTAssertEqual(number.listenCount, "42")
    }
}

/// Đếm số lần gọi ghi lượt nghe, lần đầu lỗi mạng.
private final class ListenSpyRepository: LessonsRepository, @unchecked Sendable {
    private let base = MockLessonsRepository()
    private(set) var playbackIDs: [UUID] = []
    var failuresLeft = 0

    func lessons(hskLevel: Int?, topic: String?, page: Int, size: Int) async throws -> LessonPage {
        try await base.lessons(hskLevel: hskLevel, topic: topic, page: page, size: size)
    }
    func lesson(id: String) async throws -> LessonDetail { try await base.lesson(id: id) }
    func progress(lessonID: String) async throws -> LessonServerProgress { try await base.progress(lessonID: lessonID) }
    func saveProgress(lessonID: String, revision: Int, positionSeconds: Double, completedSentenceIDs: [String]) async throws -> LessonServerProgress {
        try await base.saveProgress(lessonID: lessonID, revision: revision, positionSeconds: positionSeconds, completedSentenceIDs: completedSentenceIDs)
    }
    func recordListen(lessonID: String, playbackID: UUID) async throws -> String {
        playbackIDs.append(playbackID)
        if failuresLeft > 0 {
            failuresLeft -= 1
            throw URLError(.notConnectedToInternet)
        }
        return "99"
    }
    func saveSentenceResult(lessonID: String, sentenceID: String, score: Int, wrongIndexes: [Int]) async throws -> Bool {
        score < 80
    }
}

@MainActor
final class LessonListenTrackerTests: XCTestCase {
    func test_recordsOncePerSession_retriesWithSameUUID() async throws {
        let repository = ListenSpyRepository()
        repository.failuresLeft = 1
        let counts = LessonListenCounts()
        let sut = LessonListenTracker(lessonID: "mock-1", repository: repository, counts: counts)

        sut.playbackStarted()
        sut.playbackStarted()
        // Lần 1 lỗi, chờ 1 giây rồi thử lại.
        for _ in 0..<40 where repository.playbackIDs.count < 2 {
            try await Task.sleep(for: .milliseconds(100))
        }
        try await Task.sleep(for: .milliseconds(50))
        sut.playbackStarted()
        try await Task.sleep(for: .milliseconds(50))

        XCTAssertEqual(repository.playbackIDs.count, 2)
        XCTAssertEqual(Set(repository.playbackIDs).count, 1)
        XCTAssertEqual(counts.count(for: MockLessonsRepository.sample.summary), "99")
    }
}

final class LessonProgressStoreTests: XCTestCase {
    func test_currentLesson_isLatestOpenedUnfinished() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "test.current.\(UUID().uuidString)"))
        let store = LessonProgressStore(defaults: defaults)
        let base = MockLessonsRepository.sample.summary
        let other = LessonSummary(id: "mock-2", revision: 1, title: "Khác", coverText: "龟", topic: "Truyện",
                                  hskLevel: 2, coverGradient: 3, duration: "02:45", listenCount: "0", sentenceCount: 1)
        XCTAssertNil(store.currentLesson())

        store.markOpened(base, at: Date(timeIntervalSince1970: 100))
        store.markOpened(other, at: Date(timeIntervalSince1970: 200))
        XCTAssertEqual(store.currentLesson()?.lesson.id, "mock-2")

        // Bài mới nhất đã chép xong → quay về bài còn dở.
        store.save(score: 100, sentenceID: "x", lessonID: "mock-2", revision: 1)
        XCTAssertEqual(store.currentLesson()?.lesson.id, base.id)
        XCTAssertEqual(store.currentLesson()?.lesson.coverGradient, base.coverGradient)
        XCTAssertEqual(store.currentLesson()?.done, 0)
    }

    func test_saveAndRead_perRevision() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "lessons-tests-\(UUID().uuidString)"))
        let store = LessonProgressStore(defaults: defaults)
        store.save(score: 80, sentenceID: "s1", lessonID: "L", revision: 2)
        store.save(score: 120, sentenceID: "s2", lessonID: "L", revision: 2)

        let progress = store.progress(lessonID: "L", revision: 2)
        XCTAssertEqual(progress.scores, ["s1": 80, "s2": 100], "Điểm bị chặn trong 0…100")
        XCTAssertEqual(progress.averageScore, 90)
        XCTAssertTrue(store.progress(lessonID: "L", revision: 3).scores.isEmpty, "Bài sửa (revision mới) không dùng tiến độ cũ")
        XCTAssertEqual(store.lastInProgress()?.lessonID, "L")
        XCTAssertEqual(store.lastInProgress()?.done, 2)
    }
}

@MainActor
final class DictationViewModelTests: XCTestCase {
    private func makeDetail() -> LessonDetail {
        LessonDetail(
            summary: MockLessonsRepository.sample.summary,
            media: nil,
            sentences: Array(MockLessonsRepository.sample.sentences.prefix(2))
        )
    }

    func test_typeFullSentence_savesScore_thenNext() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "dictation-tests-\(UUID().uuidString)"))
        let store = LessonProgressStore(defaults: defaults)
        let sut = DictationViewModel(detail: makeDetail(), startIndex: 0, progressStore: store, repository: MockLessonsRepository(), accessToken: nil)

        sut.typed = "你好这个多少钱"
        sut.didType()
        XCTAssertTrue(sut.isChecked)
        XCTAssertEqual(sut.scores["s1"], 100)
        XCTAssertEqual(store.progress(lessonID: "mock-1", revision: 1).scores["s1"], 100)

        sut.next()
        XCTAssertEqual(sut.index, 1)
        XCTAssertFalse(sut.isChecked)
        XCTAssertEqual(sut.typed, "")
    }

    func test_revealAll_scoresZero_andSkipDoesNotSave() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "dictation-tests-\(UUID().uuidString)"))
        let store = LessonProgressStore(defaults: defaults)
        let sut = DictationViewModel(detail: makeDetail(), startIndex: 0, progressStore: store, repository: MockLessonsRepository(), accessToken: nil)

        sut.next() // bỏ qua câu 1: không lưu
        XCTAssertNil(sut.scores["s1"])
        sut.revealAll()
        XCTAssertTrue(sut.isChecked)
        XCTAssertEqual(sut.scores["s2"], 0)
    }
}

final class LessonProgressSyncTests: XCTestCase {
    func test_decode_progress_andEncodePutBody() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let json = """
        {"code":0,"httpStatus":200,"message":"OK","traceId":"t","data":{"lesson_id":"2d1b","revision":2,"position_seconds":6.5,
          "completed_sentence_ids":["sentence-1"],"sentence_count":2,"completed":false,"updated_at":"2026-12-02T11:00:00Z"}}
        """
        let progress = try XCTUnwrap(decoder.decode(APIResponse<LessonProgressDTO>.self, from: Data(json.utf8)).data).toDomain()
        XCTAssertEqual(progress.completedSentenceIDs, ["sentence-1"])
        XCTAssertEqual(progress.positionSeconds, 6.5)
        XCTAssertFalse(progress.completed)

        let empty = try XCTUnwrap(decoder.decode(APIResponse<LessonProgressDTO>.self, from: Data("""
        {"code":0,"httpStatus":200,"message":"OK","traceId":"t","data":{"lesson_id":"x","revision":1,"position_seconds":0,
          "completed_sentence_ids":[],"sentence_count":5,"completed":false,"updated_at":null}}
        """.utf8)).data).toDomain()
        XCTAssertTrue(empty.completedSentenceIDs.isEmpty)

        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(
            LessonProgressPutDTO(revision: 2, positionSeconds: 6.5, completedSentenceIds: ["sentence-1"])
        )) as? [String: Any]
        XCTAssertEqual(body?["revision"] as? Int, 2)
        XCTAssertEqual(body?["position_seconds"] as? Double, 6.5)
        XCTAssertEqual(body?["completed_sentence_ids"] as? [String], ["sentence-1"])
        let put = LessonsEndpoint.saveProgress(id: "2d1b", body: LessonProgressPutDTO(revision: 2, positionSeconds: 0, completedSentenceIds: []))
        XCTAssertEqual(put.path, "v1/lessons/2d1b/progress")
        XCTAssertEqual(put.method, .put)
        XCTAssertEqual(LessonsEndpoint.progress(id: "2d1b").method, .get)
    }

    func test_conflict409_isRecognised() {
        XCTAssertTrue(LessonsRepositoryImpl.isConflict(.api(code: 409, httpStatus: 409, message: "x", traceId: nil)))
        XCTAssertTrue(LessonsRepositoryImpl.isConflict(.server(statusCode: 409)))
        XCTAssertFalse(LessonsRepositoryImpl.isConflict(.server(statusCode: 400)))
    }

    func test_store_applyServer_mergesAndClearsPending() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "lessons-sync-\(UUID().uuidString)"))
        let store = LessonProgressStore(defaults: defaults)
        store.save(score: 90, sentenceID: "a", lessonID: "L", revision: 1)
        XCTAssertEqual(store.progress(lessonID: "L", revision: 1).pendingUpload, ["a"])

        store.applyServer(LessonServerProgress(
            lessonID: "L", revision: 1, positionSeconds: 3, completedSentenceIDs: ["a", "b"], sentenceCount: 3, completed: false
        ))
        let progress = store.progress(lessonID: "L", revision: 1)
        XCTAssertTrue(progress.pendingUpload.isEmpty)
        XCTAssertEqual(progress.completed, ["a", "b"], "Câu b chép ở máy khác vẫn tính là xong")
        XCTAssertNil(progress.scores["b"])
    }

    func test_legacyLocalData_isPendingUpload() throws {
        let legacy = #"{"scores":{"s1":80},"updatedAt":0}"#
        let progress = try JSONDecoder().decode(LessonProgressStore.Progress.self, from: Data(legacy.utf8))
        XCTAssertEqual(progress.pendingUpload, ["s1"])
        XCTAssertEqual(progress.completed, ["s1"])
    }
}

@MainActor
final class LessonDetailSyncTests: XCTestCase {
    func test_load_uploadsLocalOnlySentences() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "lessons-detail-\(UUID().uuidString)"))
        let store = LessonProgressStore(defaults: defaults)
        let summary = MockLessonsRepository.sample.summary
        let lessonID = "sync-\(UUID().uuidString)"
        let local = LessonSummary(
            id: lessonID, revision: summary.revision, title: summary.title, coverText: summary.coverText, topic: summary.topic,
            hskLevel: 1, coverGradient: 0, duration: "", listenCount: "0", sentenceCount: 4
        )
        store.save(score: 70, sentenceID: "s1", lessonID: lessonID, revision: summary.revision)
        let repository = MockLessonsRepository()
        let sut = LessonDetailViewModel(summary: local, repository: repository, progressStore: store, accessToken: { nil })

        await sut.load()

        let server = try await repository.progress(lessonID: lessonID)
        XCTAssertEqual(server.completedSentenceIDs, ["s1"], "Câu chép trên máy được đưa lên server")
        XCTAssertEqual(sut.doneCount, 1)
        XCTAssertTrue(store.progress(lessonID: lessonID, revision: summary.revision).pendingUpload.isEmpty)
    }
}

@MainActor
final class LessonTopicViewModelTests: XCTestCase {
    func test_listenValue_parsesShortForms() {
        XCTAssertEqual(LessonTopicViewModel.listenValue("12.1k"), 12_100, accuracy: 0.5)
        XCTAssertEqual(LessonTopicViewModel.listenValue("1.2M"), 1_200_000, accuracy: 0.5)
        XCTAssertEqual(LessonTopicViewModel.listenValue("950"), 950)
        XCTAssertEqual(LessonTopicViewModel.listenValue(""), 0)
    }

    func test_load_filtersByTopic_andSortsByListens() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "test.topic.\(UUID().uuidString)"))
        let sut = LessonTopicViewModel(topic: "Mua sắm", level: nil, repository: MockLessonsRepository(),
                                       progressStore: LessonProgressStore(defaults: defaults))
        await sut.load()
        XCTAssertEqual(sut.lessons.map(\.topic), ["Mua sắm"])
        sut.sort = .popular
        XCTAssertEqual(sut.visibleLessons.count, 1)
        sut.sort = .notDone
        XCTAssertEqual(sut.visibleLessons.count, 1, "Chưa chép câu nào thì vẫn là bài chưa học")
    }
}
