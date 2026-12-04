import SwiftUI

private enum HomeCardStyle {
    static let radius: CGFloat = 22
}

/// Thẻ số liệu nhỏ: biểu tượng tròn + giá trị + nhãn.
struct HomeStatCard<Icon: View>: View {
    let value: String
    let label: String
    @ViewBuilder let icon: Icon

    var body: some View {
        HStack(spacing: 12) {
            icon.frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 0) {
                Text(value)
                    .font(.title3.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(label)
                    .font(.footnote)
                    .foregroundStyle(AppColor.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .outlinedSurface(cornerRadius: HomeCardStyle.radius)
        .accessibilityElement(children: .combine)
    }
}

/// Biểu tượng ngọn lửa cho chuỗi ngày học.
struct StreakIcon: View {
    var body: some View {
        Image(systemName: "flame")
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(Color(hex: 0xC93400))
            .frame(width: 38, height: 38)
            .background(Circle().fill(Color(hex: 0xFFE8D6)))
            .accessibilityHidden(true)
    }
}

/// Vòng tiến độ mục tiêu hằng ngày.
struct ProgressRing: View {
    let fraction: Double
    var lineWidth: CGFloat = 5

    var body: some View {
        ZStack {
            Circle().stroke(AppColor.cardBorder, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(AppColor.success, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if fraction >= 1 {
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color(hex: 0x1E7A37))
            }
        }
        .padding(lineWidth / 2)
        .accessibilityHidden(true)
    }
}

/// Thẻ "Học tiếp" bài nghe đang học dở; nền theo màu ảnh bìa của bài trong danh sách.
struct ContinueLessonCard: View {
    let lesson: LessonSummary
    let done: Int
    let onContinue: () -> Void

    private var colors: [Color] {
        let palettes = LessonCover.palettes
        return palettes[((lesson.coverGradient % palettes.count) + palettes.count) % palettes.count]
    }

    private var fraction: Double {
        lesson.sentenceCount == 0 ? 0 : min(Double(done) / Double(lesson.sentenceCount), 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("HSK \(lesson.hskLevel) · \(lesson.topic)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                Text(lesson.title)
                    .font(.title2.bold())
                    .lineLimit(2)
                Text(lesson.duration.isEmpty
                     ? "Đã chép \(done)/\(lesson.sentenceCount) câu"
                     : "Đã chép \(done)/\(lesson.sentenceCount) câu · \(lesson.duration)")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.9))
            }
            .padding(.trailing, 64)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: fraction)
                        .progressViewStyle(LessonProgressStyle())
                    Text("Hoàn thành \(Int((fraction * 100).rounded()))%")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.9))
                }
                .accessibilityElement(children: .combine)

                Button(action: onContinue) {
                    Label("Học tiếp", systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(colors.last ?? AppColor.brandDark)
                        .padding(.horizontal, 18)
                        .frame(height: 44)
                        .background(Capsule().fill(.white))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Mở bài \(lesson.title)")
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack(alignment: .topTrailing) {
                LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                // Chữ Hán trên ảnh bìa, làm hoạ tiết mờ ở góc.
                Text(lesson.coverText.prefix(2))
                    .font(.hanzi(64, weight: .bold))
                    .foregroundStyle(.white.opacity(0.16))
                    .lineLimit(1)
                    .padding(.top, 6)
                    .padding(.trailing, 14)
                    .accessibilityHidden(true)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: (colors.last ?? AppColor.brand).opacity(0.25), radius: 14, y: 10)
        .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .onTapGesture(perform: onContinue)
    }
}

private struct LessonProgressStyle: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        GeometryReader { proxy in
            Capsule()
                .fill(.white.opacity(0.3))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(.white)
                        .frame(width: proxy.size.width * (configuration.fractionCompleted ?? 0))
                }
        }
        .frame(height: 6)
    }
}

/// Thẻ "Từ của ngày".
struct WordOfTheDayCard: View {
    let word: WordOfTheDay
    /// Chiết tự (từ API Từ của ngày); rỗng thì không hiện.
    var decomposition: [CharacterDecomposition] = []
    let onPlay: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Từ của ngày", systemImage: "star.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(AppColor.brand)
                    .labelStyle(CompactLabelStyle())
                Spacer()
                Text(word.level)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(.secondaryLabel))
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .outlinedSurface(Capsule(), borderColor: AppColor.fieldBorder, lineWidth: 1)
            }

            HStack(spacing: 14) {
                VStack(spacing: 2) {
                    Text(word.pinyin)
                        .font(.footnote)
                        .foregroundStyle(AppColor.textSecondary)
                    Text(word.hanzi)
                        .font(.system(size: 28, weight: .medium))
                }
                .frame(minWidth: 64)
                .accessibilityElement(children: .combine)

                Rectangle()
                    .fill(AppColor.cardBorder)
                    .frame(width: 1)
                    .frame(maxHeight: .infinity)

                VStack(alignment: .leading, spacing: 2) {
                    Text(word.meaning)
                        .font(.headline)
                    Text(word.detail)
                        .font(.footnote)
                        .foregroundStyle(AppColor.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button(action: onPlay) {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(AppColor.brand))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Nghe phát âm \(word.pinyin)")
            }
            .fixedSize(horizontal: false, vertical: true)

            if !decomposition.isEmpty {
                Rectangle()
                    .fill(AppColor.rowDivider)
                    .frame(height: 1)
                CompactDecompositionView(items: Array(decomposition.prefix(2)))
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 14)
        .padding(.vertical, 14)
        .outlinedSurface(cornerRadius: HomeCardStyle.radius)
    }
}

private struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.font(.caption)
            configuration.title
        }
    }
}
