import SwiftUI
import UIKit

extension View {
    /// Thanh dưới cùng (footer, nút chính…) đứng yên ở đáy màn hình khi bàn phím bật lên.
    ///
    /// Thay cho `.safeAreaInset(edge: .bottom)`: inset mặc định bám theo mép trên bàn phím nên
    /// cả footer bị đẩy lên. Ở đây footer bỏ qua vùng bàn phím (bị bàn phím che), còn nội dung
    /// vẫn né bàn phím để ô đang nhập không bị che.
    func keyboardStableBottomBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        modifier(KeyboardStableBottomBar(bar: bar()))
    }
}

private struct KeyboardStableBottomBar<Bar: View>: ViewModifier {
    let bar: Bar
    @State private var barHeight: CGFloat = 0
    @State private var isKeyboardVisible = false

    func body(content: Content) -> some View {
        ZStack(alignment: .bottom) {
            content
                // Khi bàn phím lên, footer nằm dưới bàn phím nên không cần chừa chỗ nữa.
                .safeAreaPadding(.bottom, isKeyboardVisible ? 0 : barHeight)

            bar
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
                .frame(maxHeight: .infinity, alignment: .bottom)
                .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            isKeyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            isKeyboardVisible = false
        }
    }
}
