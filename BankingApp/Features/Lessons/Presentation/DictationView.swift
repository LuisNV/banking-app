import SwiftUI

/// Nghe chép chính tả (chỉ mức Khó): video luôn hiển thị, ô gõ, các ô từ hiện chấm theo số chữ,
/// 👁 xem từng từ (tính là lỗi), "Hiện tất cả từ", bản chép ở sheet.
struct DictationView: View {
    @State private var viewModel: DictationViewModel
    @State private var isShowingTranscript = false
    @FocusState private var isInputFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(viewModel: DictationViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let player = viewModel.player {
                        LessonPlayerView(player: player, cover: viewModel.detail.summary) {
                            viewModel.playCurrent()
                        }
                    }
                    controls
                    input
                    slots
                    if viewModel.isChecked { result }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .keyboardStableBottomBar { bottomButtons }
        }
        .navigationBarBackButtonHidden()
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $isShowingTranscript) {
            TranscriptSheet(viewModel: viewModel) { index in
                isShowingTranscript = false
                viewModel.go(to: index)
            }
        }
        .onAppear { viewModel.playCurrent() }
        .onDisappear { viewModel.player?.pause() }
        .onChange(of: viewModel.isChecked) { _, checked in
            if checked { isInputFocused = false }
        }
        .appPopup(isPresented: $viewModel.isRevisionOutdated) {
            AppPopup(
                style: .init(systemImage: "arrow.triangle.2.circlepath", tint: AppColor.brandDark, background: AppColor.brandTint),
                title: "Bài nghe đã được cập nhật",
                message: LessonsError.revisionOutdated.errorDescription ?? "",
                primary: .init(title: "Mở lại bài") { dismiss() }
            )
        }
    }

    // MARK: Phần trên

    private var topBar: some View {
        HStack(spacing: 8) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Thoát")
            ProgressView(value: viewModel.progress)
                .tint(AppColor.brand)
                .animation(.easeOut, value: viewModel.progress)
            Button {
                isShowingTranscript = true
            } label: {
                Label("Bản chép \(viewModel.index + 1)/\(viewModel.total)", systemImage: "list.bullet")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .outlinedSurface(Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 4)
        .padding(.trailing, 16)
    }

    private var controls: some View {
        HStack {
            controlButton("chevron.left", label: "Câu trước", enabled: viewModel.index > 0) { viewModel.previous() }
            Spacer()
            controlButton("arrow.counterclockwise", label: "Nghe lại câu") { viewModel.playCurrent() }
            Spacer()
            Button {
                if viewModel.player?.isPlaying == true { viewModel.player?.pause() } else { viewModel.playCurrent() }
            } label: {
                Image(systemName: viewModel.player?.isPlaying == true ? "pause.fill" : "play.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(AppColor.brand))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(viewModel.player?.isPlaying == true ? "Tạm dừng" : "Phát câu")
            Spacer()
            controlButton("chevron.right", label: "Câu sau", enabled: !viewModel.isLast) { viewModel.next() }
            Spacer()
            Button { viewModel.cycleRate() } label: {
                Label(viewModel.rateTitle, systemImage: "bolt.fill")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(AppColor.brand)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(Capsule().fill(Color(hex: 0xF4F6F9)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tốc độ \(viewModel.rateTitle)")
        }
        .padding(.horizontal, 6)
        .frame(height: 48)
        .outlinedSurface(Capsule())
    }

    private func controlButton(_ systemImage: String, label: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(enabled ? AppColor.textPrimary : AppColor.textTertiary)
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    // MARK: Gõ & ô từ

    private var input: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("GÕ NHỮNG GÌ BẠN NGHE ĐƯỢC")
                .font(.caption.weight(.bold))
                .foregroundStyle(AppColor.textSecondary)
            TextField("", text: $viewModel.typed, axis: .vertical)
                .font(.hanzi(20, weight: .regular))
                .lineLimit(1...3)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($isInputFocused)
                .disabled(viewModel.isChecked)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(minHeight: 56, alignment: .leading)
                .overlay(alignment: .leading) {
                    if viewModel.typed.isEmpty {
                        Text("Gõ câu bạn nghe được…")
                            .font(.body)
                            .foregroundStyle(AppColor.textTertiary)
                            .padding(.horizontal, 14)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .outlinedSurface(
                    cornerRadius: 16,
                    borderColor: isInputFocused ? AppColor.brand : AppColor.fieldBorder,
                    lineWidth: isInputFocused ? 2 : 1.5
                )
                .onChange(of: viewModel.typed) { _, _ in viewModel.didType() }
                .accessibilityLabel("Câu bạn nghe được")
            if !viewModel.isChecked {
                Text("Gõ chữ Hán bằng bàn phím Pinyin (Giản thể). Dấu câu không tính điểm.")
                    .font(.caption)
                    .foregroundStyle(AppColor.textTertiary)
            }
        }
    }

    private var slots: some View {
        VStack(alignment: .leading, spacing: 8) {
            FlowLayout(spacing: 6) {
                ForEach(Array(viewModel.current.pieces.enumerated()), id: \.offset) { _, piece in
                    switch piece {
                    case .punctuation(let marks):
                        Text(marks)
                            .font(.hanzi(20, weight: .regular))
                            .foregroundStyle(AppColor.textSecondary)
                            .frame(height: 72, alignment: .bottom)
                            .padding(.bottom, 12)
                    case .word(let index, _):
                        if let slot = viewModel.evaluation.slots.first(where: { $0.index == index }) {
                            WordSlotView(slot: slot, canReveal: !viewModel.isChecked) {
                                viewModel.reveal(wordAt: index)
                            }
                        }
                    }
                }
            }
            if !viewModel.isChecked {
                Text("Chạm 👁 để xem một từ. Từ được xem sẽ tính là lỗi và trừ điểm câu này.")
                    .font(.caption)
                    .foregroundStyle(AppColor.textTertiary)
            }
        }
    }

    private var result: some View {
        let score = viewModel.evaluation.score
        return VStack(alignment: .leading, spacing: 4) {
            Text(score == 100 ? "Chính xác 100%!" : "Đúng \(score)% · câu đúng là:")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(score == 100 ? Color(hex: 0x1E7A37) : Color(hex: 0x9A3A00))
            if let sentence = viewModel.sentence {
                Text(sentence.text).font(.hanzi(18, weight: .regular))
                if let pinyin = sentence.pinyin { Text(pinyin).font(.footnote).foregroundStyle(AppColor.brand) }
                if let vi = sentence.vi { Text(vi).font(.subheadline).foregroundStyle(AppColor.textSecondary) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(score == 100 ? Color(hex: 0xE9F8EE) : Color(hex: 0xFFF6EB)))
        .accessibilityElement(children: .combine)
    }

    // MARK: Nút cuối

    private var bottomButtons: some View {
        VStack(spacing: 8) {
            if !viewModel.isChecked {
                Button { viewModel.revealAll() } label: {
                    Text("Hiện tất cả từ")
                        .font(.headline)
                        .foregroundStyle(Color(hex: 0xC93400))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .outlinedSurface(Capsule(), borderColor: Color(hex: 0xF3C4B5))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            Button {
                if viewModel.isChecked && viewModel.isLast { dismiss() } else { viewModel.next() }
            } label: {
                Text(primaryTitle)
                    .font(.headline)
                    .foregroundStyle(viewModel.isChecked ? .white : AppColor.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: AppMetrics.pillButtonHeight)
                    .background(Capsule().fill(viewModel.isChecked ? AppColor.brand : AppColor.rowDivider))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!viewModel.isChecked && viewModel.isLast)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(AppColor.background)
    }

    private var primaryTitle: String {
        if viewModel.isChecked { return viewModel.isLast ? "Hoàn thành bài" : "Tiếp theo" }
        return "Bỏ qua câu này"
    }
}

/// Một ô từ: chữ đã gõ đúng (xanh), chữ được xem (cam), chữ chưa nghe ra (•); 👁 phía trên.
private struct WordSlotView: View {
    let slot: DictationSentence.Slot
    let canReveal: Bool
    let onReveal: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            Button(action: onReveal) {
                Image(systemName: "eye")
                    .font(.caption)
                    .foregroundStyle(AppColor.textSecondary)
                    .frame(width: 28, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(showsEye ? 1 : 0)
            .disabled(!showsEye)
            .accessibilityLabel("Xem từ thứ \(slot.index + 1)")
            .accessibilityHidden(!showsEye)

            HStack(alignment: .top, spacing: 4) {
                ForEach(Array(slot.characters.enumerated()), id: \.offset) { offset, item in
                    VStack(spacing: 1) {
                        Text(item.1 == .hidden ? "•" : String(item.0))
                            .font(.hanzi(19, weight: .regular))
                            .foregroundStyle(color(item.1))
                            .frame(height: 24)
                        // Pinyin dưới chữ đã hiện; chữ còn ẩn giữ chỗ để ô không nhảy cỡ.
                        Text(pinyin(at: offset, state: item.1))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(color(item.1).opacity(0.85))
                            .lineLimit(1)
                            .fixedSize()
                            .frame(height: 12)
                    }
                    .frame(minWidth: 20)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 50)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(background))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(border, lineWidth: 1.5)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var showsEye: Bool { canReveal && !slot.isTyped && !slot.isRevealed }

    private func pinyin(at offset: Int, state: DictationSentence.CharState) -> String {
        guard state != .hidden, slot.pinyin.indices.contains(offset) else { return " " }
        return slot.pinyin[offset] ?? " "
    }

    private func color(_ state: DictationSentence.CharState) -> Color {
        switch state {
        case .typed: return Color(hex: 0x1E7A37)
        case .revealed: return Color(hex: 0xC93400)
        case .hidden: return AppColor.textTertiary
        }
    }

    private var background: Color {
        if slot.isTyped { return Color(hex: 0xE9F8EE) }
        if slot.isRevealed { return Color(hex: 0xFFF6EB) }
        return AppColor.fieldBackground
    }

    private var border: Color {
        if slot.isTyped { return AppColor.success }
        if slot.isRevealed { return Color(hex: 0xF3C4B5) }
        return AppColor.cardBorder
    }
}

/// Sheet "Bản chép": tiến độ chung, mỗi câu một thẻ (đã chép: chữ + nghĩa + điểm; chưa: chấm).
private struct TranscriptSheet: View {
    let viewModel: DictationViewModel
    let onSelect: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        ProgressView(value: viewModel.progress).tint(AppColor.brand)
                        Text("\(viewModel.doneCount)/\(viewModel.total) câu" + (viewModel.averageScore.map { " · đúng \($0)%" } ?? ""))
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(AppColor.fieldLabel)
                            .fixedSize()
                    }
                    .padding(.bottom, 4)
                    ForEach(Array(viewModel.detail.sentences.enumerated()), id: \.element.id) { offset, sentence in
                        Button { onSelect(offset) } label: { row(offset, sentence) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .navigationTitle("Bản chép")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func row(_ offset: Int, _ sentence: LessonSentence) -> some View {
        let score = viewModel.scores[sentence.id]
        let isDone = viewModel.completed.contains(sentence.id)
        let isCurrent = offset == viewModel.index
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("#\(offset + 1) · \(SentenceRow.time(sentence.start))")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(isCurrent ? .white : isDone ? Color(hex: 0x1E7A37) : AppColor.textSecondary)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(Capsule().fill(isCurrent ? AppColor.brand : isDone ? Color(hex: 0xE9F8EE) : AppColor.rowDivider))
                Spacer()
                if let score {
                    Text("\(score)%")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(score == 100 ? Color(hex: 0x1E7A37) : Color(hex: 0x9A3A00))
                } else if isDone {
                    Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(Color(hex: 0x1E7A37))
                } else if isCurrent {
                    Text("Đang chép").font(.caption.weight(.bold)).foregroundStyle(AppColor.brand)
                }
            }
            Text(isDone ? sentence.text : String(sentence.text.map { DictationSentence.isIgnored($0) ? $0 : "•" }))
                .font(.hanzi(18, weight: .regular))
                .tracking(isDone ? 0 : 3)
                .foregroundStyle(isDone ? AppColor.textPrimary : AppColor.textTertiary)
            if isDone, let vi = sentence.vi {
                Text(vi).font(.footnote).foregroundStyle(AppColor.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(isCurrent ? AppColor.brandTint.opacity(0.5) : AppColor.fieldBackground))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isCurrent ? AppColor.brand : AppColor.cardBorder, lineWidth: isCurrent ? 2 : 1.5)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
