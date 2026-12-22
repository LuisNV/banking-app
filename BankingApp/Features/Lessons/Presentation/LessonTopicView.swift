import SwiftUI

/// "Tất cả" bài của một chủ đề: lọc HSK, sắp xếp, mỗi bài một hàng, cuộn dọc (tải thêm khi cuộn).
struct LessonTopicView: View {
    @State private var viewModel: LessonTopicViewModel

    init(topic: String, level: Int?) {
        _viewModel = State(initialValue: LessonTopicViewModel(topic: topic, level: level))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(countText)
                        .font(.subheadline)
                        .foregroundStyle(AppColor.textSecondary)
                    Spacer()
                    if !viewModel.lessons.isEmpty {
                        Text("Đã xong \(viewModel.doneCount)/\(viewModel.lessons.count)")
                            .font(.footnote)
                            .foregroundStyle(AppColor.textSecondary)
                    }
                }
                .padding(.horizontal, 4)

                levelFilter
                sortFilter
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .refreshable { await viewModel.reload() }
        .navigationTitle(viewModel.topic)
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
        .onAppear { viewModel.refreshProgress() }
    }

    private var countText: String {
        let count = viewModel.visibleLessons.count
        return viewModel.level.map { "\(count) bài · HSK \($0)" } ?? "\(count) bài"
    }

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
        }
        .scrollClipDisabled()
    }

    private var sortFilter: some View {
        HStack(spacing: 6) {
            Text("Sắp xếp")
                .font(.footnote)
                .foregroundStyle(AppColor.textSecondary)
            ForEach(LessonTopicViewModel.Sort.allCases) { sort in
                let isSelected = sort == viewModel.sort
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { viewModel.sort = sort }
                } label: {
                    Text(sort.rawValue)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(isSelected ? AppColor.brand : AppColor.textPrimary)
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .background(Capsule().fill(isSelected ? AppColor.brandTint : AppColor.fieldBackground))
                        .overlay { Capsule().strokeBorder(isSelected ? AppColor.brand : AppColor.cardBorder, lineWidth: 1.5) }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        let lessons = viewModel.visibleLessons
        if lessons.isEmpty {
            Group {
                if viewModel.isLoading {
                    ProgressView()
                } else if let error = viewModel.errorMessage {
                    VStack(spacing: 10) {
                        Text(error)
                            .font(.subheadline)
                            .foregroundStyle(AppColor.textSecondary)
                            .multilineTextAlignment(.center)
                        Button("Thử lại") { Task { await viewModel.reload() } }
                            .buttonStyle(SelectableChipStyle(isSelected: false, height: 40))
                    }
                } else {
                    Text(viewModel.sort == .notDone ? "Bạn đã chép xong mọi bài của chủ đề này." : "Chưa có bài nghe nào ở cấp này.")
                        .font(.subheadline)
                        .foregroundStyle(AppColor.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 240)
        } else {
            LazyVStack(spacing: 10) {
                ForEach(lessons) { lesson in
                    NavigationLink(value: LessonRoute.detail(lesson)) {
                        LessonRow(lesson: lesson, done: viewModel.done(for: lesson))
                    }
                    .buttonStyle(.plain)
                    .onAppear { Task { await viewModel.loadMoreIfNeeded(current: lesson) } }
                }
            }
            .padding(.top, 4)
            if viewModel.isLoading {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
            }
        }
    }
}

/// Một bài trong danh sách chủ đề: ảnh bìa nhỏ bên trái, tên, HSK, lượt nghe, tiến độ bên phải.
private struct LessonRow: View {
    let lesson: LessonSummary
    let done: Int

    var body: some View {
        HStack(spacing: 12) {
            LessonCover(lesson: lesson, compact: true)
                .frame(width: 128, height: 76)
                .overlay(alignment: .bottomTrailing) {
                    if !lesson.duration.isEmpty {
                        Text(lesson.duration)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .frame(height: 20)
                            .background(Capsule().fill(.black.opacity(0.55)))
                            .padding(6)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(lesson.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Text("HSK \(lesson.hskLevel)")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(levelColor)
                        .padding(.horizontal, 6)
                        .frame(height: 18)
                        .background(Capsule().fill(levelColor.opacity(0.12)))
                    Label(LessonListenCounts.shared.count(for: lesson), systemImage: "headphones")
                        .font(.caption)
                        .foregroundStyle(AppColor.textSecondary)
                        .labelStyle(.titleAndIcon)
                }
                HStack(spacing: 6) {
                    ProgressView(value: lesson.sentenceCount == 0 ? 0 : min(Double(done) / Double(lesson.sentenceCount), 1))
                        .tint(isDone ? AppColor.success : AppColor.brand)
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(AppColor.textSecondary)
                        .fixedSize()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(8)
        .outlinedSurface(cornerRadius: 18)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(lesson.title), HSK \(lesson.hskLevel), \(lesson.duration), \(status)")
    }

    private var isDone: Bool { lesson.sentenceCount > 0 && done >= lesson.sentenceCount }

    private var status: String {
        if isDone { return "✓ Xong" }
        if done > 0 { return "\(done)/\(lesson.sentenceCount) câu" }
        return "\(lesson.sentenceCount) câu"
    }

    private var levelColor: Color {
        switch lesson.hskLevel {
        case 1: return Color(hex: 0x1E7A37)
        case 2: return AppColor.brand
        case 3: return Color(hex: 0x7C3AED)
        case 4: return Color(hex: 0xC93400)
        default: return Color(hex: 0xC4271C)
        }
    }
}
