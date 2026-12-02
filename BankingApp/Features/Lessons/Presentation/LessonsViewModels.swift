import Factory
import Foundation
import Observation

enum LessonRoute: Hashable {
    case detail(LessonSummary)
    case dictation(LessonDetail, startIndex: Int)
}

// MARK: - Danh sách

@Observable
@MainActor
final class LessonsListViewModel {
    struct Section: Identifiable {
        let topic: String
        let lessons: [LessonSummary]
        var id: String { topic }
    }

    /// `nil`: mọi cấp.
    let levels: [Int?] = [nil, 1, 2, 3, 4, 5, 6]
    private(set) var level: Int?
    private(set) var lessons: [LessonSummary] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private(set) var progressVersion = 0
    private var generation = 0

    private let repository: any LessonsRepository
    let progressStore: LessonProgressStore

    init(
        repository: any LessonsRepository = Container.shared.lessonsRepository(),
        progressStore: LessonProgressStore = Container.shared.lessonProgressStore()
    ) {
        self.repository = repository
        self.progressStore = progressStore
    }

    /// Nhóm theo chủ đề, giữ thứ tự server (bài cập nhật gần nhất trước).
    var sections: [Section] {
        var order: [String] = []
        var map: [String: [LessonSummary]] = [:]
        for lesson in lessons {
            if map[lesson.topic] == nil { order.append(lesson.topic) }
            map[lesson.topic, default: []].append(lesson)
        }
        return order.map { Section(topic: $0, lessons: map[$0] ?? []) }
    }

    /// Bài đang chép dở gần nhất (có trong danh sách đang xem).
    var resume: (lesson: LessonSummary, done: Int)? {
        _ = progressVersion
        guard let last = progressStore.lastInProgress(),
              let lesson = lessons.first(where: { $0.id == last.lessonID && $0.revision == last.revision }),
              last.done < lesson.sentenceCount else { return nil }
        return (lesson, last.done)
    }

    func done(for lesson: LessonSummary) -> Int {
        _ = progressVersion
        return progressStore.progress(lessonID: lesson.id, revision: lesson.revision).scores.count
    }

    func load() async {
        guard lessons.isEmpty else { return }
        await reload()
    }

    func select(level: Int?) async {
        guard level != self.level else { return }
        self.level = level
        await reload()
    }

    /// Kéo để làm mới / quay lại sau khi chép (cập nhật tiến độ).
    func reload() async {
        generation += 1
        let current = generation
        isLoading = true
        defer { if current == generation { isLoading = false } }
        do {
            // Tải tối đa 3 trang × 100 bài là đủ cho danh sách theo chủ đề.
            var all: [LessonSummary] = []
            var page = 0
            while page < 3 {
                let result = try await repository.lessons(hskLevel: level, topic: nil, page: page, size: 100)
                guard current == generation else { return }
                all += result.items
                guard result.hasMore else { break }
                page += 1
            }
            lessons = all
            errorMessage = nil
        } catch {
            guard current == generation else { return }
            errorMessage = error.localizedDescription
        }
    }

    func refreshProgress() { progressVersion += 1 }
}

// MARK: - Chi tiết bài

@Observable
@MainActor
final class LessonDetailViewModel {
    let summary: LessonSummary
    private(set) var detail: LessonDetail?
    private(set) var player: LessonPlayer?
    private(set) var errorMessage: String?
    private(set) var progress = LessonProgressStore.Progress()

    private let repository: any LessonsRepository
    private let progressStore: LessonProgressStore
    private let accessToken: () -> String?

    init(
        summary: LessonSummary,
        repository: any LessonsRepository = Container.shared.lessonsRepository(),
        progressStore: LessonProgressStore = Container.shared.lessonProgressStore(),
        accessToken: @escaping () -> String? = { Container.shared.tokenStore().accessToken }
    ) {
        self.summary = summary
        self.repository = repository
        self.progressStore = progressStore
        self.accessToken = accessToken
    }

    var sentences: [LessonSentence] { detail?.sentences ?? [] }
    var doneCount: Int { sentences.filter { progress.scores[$0.id] != nil }.count }
    /// Câu đầu tiên chưa chép (hết thì quay lại câu 1).
    var nextIndex: Int { sentences.firstIndex { progress.scores[$0.id] == nil } ?? 0 }
    var isFinished: Bool { !sentences.isEmpty && doneCount == sentences.count }

