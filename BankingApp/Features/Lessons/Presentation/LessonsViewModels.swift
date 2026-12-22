import Factory
import Foundation
import Observation

enum LessonRoute: Hashable {
    case detail(LessonSummary)
    case dictation(LessonDetail, startIndex: Int)
    /// Tất cả bài của một chủ đề; `level`: bộ lọc HSK đang chọn ở tab Bài học.
    case topic(String, level: Int?)
}

// MARK: - Tất cả bài của chủ đề

@Observable
@MainActor
final class LessonTopicViewModel {
    enum Sort: String, CaseIterable, Identifiable {
        case newest = "Mới nhất"
        case popular = "Nghe nhiều"
        case notDone = "Chưa học"
        var id: String { rawValue }
    }

    let topic: String
    let levels: [Int?] = [nil, 1, 2, 3, 4, 5, 6]
    private(set) var level: Int?
    var sort: Sort = .newest
    private(set) var lessons: [LessonSummary] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private(set) var progressVersion = 0
    private var page = 0
    private var hasMore = true
    private var generation = 0

    private let repository: any LessonsRepository
    private let progressStore: LessonProgressStore
    static let pageSize = 30

    init(
        topic: String,
        level: Int?,
        repository: any LessonsRepository = Container.shared.lessonsRepository(),
        progressStore: LessonProgressStore = Container.shared.lessonProgressStore()
    ) {
        self.topic = topic
        self.level = level
        self.repository = repository
        self.progressStore = progressStore
    }

    /// Bài đang hiện theo cách sắp xếp (server trả bài cập nhật gần nhất trước).
    var visibleLessons: [LessonSummary] {
        _ = progressVersion
        switch sort {
        case .newest:
            return lessons
        case .popular:
            return lessons.enumerated()
                .sorted { (Self.listenValue($0.element.listenCount), -$0.offset) > (Self.listenValue($1.element.listenCount), -$1.offset) }
                .map(\.element)
        case .notDone:
            return lessons.filter { $0.sentenceCount == 0 || done(for: $0) < $0.sentenceCount }
        }
    }

    var doneCount: Int {
        _ = progressVersion
        return lessons.filter { $0.sentenceCount > 0 && done(for: $0) >= $0.sentenceCount }.count
    }

    func done(for lesson: LessonSummary) -> Int {
        progressStore.progress(lessonID: lesson.id, revision: lesson.revision).completed.count
    }

    func refreshProgress() { progressVersion += 1 }

    func load() async {
        guard lessons.isEmpty else { return }
        await reload()
    }

    func select(level: Int?) async {
        guard level != self.level else { return }
        self.level = level
        await reload()
    }

    func reload() async {
        generation += 1
        page = 0
        hasMore = true
        lessons = []
        await loadNextPage()
    }

    /// Tải thêm khi cuộn tới cuối.
    func loadMoreIfNeeded(current lesson: LessonSummary) async {
        guard visibleLessons.suffix(2).contains(where: { $0.id == lesson.id }) else { return }
        await loadNextPage()
    }

    private func loadNextPage() async {
        guard hasMore, !isLoading else { return }
        let current = generation
        isLoading = true
        defer { if current == generation { isLoading = false } }
        do {
            let result = try await repository.lessons(hskLevel: level, topic: topic, page: page, size: Self.pageSize)
            guard current == generation else { return }
            let known = Set(lessons.map(\.id))
            lessons += result.items.filter { !known.contains($0.id) }
            hasMore = result.hasMore
            page += 1
            errorMessage = nil
        } catch {
            guard current == generation else { return }
            errorMessage = error.localizedDescription
        }
    }

