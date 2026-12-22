import Foundation

/// Chấm bài nghe chép ở mức Khó.
///
/// - Câu đúng được tách thành từ (bằng bộ tách từ tiếng Trung có sẵn của iOS) để vẽ các ô từ;
///   mỗi chữ chưa nghe ra hiện thành dấu chấm.
/// - Chữ người học gõ được so theo vị trí trong câu: chữ thứ n gõ đúng chữ thứ n của câu thì hiện
///   (chữ trước đó gõ sai vẫn ẩn, chữ sau đúng vẫn hiện).
/// - Chữ đã hiện (gõ đúng hoặc được xem) kèm pinyin bên dưới.
/// - Dấu câu và khoảng trắng không tính điểm.
/// - Từ được xem (👁 hoặc "Hiện tất cả từ") hiện ra nhưng không được tính điểm.
struct DictationSentence: Equatable, Sendable {
    enum Piece: Equatable, Sendable {
        case word(index: Int, text: String)
        case punctuation(String)
    }

    let pieces: [Piece]
    let words: [String]
    /// Pinyin của từng chữ trong `target` (cùng độ dài); `nil` nếu không xác định được.
    let characterPinyin: [String?]
    /// Vị trí của từng chữ trong `target` trong câu gốc (tính cả dấu câu), để báo chữ sai cho server.
    let targetOffsets: [Int]

    /// - Parameter pinyin: pinyin cả câu từ server (vd. "nǐ hǎo, zhè ge duō shǎo qián?"),
    ///   dùng để gắn pinyin cho từng chữ; không khớp số âm tiết thì tự phiên âm bằng iOS.
    init(_ sentence: String, pinyin: String? = nil) {
        var pieces: [Piece] = []
        var words: [String] = []
        var offsets: [Int] = []
        var cursor = 0
        for token in Self.tokenize(sentence) {
            for character in token {
                if !Self.isIgnored(character) { offsets.append(cursor) }
                cursor += 1
            }
            let letters = token.filter { !Self.isIgnored($0) }
            if letters.isEmpty {
                let marks = token.filter { !$0.isWhitespace }
                if !marks.isEmpty { pieces.append(.punctuation(marks)) }
            } else {
                pieces.append(.word(index: words.count, text: letters))
                words.append(letters)
            }
        }
        self.pieces = pieces
        self.words = words
        self.characterPinyin = Self.alignPinyin(words: words, pinyin: pinyin)
        self.targetOffsets = offsets
    }

    /// Vị trí (trong câu gốc) các chữ chưa gõ đúng: chữ sai, chữ phải xem, chữ còn ẩn.
    func wrongOffsets(in evaluation: Evaluation) -> [Int] {
        let states = evaluation.slots.flatMap { $0.characters.map(\.1) }
        return zip(states, targetOffsets).compactMap { $0.0 == .typed ? nil : $0.1 }
    }

    /// Chữ cần chép, đã bỏ dấu câu.
    var target: [Character] { Array(words.joined()) }

    // MARK: Chấm

    enum CharState: Equatable, Sendable {
        case typed, revealed, hidden
    }

    struct Slot: Equatable, Sendable {
        let index: Int
        let characters: [(Character, CharState)]
        /// Pinyin từng chữ (cùng thứ tự `characters`).
        let pinyin: [String?]
        var isTyped: Bool { characters.allSatisfy { $0.1 == .typed } }
        var isRevealed: Bool

        static func == (lhs: Slot, rhs: Slot) -> Bool {
            lhs.index == rhs.index && lhs.isRevealed == rhs.isRevealed && lhs.pinyin == rhs.pinyin
                && lhs.characters.map(\.0) == rhs.characters.map(\.0)
                && lhs.characters.map(\.1) == rhs.characters.map(\.1)
        }
    }

    struct Evaluation: Equatable, Sendable {
        let slots: [Slot]
        /// Mọi từ đã gõ đúng hoặc đã được xem.
        let isComplete: Bool
        /// 0…100: chữ gõ đúng (không tính chữ thuộc từ đã xem) trên tổng số chữ.
        let score: Int
        /// Số chữ gõ đúng liên tiếp từ đầu câu.
        let correctPrefix: Int
        /// Số chữ gõ đúng vị trí (tính cả chữ ở sau một chữ sai).
        let correctCount: Int
    }