    func load() async {
        refreshProgress()
        guard detail == nil else { return }
        do {
            let detail = try await repository.lesson(id: summary.id)
            self.detail = detail
            if let media = detail.media {
                player = LessonPlayer(media: media, accessToken: accessToken())
            }
            errorMessage = nil
            refreshProgress()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func refreshProgress() {
        let revision = detail?.summary.revision ?? summary.revision
        progress = progressStore.progress(lessonID: summary.id, revision: revision)
    }

    func score(of sentence: LessonSentence) -> Int? { progress.scores[sentence.id] }
}

// MARK: - Nghe chép

@Observable
@MainActor
final class DictationViewModel {
    let detail: LessonDetail
    let player: LessonPlayer?
    private(set) var index: Int
    var typed = "" {
        didSet { evaluation = current.evaluate(typed: typed, revealed: revealed) }
    }
    private(set) var revealed: Set<Int> = []
    private(set) var evaluation: DictationSentence.Evaluation
    private(set) var current: DictationSentence
    /// Câu đã chấm xong (đủ từ) và đang hiện kết quả.
    private(set) var isChecked = false
    private(set) var scores: [String: Int]

    private let progressStore: LessonProgressStore
    static let rates: [Double] = [1, 0.75, 0.5]

    init(
        detail: LessonDetail,
        startIndex: Int,
        progressStore: LessonProgressStore = Container.shared.lessonProgressStore(),
        accessToken: String? = Container.shared.tokenStore().accessToken
    ) {
        self.detail = detail
        self.progressStore = progressStore
        self.player = detail.media.map { LessonPlayer(media: $0, accessToken: accessToken) }
        let index = min(max(startIndex, 0), max(detail.sentences.count - 1, 0))
        self.index = index
        let sentence = DictationSentence(detail.sentences.isEmpty ? "" : detail.sentences[index].text)
        self.current = sentence
        self.evaluation = sentence.evaluate(typed: "", revealed: [])
        self.scores = progressStore.progress(lessonID: detail.summary.id, revision: detail.summary.revision).scores
    }

    var sentence: LessonSentence? { detail.sentences.indices.contains(index) ? detail.sentences[index] : nil }
    var total: Int { detail.sentences.count }
    var doneCount: Int { detail.sentences.filter { scores[$0.id] != nil }.count }
    var progress: Double { total == 0 ? 0 : Double(doneCount) / Double(total) }
    var isLast: Bool { index >= total - 1 }
    var averageScore: Int? { scores.isEmpty ? nil : scores.values.reduce(0, +) / scores.count }

    var rateTitle: String {
        let rate = player?.rate ?? 1
        return rate == 1 ? "1×" : rate == 0.75 ? "0.75×" : "0.5×"
    }

    func playCurrent() {
        guard let sentence else { return }
        player?.play(from: sentence.start, to: sentence.end)
    }

    func cycleRate() {
        guard let player else { return }
        let current = Self.rates.firstIndex(of: player.rate) ?? 0
        player.rate = Self.rates[(current + 1) % Self.rates.count]
    }

    func reveal(wordAt index: Int) {
        guard !isChecked else { return }
        revealed.insert(index)
        evaluation = current.evaluate(typed: typed, revealed: revealed)
        finishIfComplete()
    }

    func revealAll() {
        guard !isChecked else { return }
        revealed = Set(current.words.indices)
        evaluation = current.evaluate(typed: typed, revealed: revealed)
        finishIfComplete()
    }

    /// Gọi khi người học gõ: chép đủ câu thì tự chấm.
    func didType() { finishIfComplete() }

    /// "Tiếp theo" (đã chấm) hoặc "Bỏ qua câu này" (chưa chấm: không lưu điểm).
    func next() {
        guard !isLast else { return }
        go(to: index + 1)
    }

    func previous() {
        guard index > 0 else { return }
        go(to: index - 1)
    }

    func go(to newIndex: Int) {
        guard detail.sentences.indices.contains(newIndex) else { return }
        index = newIndex
        current = DictationSentence(detail.sentences[newIndex].text)
        revealed = []
        isChecked = false
        typed = ""
        playCurrent()
    }

    private func finishIfComplete() {
        guard evaluation.isComplete, !isChecked, let sentence else { return }
        isChecked = true
        scores[sentence.id] = evaluation.score
        progressStore.save(
            score: evaluation.score, sentenceID: sentence.id,
            lessonID: detail.summary.id, revision: detail.summary.revision
        )
    }
}
