import SwiftUI
import UIKit

/// Chạm ra ngoài ô nhập ở bất kỳ màn nào thì hạ bàn phím.
///
/// Gắn một `UITapGestureRecognizer` vào cửa sổ chính: không chặn chạm (nút, danh sách vẫn nhận chạm
/// bình thường), không kích hoạt khi chạm vào chính một ô nhập (để chuyển ô không làm bàn phím nháy).
final class KeyboardDismissal: NSObject, UIGestureRecognizerDelegate {
    static let shared = KeyboardDismissal()
    private static let gestureName = "tingting.dismissKeyboard"

    /// Gọi khi giao diện đã lên (cửa sổ đã có). Gọi nhiều lần cũng chỉ gắn một lần cho mỗi cửa sổ.
    func install() {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        // Chỉ cửa sổ ứng dụng chính (cửa sổ popup/toast nằm ở tầng cao hơn).
        for window in windows where window.windowLevel == .normal {
            guard window.gestureRecognizers?.contains(where: { $0.name == Self.gestureName }) != true else { continue }
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            tap.name = Self.gestureName
            tap.cancelsTouchesInView = false
            tap.delegate = self
            window.addGestureRecognizer(tap)
        }
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        gesture.view?.endEditing(true)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // Chạm vào ô nhập (hoặc bên trong nó) thì để ô đó xử lý.
        var view = touch.view
        while let current = view {
            if current is UITextField || current is UITextView { return false }
            view = current.superview
        }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
