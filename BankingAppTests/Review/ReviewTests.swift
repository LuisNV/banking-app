import XCTest
@testable import BankingApp

final class ReviewDataTests: XCTestCase {
    private func decode<T: Decodable>(_ json: String, as type: T.Type) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return try XCTUnwrap(decoder.decode(APIResponse<T>.self, from: Data(json.utf8)).data)
    }

    func test_decode_summary() throws {
        let json = """
        {"code":0,"httpStatus":200,"message":"OK","data":{"dueWords":18,"dueLevel":1,"weakSentences":6,
        "wordMistakes":9,"estimatedMinutes":8,"reviewedToday":0,"streakDays":3,
        "week":[{"date":"2026-12-21","studied":true,"today":false},{"date":"2026-12-22","studied":false,"today":true}],
        "forecast":[{"date":"2026-12-23","count":0},{"date":"2026-12-24","count":12}],
        "frequentMistakes":[{"level":1,"entryNumber":12,"hanzi":"再见","pinyin":"zàijiàn","meaning":"tạm biệt",
        "audioPath":"/audio/hsk/1/12.m4a","wrongCount":4,"confusedWith":"谢谢","lastWrongAt":"2026-12-22T08:20:30.899442Z"}]}}
        """
        let summary = try decode(json, as: ReviewSummaryDTO.self).toDomain(apiOrigin: URL(string: "https://api.example.com")!)
        XCTAssertEqual(summary.totalDue, 24)
        XCTAssertEqual(summary.mistakeCount, 15)
        XCTAssertEqual(summary.week.count, 2)
        XCTAssertTrue(summary.week[1].isToday)
        XCTAssertEqual(summary.nextDue?.count, 12)
        let word = try XCTUnwrap(summary.frequentMistakes.first)
        XCTAssertEqual(word.id, "hsk1-12")
        XCTAssertEqual(word.audioURL?.absoluteString, "https://api.example.com/audio/hsk/1/12.m4a")
        XCTAssertNotNil(word.lastWrongAt, "Đọc được thời điểm có phần lẻ giây")
        XCTAssertEqual(word.word.entryNumber, 12)
    }

    func test_decode_sentenceMistakes() throws {
        let json = """
        {"code":0,"httpStatus":200,"message":"OK","data":[{"lessonId":"L1","lessonTitle":"Hỏi giá","coverGradient":2,
        "hskLevel":1,"sentenceId":"s2","sentenceIndex":2,"text":"多少钱？","pinyin":"duō shǎo qián?","vi":"Bao nhiêu tiền?",
        "score":50,"wrongIndexes":[0,1],"updatedAt":"2026-12-22T08:20:39Z"}]}
        """
        let item = try XCTUnwrap(try decode(json, as: [SentenceMistakeDTO].self).first?.toDomain())
        XCTAssertEqual(item.id, "L1#s2")
        XCTAssertEqual(item.wrongIndexes, [0, 1])
        XCTAssertEqual(item.sentenceIndex, 2)
    }

    func test_reviewRequest_sendsAnswerOnlyWhenPresent() throws {
        let body = HSKReviewRequestDTO(items: [
            .init(level: 1, entryNumber: 3, result: "FORGOT", answer: "谢谢"),
            .init(level: 1, entryNumber: 4, result: "REMEMBERED"),
        ])
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any])
        let items = try XCTUnwrap(json["items"] as? [[String: Any]])
        XCTAssertEqual(items[0]["answer"] as? String, "谢谢")
        XCTAssertNil(items[1]["answer"])
    }

    func test_chosenText_buildWordUsesJoinedCharacters() throws {
        let word = try XCTUnwrap(MockVocabularyData.hsk1.first { $0.hanzi.count == 2 })
        let question = QuizGenerator.makeBuildQuestion(id: "q0", word: word, levelWords: MockVocabularyData.hsk1)
        XCTAssertEqual(QuizGenerator.chosenText(question, answer: QuizAnswer(questionID: "q0", optionID: "你我", elapsed: 1)), "你我")
    }
}

@MainActor
final class ReviewViewModelTests: XCTestCase {
    func test_load_mockSummary_andDoneState() async {
        let sut = ReviewViewModel(repository: MockReviewRepository())
        await sut.load()
        XCTAssertNotNil(sut.summary)
        XCTAssertEqual(sut.level, 1)
        XCTAssertFalse(sut.isDoneToday)
    }
}