    func evaluate(typed: String, revealed: Set<Int>) -> Evaluation {
        let target = target
        let input = Array(typed.filter { !Self.isIgnored($0) })
        // So theo vị trí: chữ thứ n người gõ ↔ chữ thứ n của câu.
        let matches = target.indices.map { $0 < input.count && input[$0] == target[$0] }
        var prefix = 0
        while prefix < matches.count, matches[prefix] { prefix += 1 }

        var slots: [Slot] = []
        var position = 0
        var credited = 0
        for (index, word) in words.enumerated() {
            let isRevealed = revealed.contains(index)
            let characters: [(Character, CharState)] = word.enumerated().map { offset, character in
                if matches[position + offset] {
                    if !isRevealed { credited += 1 }
                    return (character, .typed)
                }
                return (character, isRevealed ? .revealed : .hidden)
            }
            let pinyin = Array(characterPinyin[position..<position + word.count])
            position += word.count
            slots.append(Slot(index: index, characters: characters, pinyin: pinyin, isRevealed: isRevealed))
        }
        let complete = slots.allSatisfy { $0.isTyped || $0.isRevealed }
        let score = target.isEmpty ? 100 : credited * 100 / target.count
        return Evaluation(
            slots: slots, isComplete: complete, score: score,
            correctPrefix: prefix, correctCount: matches.filter { $0 }.count
        )
    }

    // MARK: Pinyin

    /// Gắn pinyin cho từng chữ: dùng pinyin server nếu số âm tiết khớp số chữ Hán
    /// (chữ 儿 sau âm tiết kết thúc bằng "r", vd. "diǎnr", không chiếm âm tiết riêng);
    /// không khớp thì phiên âm từng từ bằng bộ chuyển chữ của iOS.
    static func alignPinyin(words: [String], pinyin: String?) -> [String?] {
        let characters = Array(words.joined())
        if let pinyin, let aligned = align(characters, syllables: syllables(in: pinyin)) {
            return aligned
        }
        return words.flatMap { word -> [String?] in
            word.map { character -> String? in
                guard isHan(character) else { return nil }
                let latin = String(character).applyingTransform(.mandarinToLatin, reverse: false)
                return latin?.trimmingCharacters(in: .whitespaces).nilIfEmpty
            }
        }
    }

    static func syllables(in pinyin: String) -> [String] {
        pinyin
            .split { $0.isWhitespace || ($0.isPunctuation && $0 != "'" && $0 != "’") || $0.isSymbol }
            .flatMap { $0.split { $0 == "'" || $0 == "’" } }
            .map { String($0).lowercased() }
            .filter { !$0.isEmpty }
    }

    private static func align(_ characters: [Character], syllables: [String]) -> [String?]? {
        var result: [String?] = []
        var next = 0
        for character in characters {
            if isHan(character) {
                if character == "儿", let previous = result.last ?? nil,
                   previous.count > 2, previous.hasSuffix("r") {
                    result.append(nil)
                    continue
                }
                guard next < syllables.count else { return nil }
                result.append(syllables[next])
                next += 1
            } else if next < syllables.count, syllables[next] == String(character).lowercased() {
                // Chữ số / chữ Latin viết y như trong pinyin.
                result.append(nil)
                next += 1
            } else {
                result.append(nil)
            }
        }
        return next == syllables.count ? result : nil
    }

    static func isHan(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { $0.properties.isIdeographic }
    }

    // MARK: Tách từ

    static func isIgnored(_ character: Character) -> Bool {
        character.isWhitespace || character.isPunctuation || character.isSymbol
    }

    /// Tách từ tiếng Trung bằng `CFStringTokenizer` (locale zh-Hans), giữ cả dấu câu giữa các từ.
    private static func tokenize(_ text: String) -> [String] {
        let string = text as NSString
        let range = CFRange(location: 0, length: string.length)
        let tokenizer = CFStringTokenizerCreate(
            kCFAllocatorDefault, text as CFString, range,
            kCFStringTokenizerUnitWordBoundary, Locale(identifier: "zh-Hans") as CFLocale
        )
        var tokens: [String] = []
        var cursor = 0
        while CFStringTokenizerAdvanceToNextToken(tokenizer) != [] {
            let tokenRange = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            if tokenRange.location > cursor {
                tokens.append(string.substring(with: NSRange(location: cursor, length: tokenRange.location - cursor)))
            }
            tokens.append(string.substring(with: NSRange(location: tokenRange.location, length: tokenRange.length)))
            cursor = tokenRange.location + tokenRange.length
        }
        if cursor < string.length {
            tokens.append(string.substring(from: cursor))
        }
        // Tách riêng dấu câu dính liền chữ trong cùng một token.
        return tokens.flatMap(splitMarks)
    }

    private static func splitMarks(_ token: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var currentIsMark: Bool?
        for character in token {
            let isMark = isIgnored(character)
            if let currentIsMark, currentIsMark != isMark {
                parts.append(current)
                current = ""
            }
            current.append(character)
            currentIsMark = isMark
        }
        if !current.isEmpty { parts.append(current) }
        return parts
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
