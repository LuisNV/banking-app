import Factory
import SwiftUI

/// "Sổ lỗi": từ trả lời sai và câu nghe chép điểm thấp.
struct ReviewMistakesView: View {
    @State private var viewModel: ReviewMistakesViewModel
    @Binding var path: NavigationPath
    let onReviewWords: ([VocabWord]) -> Void

    private let pronunciation: any PronunciationServiceProtocol = Container.shared.pronunciationService()

    init(tab: ReviewMistakesTab, path: Binding<NavigationPath>, onReviewWords: @escaping ([VocabWord]) -> Void) {
        _viewModel = State(initialValue: ReviewMistakesViewModel(tab: tab))
        _path = path
        self.onReviewWords = onReviewWords
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Picker("Loại lỗi", selection: $viewModel.tab) {
                    Text("Từ vựng · \(viewModel.words.count)").tag(ReviewMistakesTab.words)
                    Text("Câu nghe chép · \(viewModel.sentences.count)").tag(ReviewMistakesTab.sentences)
                }
                .pickerStyle(.segmented)

                Text(viewModel.hint)
                    .font(.footnote)
                    .foregroundStyle(AppColor.textSecondary)
                    .padding(.horizontal, 4)

                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .refreshable { await viewModel.load() }
        .navigationTitle("Sổ lỗi")
        .navigationBarTitleDisplayMode(.inline)
        .keyboardStableBottomBar { bottomButton }
        .task { await viewModel.load() }
        .onAppear { Task { await viewModel.load() } }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.tab {
        case .words:
            if viewModel.words.isEmpty {
                empty(viewModel.isLoading, text: "Chưa có từ nào trong sổ lỗi. Làm thẻ ghi nhớ hoặc bài kiểm tra để ôn nhé!")
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(viewModel.words.enumerated()), id: \.element.id) { offset, word in
                        if offset > 0 { GroupedDivider() }
                        WordMistakeRow(word: word) {
                            pronunciation.play(url: word.audioURL, fallbackText: word.hanzi, slow: false)
                        }
                    }
                }
                .outlinedSurface(cornerRadius: 18)
            }
        case .sentences:
            if viewModel.sentences.isEmpty {
                empty(viewModel.isLoading, text: "Không còn câu nghe chép nào dưới 80%. Tuyệt vời!")
            } else {
                VStack(spacing: 10) {
                    ForEach(viewModel.sentences) { mistake in
                        Button {
                            open(mistake)
                        } label: {
                            SentenceMistakeRow(mistake: mistake, isOpening: viewModel.openingSentenceID == mistake.id)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        if let error = viewModel.errorMessage {
            Text(error)
                .font(.footnote)
                .foregroundStyle(AppColor.danger)
                .padding(.horizontal, 4)
        }
    }

    private func empty(_ isLoading: Bool, text: String) -> some View {
        Group {
            if isLoading {
                ProgressView()
            } else {
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(AppColor.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 200)
    }

    private var bottomButton: some View {
        let isEmpty = viewModel.tab == .words ? viewModel.words.isEmpty : viewModel.sentences.isEmpty
        return Button(viewModel.ctaTitle) {
            switch viewModel.tab {
            case .words: onReviewWords(viewModel.words.map(\.word))
            case .sentences: if let first = viewModel.sentences.first { open(first) }
            }
        }
        .buttonStyle(PrimaryButtonStyle(isLoading: viewModel.openingSentenceID != nil, isPill: true))
        .disabled(isEmpty || viewModel.openingSentenceID != nil)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(AppColor.background)
    }

    private func open(_ mistake: SentenceMistake) {
        Task {
            if let route = await viewModel.dictationRoute(for: mistake) {
                path.append(route)
            }
        }
    }
}

private struct WordMistakeRow: View {
    let word: WordMistake
    let onPlay: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(word.hanzi)
                .font(.hanzi(24))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: 64, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                (Text(word.pinyin).foregroundStyle(AppColor.brand).fontWeight(.medium)
                 + Text(" · \(word.meaning)").foregroundStyle(AppColor.textPrimary))
                    .font(.subheadline)
                    .lineLimit(2)
                if let detail {
                    detail
                        .font(.caption)
                        .foregroundStyle(AppColor.textTertiary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            MistakeCountBadge(count: word.wrongCount)
            SpeakerButton(size: 34, action: onPlay)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    /// "Nhầm với 谢谢 · hôm qua".
    private var detail: Text? {
        let when = word.lastWrongAt.map(Self.relative)
        switch (word.confusedWith, when) {
        case let (confused?, when?):
            return Text("Nhầm với ") + Text(confused).foregroundColor(Color(hex: 0xC4271C)) + Text(" · \(when)")
        case let (confused?, nil):
            return Text("Nhầm với ") + Text(confused).foregroundColor(Color(hex: 0xC4271C))
        case let (nil, when?):
            return Text("Sai gần nhất \(when)")
        case (nil, nil):
            return nil
        }
    }

    static func relative(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "hôm nay" }
        if calendar.isDateInYesterday(date) { return "hôm qua" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: Date())).day ?? 0
        return days < 7 ? "\(days) ngày trước" : days < 30 ? "\(days / 7) tuần trước" : "\(days / 30) tháng trước"
    }
}

private struct SentenceMistakeRow: View {
    let mistake: SentenceMistake
    let isOpening: Bool

    private var colors: [Color] {
        let palettes = LessonCover.palettes
        return palettes[((mistake.coverGradient % palettes.count) + palettes.count) % palettes.count]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 34, height: 22)
                Text("\(mistake.lessonTitle) · câu \(mistake.sentenceIndex)")
                    .font(.caption)
                    .foregroundStyle(AppColor.textSecondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isOpening {
                    ProgressView().controlSize(.small)
                } else {
                    Text("\(mistake.score)%")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color(hex: 0x9A3A00))
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(Capsule().fill(Color(hex: 0xFFF6EB)))
                }
            }
            highlighted
                .font(.hanzi(20, weight: .regular))
            if let vi = mistake.vi, !vi.isEmpty {
                Text(vi)
                    .font(.footnote)
                    .foregroundStyle(AppColor.textSecondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .outlinedSurface(cornerRadius: 18)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Mở nghe chép lại câu này")
    }

    /// Câu đúng, chữ chép sai tô đỏ.
    private var highlighted: Text {
        Array(mistake.text).enumerated().reduce(Text("")) { result, item in
            let piece = Text(String(item.element))
            return result + (mistake.wrongIndexes.contains(item.offset)
                ? piece.foregroundColor(Color(hex: 0xC4271C)).underline(color: Color(hex: 0xC4271C))
                : piece.foregroundColor(AppColor.textPrimary))
        }
    }
}
