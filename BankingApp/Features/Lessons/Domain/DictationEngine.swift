import Foundation

/// Chấm bài nghe chép ở mức Khó.
///
/// - Câu đúng được tách thành từ (bằng bộ tách từ tiếng Trung có sẵn của iOS) để vẽ các ô từ;
///   mỗi chữ chưa nghe ra hiện thành dấu chấm.
/// - Chữ người học gõ được so từ đầu câu: gõ đúng tới đâu, chữ hiện xanh tới đó.
/// - Dấu câu và khoảng trắng không tính điểm.
/// - Từ được xem (👁 hoặc "Hiện tất cả từ") hiện ra nhưng không được tính điểm.
struct DictationSentence: Equatable, Sendable {
    enum Piece: Equatable, Sendable {
        case word(index: Int, text: String)
        case punctuation(String)
    }

    let pieces: [Piece]
    let words: [String]

    init(_ sentence: String) {
        var pieces: [Piece] = []
        var words: [String] = []
        for token in Self.tokenize(sentence) {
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
        var isTyped: Bool { characters.allSatisfy { $0.1 == .typed } }
        var isRevealed: Bool

        static func == (lhs: Slot, rhs: Slot) -> Bool {
            lhs.index == rhs.index && lhs.isRevealed == rhs.isRevealed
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
    }

    func evaluate(typed: String, revealed: Set<Int>) -> Evaluation {
        let target = target
        let input = Array(typed.filter { !Self.isIgnored($0) })
        var prefix = 0
        while prefix < min(input.count, target.count), input[prefix] == target[prefix] { prefix += 1 }

        var slots: [Slot] = []
        var position = 0
        var credited = 0
        for (index, word) in words.enumerated() {
            let isRevealed = revealed.contains(index)
            let characters: [(Character, CharState)] = word.enumerated().map { offset, character in
                let at = position + offset
                if at < prefix {
                    if !isRevealed { credited += 1 }
                    return (character, .typed)
                }
                return (character, isRevealed ? .revealed : .hidden)
            }
            position += word.count
            slots.append(Slot(index: index, characters: characters, isRevealed: isRevealed))
        }
        let complete = slots.allSatisfy { $0.isTyped || $0.isRevealed }
        let score = target.isEmpty ? 100 : credited * 100 / target.count
        return Evaluation(slots: slots, isComplete: complete, score: score, correctPrefix: prefix)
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
