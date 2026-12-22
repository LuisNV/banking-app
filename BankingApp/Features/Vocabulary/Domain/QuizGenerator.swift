import Foundation

/// Tạo đề và chấm bài kiểm tra trên máy (dùng chung cho bản mock và bản API thật
/// khi server chưa có API kiểm tra).
enum QuizGenerator {
    /// - Parameters:
    ///   - pool: các từ trong phạm vi đã chọn (Tất cả / Đang học / Đã thuộc).
    ///   - levelWords: mọi từ của cấp, để lấy đáp án nhiễu.
    static func make(_ config: QuizConfig, pool: [VocabWord], levelWords: [VocabWord]) throws -> Quiz {
        let types = Array(config.types)
        guard !pool.isEmpty, !types.isEmpty else { throw VocabularyError.noWordsInScope }
        guard levelWords.count >= 4 else { throw VocabularyError.notEnoughWords }

        var picked = pool.shuffled()
        // Phạm vi ít từ hơn số câu: lặp lại từ (thường khác dạng câu) cho đủ.
        while picked.count < config.questionCount { picked += pool.shuffled() }
        let questions = picked.prefix(config.questionCount).enumerated().map { index, word in
            // Ghép chữ dùng cho cả từ một chữ (chọn đúng 1 ô trong lưới).
            let type = types.randomElement()!
            return type == .buildWord
                ? makeBuildQuestion(id: "q\(index)", word: word, levelWords: levelWords)
                : makeQuestion(id: "q\(index)", word: word, type: type, levelWords: levelWords)
        }
        return Quiz(id: UUID().uuidString, questions: questions)
    }

    /// Chữ người học đã chọn/ghép cho một câu (để ghi "Nhầm với …"), tối đa 64 ký tự.
    static func chosenText(_ question: QuizQuestion, answer: QuizAnswer) -> String? {
        let text = question.type == .buildWord
            ? answer.optionID
            : question.options.first { $0.id == answer.optionID }?.text
        return text.map { String($0.prefix(64)) }
    }

    static func correctCount(_ quiz: Quiz, answers: [QuizAnswer]) -> Int {
        quiz.questions.filter { question in
            answers.first { $0.questionID == question.id }?.optionID == question.correctOptionID
        }.count
    }

    private static func makeQuestion(id: String, word: VocabWord, type: QuizQuestionType, levelWords: [VocabWord]) -> QuizQuestion {
        // Đáp án nhiễu: ưu tiên cùng chủ đề (nếu có) rồi tới cùng cấp, không trùng nội dung với đáp án đúng.
        let others = levelWords.filter { $0.id != word.id }.shuffled()
        let sameTopic = word.topic == nil ? [] : others.filter { $0.topic == word.topic }
        let rest = others.filter { word.topic == nil || $0.topic != word.topic }
        let answerText = optionText(word, type: type)
        var distractors: [String] = []
        for candidate in sameTopic + rest where distractors.count < 3 {
            let text = optionText(candidate, type: type)
            if text != answerText && !distractors.contains(text) {
                distractors.append(text)
            }
        }
        let correctID = "\(id)-answer"
        let options = ([QuizOption(id: correctID, text: answerText)]
            + distractors.enumerated().map { QuizOption(id: "\(id)-\($0.offset)", text: $0.element) })
            .shuffled()
        return QuizQuestion(id: id, type: type, word: word, options: options, correctOptionID: correctID)
    }

    /// Số ô chữ trong lưới Ghép chữ (4 cột × 3 hàng).
    static let buildTileCount = 12

    /// Ghép chữ: các chữ của từ + chữ nhiễu, trộn lẫn. Chữ nhiễu ưu tiên lấy từ các từ có chung
    /// một chữ với đáp án (dễ nhầm), rồi tới các chữ khác cùng cấp; không trùng chữ của đáp án.
    static func makeBuildQuestion(id: String, word: VocabWord, levelWords: [VocabWord]) -> QuizQuestion {
        let answer = word.hanzi.map(String.init)
        let answerSet = Set(answer)
        let others = levelWords.filter { $0.id != word.id }.shuffled()
        let related = others.filter { !Set($0.hanzi.map(String.init)).isDisjoint(with: answerSet) }
        var distractors: [String] = []
        for candidate in related + others {
            for character in candidate.hanzi.map(String.init).shuffled()
            where distractors.count < buildTileCount - answer.count
                && !answerSet.contains(character) && !distractors.contains(character) && isHan(character) {
                distractors.append(character)
            }
        }
        let tiles = (answer + distractors).shuffled().enumerated().map {
            QuizOption(id: "\(id)-t\($0.offset)", text: $0.element)
        }
        return QuizQuestion(id: id, type: .buildWord, word: word, options: tiles, correctOptionID: word.hanzi)
    }

    private static func isHan(_ character: String) -> Bool {
        character.unicodeScalars.allSatisfy { $0.properties.isIdeographic }
    }

    private static func optionText(_ word: VocabWord, type: QuizQuestionType) -> String {
        type == .hanziToMeaning ? word.meaning : word.hanzi
    }
}
