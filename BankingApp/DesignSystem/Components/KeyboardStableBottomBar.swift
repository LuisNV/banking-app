import SwiftUI
import UIKit

extension View {
    /// Thanh dưới cùng (footer, nút chính…) không bị bàn phím đẩy lên.
    ///
    /// Thay cho `.safeAreaInset(edge: .bottom)`: inset mặc định bám theo mép trên bàn phím nên cả
    /// footer bị đẩy lên đè nội dung. Ở đây khi bàn phím mở thì footer được ẩn (vốn dĩ nó nằm dưới
    /// bàn phím), hạ bàn phím thì hiện lại đúng chỗ cũ.
    func keyboardStableBottomBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            bar().hiddenWhileKeyboardVisible()
        }
    }

    /// Ẩn hẳn view (không chiếm chỗ) trong lúc bàn phím đang mở.
    func hiddenWhileKeyboardVisible() -> some View {
        modifier(HiddenWhileKeyboardVisible())
    }
}

private struct HiddenWhileKeyboardVisible: ViewModifier {
    @State private var isKeyboardVisible = false

    func body(content: Content) -> some View {
        // Giữ view trong cây (để vẫn nhận thông báo bàn phím), chỉ thu chiều cao về 0.
        content
            .opacity(isKeyboardVisible ? 0 : 1)
            .frame(height: isKeyboardVisible ? 0 : nil, alignment: .top)
            .clipped()
            .allowsHitTesting(!isKeyboardVisible)
            .accessibilityHidden(isKeyboardVisible)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
                // Bàn phím phần cứng/thu nhỏ chỉ hiện thanh gợi ý ngắn: không tính là "đang mở".
                let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect ?? .zero
                isKeyboardVisible = frame.height > 120
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                isKeyboardVisible = false
            }
    }
}
