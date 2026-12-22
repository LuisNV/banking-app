import SwiftUI

/// Tab "Bài học": video ngắn để nghe chép chính tả, lọc theo HSK, nhóm theo chủ đề.
struct LessonsTabView: View {
    let homeViewModel: HomeViewModel
    @State private var viewModel = LessonsListViewModel()
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Bài học").font(.largeTitle.bold())
                        Text("Xem video ngắn, nghe và chép lại từng câu")
                            .font(.subheadline)
                            .foregroundStyle(AppColor.textSecondary)
                    }
                    .padding(.horizontal, 20)

                    levelFilter
                    if let resume = viewModel.resume {
                        resumeCard(resume.lesson, done: resume.done)
                            .padding(.horizontal, 16)
                    }
                    content
                }
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
            .refreshable { await viewModel.reload() }
            .floatingTabBarInset()
            .toolbar(.hidden, for: .navigationBar)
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
        // "Học tiếp" ở Trang chủ: mở thẳng bài đang nghe.
        .onAppear(perform: openPendingLesson)
        .onChange(of: homeViewModel.lessonToOpen) { _, _ in openPendingLesson() }
        .onChange(of: path.count) { _, count in
            withAnimation(.easeOut(duration: 0.2)) { homeViewModel.isTabBarHidden = count > 0 }
            if count == 0 { viewModel.refreshProgress() }
        }
    }

    private func openPendingLesson() {
        guard let lesson = homeViewModel.lessonToOpen else { return }
        homeViewModel.lessonToOpen = nil
        var newPath = NavigationPath()
        newPath.append(LessonRoute.detail(lesson))
        path = newPath
    }

    // MARK: Bộ lọc

    private var levelFilter: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(viewModel.levels, id: \.self) { level in
                    let isSelected = level == viewModel.level
                    Button {
                        Task { await viewModel.select(level: level) }
                    } label: {
                        Text(level.map { "HSK \($0)" } ?? "Tất cả")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isSelected ? .white : AppColor.textPrimary)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(Capsule().fill(isSelected ? AppColor.brand : AppColor.fieldBackground))
                            .overlay { if !isSelected { Capsule().strokeBorder(AppColor.cardBorder, lineWidth: 1.5) } }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func resumeCard(_ lesson: LessonSummary, done: Int) -> some View {
        NavigationLink(value: LessonRoute.detail(lesson)) {
            HStack(spacing: 12) {
                LessonCover(lesson: lesson, compact: true)
                    .frame(width: 104, height: 64)
                VStack(alignment: .leading, spacing: 2) {
                    Text("ĐANG CHÉP DỞ · HSK \(lesson.hskLevel)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppColor.brand)
                    Text(lesson.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text("Câu \(done)/\(lesson.sentenceCount)")
                        .font(.footnote)
                        .foregroundStyle(AppColor.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "play.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(AppColor.brand))
            }
            .padding(10)
            .outlinedSurface(cornerRadius: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Nội dung

    @ViewBuilder
    private var content: some View {
        if viewModel.lessons.isEmpty {
            Group {
                if viewModel.isLoading {
                    ProgressView()
                } else if let error = viewModel.errorMessage {
                    VStack(spacing: 10) {
                        Text(error).font(.subheadline).foregroundStyle(AppColor.textSecondary).multilineTextAlignment(.center)
                        Button("Thử lại") { Task { await viewModel.reload() } }
                            .buttonStyle(SelectableChipStyle(isSelected: false, height: 40))
                    }
                } else {
                    Text("Chưa có bài nghe nào ở cấp này.")
                        .font(.subheadline)
                        .foregroundStyle(AppColor.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 220)
            .padding(.horizontal, 16)
        } else {
            ForEach(viewModel.sections) { section in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(section.topic)
                            .font(.title3.bold())
                            .accessibilityAddTraits(.isHeader)
                        Text("\(section.lessons.count) video")
                            .font(.footnote)
                            .foregroundStyle(AppColor.textSecondary)
                        Spacer(minLength: 8)
                        // Mở tất cả bài của chủ đề (lưới 2 cột, lọc HSK, sắp xếp).
                        NavigationLink(value: LessonRoute.topic(section.topic, level: viewModel.level)) {
                            Text("Tất cả")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppColor.brand)
                        }
                        .accessibilityLabel("Tất cả bài \(section.topic)")
                    }
                    .padding(.horizontal, 20)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(section.lessons) { lesson in
                                NavigationLink(value: LessonRoute.detail(lesson)) {
                                    LessonCard(lesson: lesson, done: viewModel.done(for: lesson))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.top, 6)
            }
        }
    }
}

/// Ảnh bìa: nền màu theo `coverGradient`, chữ Hán lớn, nhãn HSK / thời lượng / lượt nghe.
struct LessonCover: View {
    let lesson: LessonSummary
    var compact = false
    /// Nhãn lượt nghe / HSK / thời lượng (thẻ ở danh sách).
    var showsBadges = true

    static let palettes: [[Color]] = [
        [Color(hex: 0x60A5FA), Color(hex: 0x2563EB)],
        [Color(hex: 0x34D399), Color(hex: 0x059669)],
        [Color(hex: 0xFBBF24), Color(hex: 0xF97316)],
        [Color(hex: 0xA78BFA), Color(hex: 0x6D28D9)],
        [Color(hex: 0xF472B6), Color(hex: 0xDB2777)],
        [Color(hex: 0x2DD4BF), Color(hex: 0x0F766E)],
        [Color(hex: 0xFF8A4C), Color(hex: 0xF43F5E)],
    ]

    var body: some View {
        let colors = Self.palettes[((lesson.coverGradient % Self.palettes.count) + Self.palettes.count) % Self.palettes.count]
        ZStack {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            Text(lesson.coverText)
                .font(.hanzi(compact ? 20 : (showsBadges ? 26 : 40), weight: .bold))
                .foregroundStyle(.white.opacity(0.95))
                .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, 10)
            if !compact && showsBadges {
                VStack {
                    HStack {
                        badge(Label(LessonListenCounts.shared.count(for: lesson), systemImage: "headphones"), dark: true)
                        Spacer()
                        Text("HSK \(lesson.hskLevel)")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(AppColor.brand)
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(Capsule().fill(.white))
                    }
                    Spacer()
                    HStack {
                        Spacer()
                        if !lesson.duration.isEmpty {
                            badge(Label(lesson.duration, systemImage: "clock"), dark: true)
                        }
                    }
                }
                .padding(8)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: compact ? 12 : 16, style: .continuous))
        .accessibilityHidden(true)
    }

    private func badge(_ label: Label<Text, Image>, dark: Bool) -> some View {
        label
            .labelStyle(.titleAndIcon)
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(Capsule().fill(.black.opacity(0.5)))
    }
}

/// Thẻ video trong hàng cuộn ngang.
struct LessonCard: View {
    let lesson: LessonSummary
    let done: Int
    /// `nil`: rộng theo ô chứa (lưới 2 cột ở màn chủ đề).
    var width: CGFloat? = 176

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LessonCover(lesson: lesson)
                .frame(width: width, height: 100)
                .frame(maxWidth: width == nil ? .infinity : nil)
            // Không giữ chỗ cho dòng thứ hai: tên ngắn thì thanh tiến độ nằm sát ngay dưới.
            Text(lesson.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                ProgressView(value: lesson.sentenceCount == 0 ? 0 : Double(done) / Double(lesson.sentenceCount))
                    .tint(done >= lesson.sentenceCount && done > 0 ? AppColor.success : AppColor.brand)
                Text(status)
                    .font(.caption)
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize()
            }
        }
        .frame(width: width)
        .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(lesson.title), HSK \(lesson.hskLevel), \(lesson.duration), \(status)")
    }

    private var status: String {
        if lesson.sentenceCount > 0 && done >= lesson.sentenceCount { return "✓ Xong" }
        if done > 0 { return "\(done)/\(lesson.sentenceCount) câu" }
        return "\(lesson.sentenceCount) câu"
    }
}