    /// "12.1k" → 12100, "1.2M" → 1200000, "950" → 950.
    static func listenValue(_ text: String) -> Double {
        let trimmed = text.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: ",", with: ".")
        let multiplier: Double = trimmed.hasSuffix("k") ? 1_000 : trimmed.hasSuffix("m") ? 1_000_000 : 1
        let number = Double(trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "km"))) ?? 0
        return number * multiplier
    }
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
        return progressStore.progress(lessonID: lesson.id, revision: lesson.revision).completed.count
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
    private let listenTracker: LessonListenTracker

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
        self.listenTracker = LessonListenTracker(lessonID: summary.id, repository: repository)
    }

    /// Xem cả đoạn video từ đầu; lần phát đầu tiên tính một lượt nghe.
    func playWholeVideo() {
        guard let player else { return }
        player.play(from: 0, to: nil)
        listenTracker.playbackStarted()
    }

    var sentences: [LessonSentence] { detail?.sentences ?? [] }
    var doneCount: Int { sentences.filter { progress.completed.contains($0.id) }.count }
    /// Câu đầu tiên chưa chép (hết thì quay lại câu 1).
    var nextIndex: Int { sentences.firstIndex { !progress.completed.contains($0.id) } ?? 0 }
    var isFinished: Bool { !sentences.isEmpty && doneCount == sentences.count }

    func load() async {
        refreshProgress()
        guard detail == nil else { return }
        do {
            let detail = try await repository.lesson(id: summary.id)
            self.detail = detail
            progressStore.markOpened(detail.summary)
            if let media = detail.media {
                player = LessonPlayer(media: media, accessToken: accessToken())
            }
            errorMessage = nil
            refreshProgress()
            await syncProgress()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Đọc tiến độ server (đổi máy / cài lại app vẫn có), rồi gửi các câu đã chép trên máy
    /// mà server chưa có (cùng revision). Lỗi mạng thì giữ tiến độ trên máy, lần sau thử lại.
    func syncProgress() async {
        guard let detail else { return }
        let revision = detail.summary.revision
        do {
            var server = try await repository.progress(lessonID: summary.id)
            guard server.revision == revision else { return }
            progressStore.applyServer(server)
            let local = progressStore.progress(lessonID: summary.id, revision: revision)
            let validIDs = Set(detail.sentences.map(\.id))
            let missing = local.completed.subtracting(server.completedSentenceIDs).intersection(validIDs)
            if !missing.isEmpty {
                server = try await repository.saveProgress(
                    lessonID: summary.id, revision: revision,
                    positionSeconds: server.positionSeconds,
                    completedSentenceIDs: missing.sorted()
                )
                progressStore.applyServer(server)
            }
        } catch {
            // Giữ bản trên máy; câu chưa gửi vẫn nằm trong `pendingUpload`.
        }
        refreshProgress()
    }

    func refreshProgress() {
        let revision = detail?.summary.revision ?? summary.revision
        progress = progressStore.progress(lessonID: summary.id, revision: revision)
    }

    func score(of sentence: LessonSentence) -> Int? { progress.scores[sentence.id] }
    /// Đã chép (trên máy này hoặc máy khác).
    func isDone(_ sentence: LessonSentence) -> Bool { progress.completed.contains(sentence.id) }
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
    /// Câu đã xong (gồm cả câu chép ở máy khác, không có điểm).
    private(set) var completed: Set<String>
    /// Server báo bài đã có bản mới (409): cần thoát ra mở lại.
    var isRevisionOutdated = false

    private let progressStore: LessonProgressStore
    private let repository: any LessonsRepository
    private let listenTracker: LessonListenTracker
    static let rates: [Double] = [1, 0.75, 0.5]

    init(
        detail: LessonDetail,
        startIndex: Int,
        progressStore: LessonProgressStore = Container.shared.lessonProgressStore(),
        repository: any LessonsRepository = Container.shared.lessonsRepository(),
        accessToken: String? = Container.shared.tokenStore().accessToken
    ) {
        self.detail = detail
        self.progressStore = progressStore
        self.repository = repository
        self.listenTracker = LessonListenTracker(lessonID: detail.summary.id, repository: repository)
        self.player = detail.media.map { LessonPlayer(media: $0, accessToken: accessToken) }
        let index = min(max(startIndex, 0), max(detail.sentences.count - 1, 0))
        self.index = index
        let sentence = detail.sentences.isEmpty
            ? DictationSentence("")
            : DictationSentence(detail.sentences[index].text, pinyin: detail.sentences[index].pinyin)
        self.current = sentence
        self.evaluation = sentence.evaluate(typed: "", revealed: [])
        let saved = progressStore.progress(lessonID: detail.summary.id, revision: detail.summary.revision)
        progressStore.markOpened(detail.summary)
        self.scores = saved.scores
        self.completed = saved.completed
    }

    var sentence: LessonSentence? { detail.sentences.indices.contains(index) ? detail.sentences[index] : nil }
    var total: Int { detail.sentences.count }
    var doneCount: Int { detail.sentences.filter { completed.contains($0.id) }.count }
    var progress: Double { total == 0 ? 0 : Double(doneCount) / Double(total) }
    var isLast: Bool { index >= total - 1 }
    var averageScore: Int? { scores.isEmpty ? nil : scores.values.reduce(0, +) / scores.count }

    var rateTitle: String {
        let rate = player?.rate ?? 1
        return rate == 1 ? "1×" : rate == 0.75 ? "0.75×" : "0.5×"
    }

    func playCurrent() {
        guard let sentence, let player else { return }
        player.play(from: sentence.start, to: sentence.end)
        // Một lượt nghe cho mỗi lần mở màn nghe chép (gửi khi phát lần đầu).
        listenTracker.playbackStarted()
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
        current = DictationSentence(detail.sentences[newIndex].text, pinyin: detail.sentences[newIndex].pinyin)
        revealed = []
        isChecked = false
        typed = ""
        playCurrent()
    }

    private func finishIfComplete() {
        guard evaluation.isComplete, !isChecked, let sentence else { return }
        isChecked = true
        scores[sentence.id] = evaluation.score
        completed.insert(sentence.id)
        progressStore.save(
            score: evaluation.score, sentenceID: sentence.id,
            lessonID: detail.summary.id, revision: detail.summary.revision
        )
        upload(sentence)
        reportSentence(sentence, evaluation: evaluation)
    }

    /// Báo điểm câu cho Sổ lỗi (tab Ôn tập). Lỗi mạng thì bỏ qua: không ảnh hưởng việc chép.
    private func reportSentence(_ sentence: LessonSentence, evaluation: DictationSentence.Evaluation) {
        let lessonID = detail.summary.id
        let wrong = current.wrongOffsets(in: evaluation)
        let score = evaluation.score
        Task { [repository] in
            _ = try? await repository.saveSentenceResult(
                lessonID: lessonID, sentenceID: sentence.id, score: score, wrongIndexes: wrong
            )
        }
    }

    /// Gửi câu vừa xong (kèm các câu còn chờ) lên server; vị trí = cuối câu.
    private func upload(_ sentence: LessonSentence) {
        let lessonID = detail.summary.id
        let revision = detail.summary.revision
        let pending = progressStore.progress(lessonID: lessonID, revision: revision).pendingUpload
        let ids = pending.union([sentence.id]).intersection(detail.sentences.map(\.id)).sorted()
        Task { [repository, progressStore] in
            do {
                let server = try await repository.saveProgress(
                    lessonID: lessonID, revision: revision,
                    positionSeconds: sentence.end, completedSentenceIDs: ids
                )
                progressStore.applyServer(server)
                self.completed.formUnion(server.completedSentenceIDs)
            } catch LessonsError.revisionOutdated {
                self.isRevisionOutdated = true
            } catch {
                // Mất mạng: câu vẫn nằm trong `pendingUpload`, gửi lại lần sau.
            }
        }
    }
}
