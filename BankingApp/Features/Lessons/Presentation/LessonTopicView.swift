import SwiftUI

/// "Tất cả" bài của một chủ đề: lọc HSK, sắp xếp, lưới 2 cột (tải thêm khi cuộn).
struct LessonTopicView: View {
    @State private var viewModel: LessonTopicViewModel

    private let columns = [GridItem(.flexible(), spacing: 10, alignment: .top), GridItem(.flexible(), alignment: .top)]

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
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(lessons) { lesson in
                    NavigationLink(value: LessonRoute.detail(lesson)) {
                        LessonCard(lesson: lesson, done: viewModel.done(for: lesson), width: nil)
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
