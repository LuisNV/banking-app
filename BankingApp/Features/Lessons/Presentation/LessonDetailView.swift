import SwiftUI

/// Chi tiết bài nghe: video, thông tin, danh sách câu (câu chưa chép bị ẩn chữ), nút chép tiếp.
struct LessonDetailView: View {
    @State private var viewModel: LessonDetailViewModel

    init(summary: LessonSummary) {
        _viewModel = State(initialValue: LessonDetailViewModel(summary: summary))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                media
                info
                sentenceList
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 16)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomButton }
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
        .onAppear { viewModel.refreshProgress() }
        .onDisappear { viewModel.player?.pause() }
    }

    @ViewBuilder
    private var media: some View {
        if let player = viewModel.player {
            LessonPlayerView(player: player, cover: viewModel.detail?.summary ?? viewModel.summary) {
                // Xem cả đoạn video từ đầu.
                player.play(from: 0, to: nil)
            }
        } else {
            LessonCover(lesson: viewModel.summary)
                .aspectRatio(16 / 9, contentMode: .fit)
        }
    }

    private var info: some View {
        let summary = viewModel.detail?.summary ?? viewModel.summary
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("HSK \(summary.hskLevel)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color(hex: 0x1E7A37))
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(Capsule().fill(Color(hex: 0xE9F8EE)))
                Text(summary.topic)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppColor.fieldLabel)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .overlay(Capsule().strokeBorder(AppColor.fieldBorder, lineWidth: 1))
            }
            Text(summary.title).font(.title2.bold())
            Text("\(viewModel.sentences.isEmpty ? summary.sentenceCount : viewModel.sentences.count) câu · \(summary.listenCount) lượt nghe · đã chép \(viewModel.doneCount)/\(viewModel.sentences.count)")
                .font(.subheadline)
                .foregroundStyle(AppColor.textSecondary)
        }
    }

    @ViewBuilder
    private var sentenceList: some View {
        if let error = viewModel.errorMessage {
            Text(error)
                .font(.subheadline)
                .foregroundStyle(AppColor.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 120)
        } else if viewModel.detail == nil {
            ProgressView().frame(maxWidth: .infinity, minHeight: 160)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("CÁC CÂU")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(AppColor.textSecondary)
                    Spacer()
                    Text("Chạm câu để chép")
                        .font(.footnote)
                        .foregroundStyle(AppColor.textSecondary)
                }
                .padding(.horizontal, 4)
                GroupedCard {
                    ForEach(Array(viewModel.sentences.enumerated()), id: \.element.id) { offset, sentence in
                        if offset > 0 { GroupedDivider(leadingInset: 14) }
                        if let detail = viewModel.detail {
                            NavigationLink(value: LessonRoute.dictation(detail, startIndex: offset)) {
                                SentenceRow(
                                    number: offset + 1,
                                    sentence: sentence,
                                    isDone: viewModel.isDone(sentence),
                                    score: viewModel.score(of: sentence),
                                    isNext: offset == viewModel.nextIndex && !viewModel.isFinished
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var bottomButton: some View {
        if let detail = viewModel.detail, !detail.sentences.isEmpty {
            NavigationLink(value: LessonRoute.dictation(detail, startIndex: viewModel.nextIndex)) {
                Label(
                    viewModel.isFinished ? "Chép lại từ đầu"
                        : viewModel.doneCount == 0 ? "Bắt đầu chép" : "Chép tiếp từ câu \(viewModel.nextIndex + 1)",
                    systemImage: "pencil"
                )
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: AppMetrics.pillButtonHeight)
                .background(Capsule().fill(AppColor.brand))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 8)
            .background(AppColor.background)
        }
    }
}

/// Một câu: số / dấu ✓, chữ (ẩn thành ＿ nếu chưa chép), mốc thời gian, điểm.
struct SentenceRow: View {
    let number: Int
    let sentence: LessonSentence
    /// Đã chép (có thể ở máy khác: có dấu ✓ nhưng không có điểm).
    let isDone: Bool
    let score: Int?
    let isNext: Bool

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if isDone {
                    Circle().fill(Color(hex: 0xE9F8EE))
                    Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(Color(hex: 0x1E7A37))
                } else {
                    Circle().strokeBorder(isNext ? AppColor.brand : AppColor.fieldBorder, lineWidth: isNext ? 2 : 1.5)
                    Text("\(number)").font(.caption.weight(.bold)).foregroundStyle(isNext ? AppColor.brand : AppColor.textSecondary)
                }
            }
            .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 1) {
                Text(isDone ? sentence.text : Self.masked(sentence.text))
                    .font(.hanzi(17, weight: .regular))
                    .foregroundStyle(isDone ? AppColor.textPrimary : AppColor.textTertiary)
                    .lineLimit(1)
                Text(Self.time(sentence.start) + (isNext ? " · câu tiếp theo" : ""))
                    .font(.caption)
                    .foregroundStyle(AppColor.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let score {
                Text("\(score)%")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(score == 100 ? Color(hex: 0x1E7A37) : Color(hex: 0x9A3A00))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 54)
        .background(isNext ? AppColor.brandTint.opacity(0.5) : .clear)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isDone ? "Câu \(number), đã chép" + (score.map { ", \($0) phần trăm" } ?? "") : "Câu \(number), chưa chép")
    }

    /// Ẩn chữ, giữ dấu câu: "你好，…" → "＿＿，…".
    static func masked(_ text: String) -> String {
        String(text.map { DictationSentence.isIgnored($0) ? $0 : "＿" })
    }

    static func time(_ seconds: Double) -> String {
        let value = Int(seconds)
        return String(format: "%02d:%02d", value / 60, value % 60)
    }
}
