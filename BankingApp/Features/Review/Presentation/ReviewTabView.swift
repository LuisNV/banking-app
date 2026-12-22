import SwiftUI

/// Tab "Ôn tập": việc cần ôn hôm nay, chuỗi ngày học trong tuần, các cách ôn, từ hay quên.
struct ReviewTabView: View {
    let homeViewModel: HomeViewModel
    @State private var viewModel = ReviewViewModel()
    @State private var path = NavigationPath()
    @State private var flashcardSource: FlashcardSource?
    @State private var quizLaunch: QuizLaunch?
    @State private var afterQuiz: AfterQuiz?

    private enum AfterQuiz {
        case review([VocabWord])
        case again(QuizConfig)
    }

    private let modeColumns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible())]

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    if let summary = viewModel.summary {
                        if viewModel.isDoneToday {
                            DoneCard(summary: summary)
                        } else {
                            DueCard(summary: summary, onStart: start)
                        }
                        WeekStrip(summary: summary)
                        if viewModel.isDoneToday && !summary.forecast.isEmpty {
                            sectionTitle("7 ngày tới", trailing: Text("số từ cần ôn"))
                            ForecastChart(days: summary.forecast)
                        }
                        sectionTitle("Cách ôn")
                        modes(summary)
                        if !summary.frequentMistakes.isEmpty {
                            sectionTitle("Từ hay quên", trailing: Button("Xem sổ lỗi") {
                                path.append(ReviewRoute.mistakes(.words))
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppColor.brand))
                            ForgottenWords(words: summary.frequentMistakes)
                        }
                    } else if viewModel.isLoading {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 240)
                    } else if let error = viewModel.errorMessage {
                        VStack(spacing: 10) {
                            Text(error)
                                .font(.subheadline)
                                .foregroundStyle(AppColor.textSecondary)
                                .multilineTextAlignment(.center)
                            Button("Thử lại") { Task { await viewModel.load() } }
                                .buttonStyle(SelectableChipStyle(isSelected: false, height: 40))
                        }
                        .frame(maxWidth: .infinity, minHeight: 240)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
            .refreshable { await viewModel.load() }
            .floatingTabBarInset()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: ReviewRoute.self) { route in
                switch route {
                case .mistakes(let tab):
                    ReviewMistakesView(tab: tab, path: $path) { flashcardSource = .words($0) }
                }
            }
            .navigationDestination(for: LessonRoute.self) { route in
                switch route {
                case .detail(let summary):
                    LessonDetailView(summary: summary)
                case .dictation(let detail, let startIndex):
                    DictationView(viewModel: DictationViewModel(detail: detail, startIndex: startIndex))
                case .topic(let topic, let level):
                    LessonTopicView(topic: topic, level: level)
                }
            }
        }
        .task { await viewModel.load() }
        .onChange(of: path.count) { _, count in
            withAnimation(.easeOut(duration: 0.2)) { homeViewModel.isTabBarHidden = count > 0 }
            if count == 0 { Task { await viewModel.load() } }
        }
        .fullScreenCover(item: $flashcardSource, onDismiss: reload) { source in
            FlashcardView(viewModel: FlashcardViewModel(source: source))
        }
        .fullScreenCover(item: $quizLaunch, onDismiss: handleAfterQuiz) { launch in
            QuizView(
                viewModel: QuizViewModel(config: launch.config),
                onReviewWrongWords: { words in afterQuiz = .review(words) },
                onNewQuiz: { afterQuiz = .again(launch.config) }
            )
        }
    }

    // MARK: Đầu trang

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Ôn tập").font(.largeTitle.bold())
                Text("Ôn đúng lúc sắp quên để nhớ lâu")
                    .font(.subheadline)
                    .foregroundStyle(AppColor.textSecondary)
            }
            Spacer()
            Button {
                path.append(ReviewRoute.mistakes(.words))
            } label: {
                HStack(spacing: 6) {
                    if let count = viewModel.summary?.mistakeCount, count > 0 {
                        Text("\(count)")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Capsule().fill(AppColor.danger))
                    }
                    Text("Sổ lỗi").font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(AppColor.textPrimary)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .outlinedSurface(Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Sổ lỗi")
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 2)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.title3.bold())
            .padding(.horizontal, 4)
            .padding(.top, 8)
    }

    private func sectionTitle(_ title: String, trailing: some View) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.bold())
            Spacer()
            trailing
                .font(.footnote)
                .foregroundStyle(AppColor.textSecondary)
        }
        .padding(.horizontal, 4)
        .padding(.top, 8)
    }

    // MARK: Cách ôn

    private func modes(_ summary: ReviewSummary) -> some View {
        LazyVGrid(columns: modeColumns, spacing: 10) {
            ReviewModeButton(
                title: "Thẻ ghi nhớ",
                subtitle: summary.dueWords > 0 ? "\(summary.dueWords) từ đến hạn" : "Ôn thêm từ mới",
                isHot: summary.dueWords > 0, systemImage: "rectangle.on.rectangle", tint: Color(.systemBlue)
            ) { flashcardSource = .level(viewModel.level) }
            ReviewModeButton(
                title: "Kiểm tra", subtitle: "10 câu trộn", isHot: false,
                systemImage: "checkmark.circle", tint: Color(.systemOrange)
            ) { quizLaunch = QuizLaunch(config: quizConfig(types: Set(QuizQuestionType.allCases))) }
            ReviewModeButton(
                title: "Chép lại câu",
                subtitle: summary.weakSentences > 0 ? "\(summary.weakSentences) câu chép sai" : "Không còn câu sai",
                isHot: summary.weakSentences > 0, systemImage: "headphones", tint: Color(.systemPink)
            ) { path.append(ReviewRoute.mistakes(.sentences)) }
            ReviewModeButton(
                title: "Ghép chữ", subtitle: "Xem nghĩa, ghép chữ", isHot: false,
                systemImage: "square.grid.2x2.fill", tint: Color(.systemGreen)
            ) { quizLaunch = QuizLaunch(config: quizConfig(types: [.buildWord])) }
        }
    }

    private func quizConfig(types: Set<QuizQuestionType>) -> QuizConfig {
        var config = QuizConfig()
        config.level = viewModel.level
        config.types = types
        return config
    }

    /// "Bắt đầu ôn": còn từ đến hạn thì học thẻ, không thì chép lại câu sai.
    private func start() {
        if (viewModel.summary?.dueWords ?? 0) > 0 {
            flashcardSource = .level(viewModel.level)
        } else {
            path.append(ReviewRoute.mistakes(.sentences))
        }
    }

    private func reload() {
        Task { await viewModel.load() }
    }

    private func handleAfterQuiz() {
        defer { afterQuiz = nil }
        switch afterQuiz {
        case .review(let words): flashcardSource = .words(words)
        case .again(let config): quizLaunch = QuizLaunch(config: config)
        case nil: break
        }
        reload()
    }
}

