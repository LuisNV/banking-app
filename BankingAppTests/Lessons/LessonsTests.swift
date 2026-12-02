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

        // Sai một chữ: phần sau chữ sai không được tính.
        let wrong = sentence.evaluate(typed: "十午块", revealed: [])
        XCTAssertEqual(wrong.correctPrefix, 1)
        XCTAssertFalse(wrong.isComplete)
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
}

final class LessonProgressStoreTests: XCTestCase {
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
        let sut = DictationViewModel(detail: makeDetail(), startIndex: 0, progressStore: store, accessToken: nil)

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
        let sut = DictationViewModel(detail: makeDetail(), startIndex: 0, progressStore: store, accessToken: nil)

        sut.next() // bỏ qua câu 1: không lưu
        XCTAssertNil(sut.scores["s1"])
        sut.revealAll()
        XCTAssertTrue(sut.isChecked)
        XCTAssertEqual(sut.scores["s2"], 0)
    }
}