// MARK: - Thẻ "Hôm nay cần ôn"

private struct DueCard: View {
    let summary: ReviewSummary
    let onStart: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("HÔM NAY CẦN ÔN")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                    (Text("\(summary.totalDue)").font(.system(size: 40, weight: .heavy))
                     + Text(" mục · ~\(max(summary.estimatedMinutes, 1)) phút").font(.headline))
                }
                Spacer()
                Text("复习")
                    .font(.hanzi(44, weight: .bold))
                    .foregroundStyle(.white.opacity(0.16))
                    .accessibilityHidden(true)
            }
            HStack(spacing: 8) {
                if summary.dueWords > 0 { chip("\(summary.dueWords) từ đến hạn", dot: Color(hex: 0xFFD60A)) }
                if summary.weakSentences > 0 { chip("\(summary.weakSentences) câu chép sai", dot: Color(hex: 0xFF8A80)) }
            }
            Button(action: onStart) {
                Label("Bắt đầu ôn", systemImage: "play.fill")
                    .font(.headline)
                    .foregroundStyle(AppColor.brand)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Capsule().fill(.white))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(.white)
        .padding(18)
        .background(
            LinearGradient(colors: [AppColor.brand, Color(hex: 0x2F7BEA)], startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: AppColor.brand.opacity(0.25), radius: 14, y: 10)
    }

    private func chip(_ text: String, dot: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(dot).frame(width: 8, height: 8)
            Text(text).font(.footnote.weight(.semibold))
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Capsule().fill(.white.opacity(0.18)))
    }
}

// MARK: - Thẻ "Đã ôn xong"

private struct DoneCard: View {
    let summary: ReviewSummary

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "checkmark")
                .font(.system(size: 26, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(Circle().fill(AppColor.success))
            Text("Hôm nay đã ôn xong!")
                .font(.title3.bold())
                .foregroundStyle(Color(hex: 0x1E7A37))
            if summary.reviewedToday > 0 {
                Text("Đã ôn \(summary.reviewedToday) từ hôm nay")
                    .font(.subheadline)
                    .foregroundStyle(AppColor.textSecondary)
            }
            if let next = summary.nextDue {
                (Text("Lượt ôn tiếp theo: ") + Text("\(Self.dayName(next.date)), \(next.count) từ").bold())
                    .font(.footnote)
                    .foregroundStyle(AppColor.textSecondary)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .padding(.horizontal, 16)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color(hex: 0xE9F8EE)))
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color(hex: 0xBFE8CB), lineWidth: 1.5)
        }
    }

    static func dayName(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInTomorrow(date) { return "ngày mai" }
        return ReviewDayLabel.weekday(date).lowercased()
    }
}

/// Nhãn thứ: "T2"…"T7", "CN".
enum ReviewDayLabel {
    static func weekday(_ date: Date) -> String {
        let weekday = Calendar(identifier: .gregorian).component(.weekday, from: date)
        return weekday == 1 ? "CN" : "T\(weekday)"
    }
}

// MARK: - Tuần này

private struct WeekStrip: View {
    let summary: ReviewSummary

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Tuần này")
                    .font(.footnote)
                    .foregroundStyle(AppColor.textSecondary)
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color(hex: 0xFF6B1A))
                    Text("\(summary.streakDays) ngày").font(.headline)
                }
            }
            .fixedSize()
            HStack {
                ForEach(summary.week) { day in
                    VStack(spacing: 4) {
                        Text(ReviewDayLabel.weekday(day.date))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(day.isToday ? AppColor.brand : AppColor.textTertiary)
                        ZStack {
                            if day.studied {
                                Circle().fill(AppColor.success)
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .heavy))
                                    .foregroundStyle(.white)
                            } else if day.isToday {
                                Circle().strokeBorder(AppColor.brand, lineWidth: 2)
                            } else {
                                Circle().strokeBorder(AppColor.fieldBorder, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                            }
                        }
                        .frame(width: 26, height: 26)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(ReviewDayLabel.weekday(day.date)): \(day.studied ? "đã học" : "chưa học")")
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .outlinedSurface(cornerRadius: 18)
    }
}

// MARK: - Dự báo 7 ngày tới

private struct ForecastChart: View {
    let days: [ReviewDayCount]

    var body: some View {
        let maxCount = max(days.map(\.count).max() ?? 1, 1)
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(Array(days.enumerated()), id: \.element.id) { offset, day in
                VStack(spacing: 4) {
                    Text("\(day.count)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(AppColor.textSecondary)
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(offset == 0 ? AppColor.brand : AppColor.brand.opacity(0.25))
                        .frame(maxWidth: 26)
                        .frame(height: max(CGFloat(day.count) / CGFloat(maxCount) * 64, 4))
                    Text(offset == 0 && Calendar.current.isDateInTomorrow(day.date) ? "Mai" : ReviewDayLabel.weekday(day.date))
                        .font(.caption2)
                        .foregroundStyle(AppColor.textTertiary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 104, alignment: .bottom)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .outlinedSurface(cornerRadius: 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Số từ cần ôn 7 ngày tới: " + days.map { "\(ReviewDayLabel.weekday($0.date)) \($0.count)" }.joined(separator: ", "))
    }
}

// MARK: - Ô cách ôn

private struct ReviewModeButton: View {
    let title: String
    let subtitle: String
    let isHot: Bool
    let systemImage: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(tint))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColor.textPrimary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption.weight(isHot ? .semibold : .regular))
                        .foregroundStyle(isHot ? Color(hex: 0xC93400) : AppColor.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 64)
            .outlinedSurface(cornerRadius: 18)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Từ hay quên

private struct ForgottenWords: View {
    let words: [WordMistake]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(words.enumerated()), id: \.element.id) { offset, word in
                if offset > 0 { GroupedDivider() }
                HStack(spacing: 12) {
                    Text(word.hanzi)
                        .font(.hanzi(24))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(width: 64, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(word.pinyin)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppColor.brand)
                        Text(word.meaning)
                            .font(.subheadline)
                            .foregroundStyle(AppColor.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    MistakeCountBadge(count: word.wrongCount)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .accessibilityElement(children: .combine)
            }
        }
        .outlinedSurface(cornerRadius: 18)
    }
}

/// Nhãn đỏ "Sai 3 lần".
struct MistakeCountBadge: View {
    let count: Int

    var body: some View {
        Text("Sai \(count) lần")
            .font(.caption.weight(.bold))
            .foregroundStyle(Color(hex: 0xC4271C))
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(Capsule().fill(Color(hex: 0xFDECEC)))
            .fixedSize()
    }
}
